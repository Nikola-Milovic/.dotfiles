#!/usr/bin/env python3
"""ssd-guard: Runaway log killer/truncator, pileup guard, and NVMe write-burst watchdog.

Supports Linux (sysfs + /proc + notify-send + systemd) and macOS/Darwin
(ioreg + diskutil + lsof + osascript + launchd).
"""

from __future__ import annotations

import argparse
import errno
import json
import os
import plistlib
import re
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path
from typing import Any

IS_DARWIN = sys.platform == "darwin"
SECTOR_BYTES = 512
MIB = 1024 * 1024
GIB = 1024 * 1024 * 1024
SAMPLE_HEAD_BYTES = 64 * 1024
SAMPLE_TAIL_BYTES = 256 * 1024
NVME_DEV_RE = re.compile(r"^nvme\d+n\d+$")


def fmt_bytes(num: float) -> str:
    for unit in ("B", "KiB", "MiB", "GiB", "TiB"):
        if abs(num) < 1024.0 or unit == "TiB":
            return f"{num:.1f} {unit}" if unit != "B" else f"{int(num)} B"
        num /= 1024.0
    return f"{num:.1f} TiB"


def runtime_state_path() -> Path:
    if IS_DARWIN:
        tmp_root = Path(os.environ.get("TMPDIR") or "/tmp")
        base = tmp_root / f"ssd-guard-{os.getuid()}"
    else:
        xdg = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
        base = Path(xdg) / "ssd-guard"
    base.mkdir(parents=True, exist_ok=True)
    return base / "state.json"


def load_state(path: Path) -> dict[str, Any]:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return {
            "nvme_history": {},
            "nvme_alerts": {},
            "log_alerts": {},
            "proc_writes": {},
            "space_alert": {},
            "smart_alerts": {},
        }


def save_state(path: Path, state: dict[str, Any]) -> None:
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(state), encoding="utf-8")
    tmp.replace(path)


def notify(summary: str, body: str, urgency: str = "critical") -> None:
    print(f"[{urgency.upper()}] {summary}: {body}", file=sys.stderr)
    if IS_DARWIN:
        osascript = "/usr/bin/osascript"
        if not os.path.exists(osascript):
            return
        try:
            subprocess.run(
                [
                    osascript,
                    "-e",
                    'on run argv\ndisplay notification (item 2 of argv) with title "SSD Guard" subtitle (item 1 of argv)\nend run',
                    summary,
                    body.replace("\n", " — "),
                ],
                check=False,
                timeout=5,
            )
        except Exception:
            pass
        return

    notify_bin = shutil.which("notify-send")
    if not notify_bin:
        return
    try:
        subprocess.run(
            [
                notify_bin,
                "-u",
                urgency,
                "-a",
                "SSD Guard",
                summary,
                body,
            ],
            check=False,
            timeout=5,
        )
    except Exception:
        pass


def scan_open_log_holders_linux(uid: int) -> dict[tuple[int, int], list[dict[str, Any]]]:
    """Map (st_dev, st_ino) -> list of current-user processes holding open FDs on Linux."""
    holders: dict[tuple[int, int], list[dict[str, Any]]] = {}
    proc = Path("/proc")
    if not proc.is_dir():
        return holders
    for entry in proc.iterdir():
        if not entry.name.isdigit():
            continue
        pid = int(entry.name)
        try:
            st = entry.stat()
            if st.st_uid != uid:
                continue
            comm = (entry / "comm").read_text(encoding="utf-8", errors="replace").strip()
            raw_cmd = (
                (entry / "cmdline")
                .read_bytes()
                .replace(b"\x00", b" ")
                .decode("utf-8", errors="replace")
                .strip()
            )
            seen_keys: set[tuple[int, int]] = set()
            fd_dir = entry / "fd"
            for fd in fd_dir.iterdir():
                try:
                    fst = os.stat(fd)
                except OSError:
                    continue
                key = (fst.st_dev, fst.st_ino)
                if key in seen_keys:
                    continue
                seen_keys.add(key)
                holders.setdefault(key, []).append(
                    {"pid": pid, "comm": comm, "cmdline": raw_cmd or comm}
                )
        except OSError:
            continue
    return holders


def scan_open_log_holders_darwin(
    oversized: list[tuple[Path, os.stat_result]],
) -> dict[tuple[int, int], list[dict[str, Any]]]:
    """Use lsof on macOS only for the specific oversized log paths found."""
    holders: dict[tuple[int, int], list[dict[str, Any]]] = {}
    lsof_bin = "/usr/sbin/lsof" if os.path.exists("/usr/sbin/lsof") else shutil.which("lsof")
    if not lsof_bin or not oversized:
        return holders

    for path, st in oversized:
        try:
            res = subprocess.run(
                [lsof_bin, "-n", "-P", "-F", "pc", "--", str(path)],
                capture_output=True,
                text=True,
                check=False,
                timeout=5,
            )
        except Exception:
            continue
        cur_pid: int | None = None
        cur_comm = "?"
        entries: list[dict[str, Any]] = []
        for line in res.stdout.splitlines():
            if line.startswith("p") and line[1:].isdigit():
                if cur_pid is not None:
                    entries.append({"pid": cur_pid, "comm": cur_comm, "cmdline": cur_comm})
                cur_pid = int(line[1:])
                cur_comm = "?"
            elif line.startswith("c"):
                cur_comm = line[1:] or "?"
        if cur_pid is not None:
            entries.append({"pid": cur_pid, "comm": cur_comm, "cmdline": cur_comm})
        if entries:
            holders[(st.st_dev, st.st_ino)] = entries
    return holders


def collect_watched_logs(
    targets: list[tuple[Path, int]],
    uid: int,
) -> list[tuple[Path, os.stat_result]]:
    results: list[tuple[Path, os.stat_result]] = []
    seen: set[tuple[int, int]] = set()

    def walk(directory: Path, depth_left: int) -> None:
        if depth_left < 0:
            return
        try:
            with os.scandir(directory) as it:
                for entry in it:
                    try:
                        if entry.is_symlink():
                            continue
                        if entry.is_dir(follow_symlinks=False):
                            walk(Path(entry.path), depth_left - 1)
                        elif entry.is_file(follow_symlinks=False) and entry.name.endswith(".log"):
                            st = entry.stat(follow_symlinks=False)
                            if st.st_uid != uid:
                                continue
                            key = (st.st_dev, st.st_ino)
                            if key not in seen:
                                seen.add(key)
                                results.append((Path(entry.path), st))
                    except OSError:
                        continue
        except OSError:
            return

    for root, max_depth in targets:
        try:
            if root.is_dir() and not root.is_symlink():
                walk(root, max_depth)
        except OSError:
            continue

    return results


def save_log_sample(log_path: Path, size: int) -> Path | None:
    sample_path = log_path.with_name(f"{log_path.name}.truncated-sample")
    try:
        with log_path.open("rb") as src:
            head = src.read(SAMPLE_HEAD_BYTES)
            tail = b""
            if size > SAMPLE_HEAD_BYTES:
                seek_pos = max(SAMPLE_HEAD_BYTES, size - SAMPLE_TAIL_BYTES)
                src.seek(seek_pos, os.SEEK_SET)
                tail = src.read(SAMPLE_TAIL_BYTES)
        header = (
            f"=== SSD-GUARD TRUNCATED SAMPLE ({time.strftime('%Y-%m-%d %H:%M:%S')}) ===\n"
            f"Original file: {log_path}\n"
            f"Original size: {size} bytes ({fmt_bytes(size)})\n"
            f"=== FIRST {len(head)} BYTES ===\n"
        ).encode("utf-8")
        divider = f"\n=== LAST {len(tail)} BYTES ===\n".encode("utf-8")
        tmp = sample_path.with_suffix(".sample.tmp")
        tmp.write_bytes(header + head + divider + tail)
        tmp.replace(sample_path)
        return sample_path
    except OSError:
        return None


def _pid_alive(pid: int) -> bool:
    try:
        os.kill(pid, 0)
        return True
    except OSError as exc:
        return exc.errno == errno.EPERM


def stop_processes(procs: list[dict[str, Any]]) -> list[str]:
    stopped: list[str] = []
    pids: list[int] = []
    for p in procs:
        pid = int(p["pid"])
        if pid == os.getpid():
            continue
        # Never auto-kill the Unity Editor binary itself to avoid losing unsaved scene work.
        if p["comm"] in {"Unity", "UnityHub", "unityhub"}:
            continue
        try:
            os.kill(pid, signal.SIGTERM)
            pids.append(pid)
            stopped.append(f"{p['comm']}[{pid}]")
        except OSError as exc:
            if exc.errno != errno.ESRCH:
                continue

    if not pids:
        return stopped

    deadline = time.monotonic() + 3.0
    alive = set(pids)
    while alive and time.monotonic() < deadline:
        time.sleep(0.15)
        for pid in list(alive):
            if not _pid_alive(pid):
                alive.discard(pid)

    for pid in alive:
        try:
            os.kill(pid, signal.SIGKILL)
        except OSError:
            pass
    return stopped


def is_unity_player_log(path: Path, unity_dirs: list[Path]) -> bool:
    if path.name not in {"Player.log", "Player-prev.log"}:
        return False
    for unity_dir in unity_dirs:
        try:
            path.relative_to(unity_dir)
            return True
        except ValueError:
            continue
    return False


def check_logs(
    state: dict[str, Any],
    targets: list[tuple[Path, int]],
    unity_dirs: list[Path],
    warn_bytes: int,
    max_player_bytes: int,
) -> None:
    uid = os.getuid()
    logs = collect_watched_logs(targets, uid)
    oversized = [(p, st) for (p, st) in logs if st.st_size >= warn_bytes]
    log_alerts: dict[str, Any] = state.setdefault("log_alerts", {})

    active_keys: set[str] = set()
    if not oversized:
        state["log_alerts"] = {}
        return

    holders_map = (
        scan_open_log_holders_darwin(oversized)
        if IS_DARWIN
        else scan_open_log_holders_linux(uid)
    )

    for path, st in oversized:
        key = f"{st.st_dev}:{st.st_ino}:{path}"
        active_keys.add(key)
        procs = holders_map.get((st.st_dev, st.st_ino), [])
        player_log = is_unity_player_log(path, unity_dirs)
        size = st.st_size

        # Case 1: Active or closed Unity Player.log exceeding hard cap -> preserve sample, stop runaway player, unlink.
        if player_log and size >= max_player_bytes:
            sample = save_log_sample(path, size)
            stopped = stop_processes(procs) if procs else []
            remaining = [
                p
                for p in procs
                if _pid_alive(int(p["pid"])) and p["comm"] in {"Unity", "UnityHub", "unityhub"}
            ]
            if not remaining:
                try:
                    path.unlink()
                except OSError:
                    pass
                msg = f"{path} hit {fmt_bytes(size)} and was removed to protect SSD health."
                if stopped:
                    msg += f"\nStopped runaway writer: {', '.join(stopped)}."
                if sample:
                    msg += f"\nSample saved: {sample.name}"
                notify("Runaway Unity Log Stopped", msg, urgency="critical")
                log_alerts.pop(key, None)
                continue

        # Case 2: Any closed log >= max_player_bytes, or closed Unity Player.log >= warn_bytes -> preserve sample & truncate.
        if not procs and (player_log or size >= max_player_bytes):
            sample = save_log_sample(path, size)
            try:
                with path.open("r+b") as f:
                    f.truncate(0)
                msg = f"Truncated closed oversized log {path} ({fmt_bytes(size)})."
                if sample:
                    msg += f"\nSample saved: {sample.name}"
                notify("Oversized Log Cleaned", msg, urgency="high")
                log_alerts.pop(key, None)
                continue
            except OSError:
                pass

        # Case 3: Warn (and re-warn only if size doubles).
        prev_alert_size = int(log_alerts.get(key, 0))
        if prev_alert_size == 0 or size >= prev_alert_size * 2:
            holder_desc = (
                ", ".join(f"{p['comm']}[{p['pid']}]" for p in procs)
                if procs
                else "no open process"
            )
            notify(
                "Oversized Log Detected",
                f"{path}\nSize: {fmt_bytes(size)}\nWriter: {holder_desc}",
                urgency="critical",
            )
            log_alerts[key] = size

    for stale_key in list(log_alerts.keys()):
        if stale_key not in active_keys:
            log_alerts.pop(stale_key, None)


def read_nvme_devices_linux() -> list[dict[str, Any]]:
    block_root = Path("/sys/class/block")
    devices: list[dict[str, Any]] = []
    if not block_root.is_dir():
        return devices

    for entry in sorted(block_root.iterdir(), key=lambda p: p.name):
        if not NVME_DEV_RE.match(entry.name):
            continue
        stat_file = entry / "stat"
        if not stat_file.is_file():
            continue
        try:
            fields = stat_file.read_text(encoding="utf-8").split()
            write_sectors = int(fields[6])
        except Exception:
            continue

        dev_dir = entry / "device"
        model = _read_trimmed(dev_dir / "model") or "NVMe SSD"
        fw = _read_trimmed(dev_dir / "firmware_rev") or "?"
        temp_c = _read_nvme_temp(dev_dir)
        devices.append(
            {
                "name": entry.name,
                "model": model,
                "firmware": fw,
                "temp_c": temp_c,
                "smart": "ok",
                "write_bytes": write_sectors * SECTOR_BYTES,
            }
        )
    return devices


def _read_darwin_root_disk_info() -> dict[str, Any]:
    if not os.path.exists("/usr/sbin/diskutil"):
        return {}
    try:
        res = subprocess.run(
            ["/usr/sbin/diskutil", "info", "-plist", "/"],
            capture_output=True,
            check=False,
            timeout=5,
        )
        if res.returncode == 0 and res.stdout:
            data = plistlib.loads(res.stdout)
            if isinstance(data, dict):
                return data
    except Exception:
        pass
    return {}


def _extract_darwin_media(node: dict[str, Any]) -> tuple[str | None, str | None, int]:
    """Find whole-disk BSD Name (e.g. disk0), media model, and size under IOBlockStorageDriver."""
    bsd = node.get("BSD Name")
    if isinstance(bsd, str) and node.get("Whole") is True:
        name = str(node.get("IORegistryEntryName") or "Apple SSD").replace(" Media", "").strip()
        size = int(node.get("Size") or 0)
        return bsd, name, size
    for child in node.get("IORegistryEntryChildren") or []:
        if isinstance(child, dict):
            found_bsd, found_name, found_size = _extract_darwin_media(child)
            if found_bsd:
                return found_bsd, found_name, found_size
    return None, None, 0


def read_nvme_devices_darwin() -> list[dict[str, Any]]:
    devices: list[dict[str, Any]] = []
    if not os.path.exists("/usr/sbin/ioreg"):
        return devices

    root_info = _read_darwin_root_disk_info()
    smart_status = str(root_info.get("SMARTStatus") or "n/a")

    try:
        res = subprocess.run(
            ["/usr/sbin/ioreg", "-r", "-c", "IOBlockStorageDriver", "-a"],
            capture_output=True,
            check=False,
            timeout=5,
        )
        if res.returncode != 0 or not res.stdout:
            return devices
        roots = plistlib.loads(res.stdout)
        if not isinstance(roots, list):
            return devices
    except Exception:
        return devices

    seen_names: set[str] = set()
    for idx, entry in enumerate(roots):
        if not isinstance(entry, dict):
            continue
        stats = entry.get("Statistics")
        if not isinstance(stats, dict) or "Bytes (Write)" not in stats:
            continue
        write_bytes = int(stats.get("Bytes (Write)") or 0)
        bsd_name, model, media_size = _extract_darwin_media(entry)
        # Skip small virtual / DMG disk images (< 8 GiB) when size is known.
        if media_size and media_size < 8 * GIB:
            continue
        dev_name = bsd_name or f"disk{idx}"
        if dev_name in seen_names:
            continue
        seen_names.add(dev_name)
        devices.append(
            {
                "name": dev_name,
                "model": model or "Apple SSD",
                "firmware": "apple",
                "temp_c": None,
                "smart": smart_status if dev_name == "disk0" else "n/a",
                "write_bytes": write_bytes,
            }
        )
    return devices


def read_nvme_devices() -> list[dict[str, Any]]:
    return read_nvme_devices_darwin() if IS_DARWIN else read_nvme_devices_linux()


def read_root_space() -> tuple[int, int]:
    """Return (free_bytes, total_bytes) for /."""
    if IS_DARWIN:
        info = _read_darwin_root_disk_info()
        free_b = info.get("APFSContainerFree") or info.get("FreeSpace")
        total_b = info.get("APFSContainerSize") or info.get("TotalSize")
        if isinstance(free_b, int) and isinstance(total_b, int) and total_b > 0:
            return free_b, total_b
    st = os.statvfs("/")
    return st.f_bavail * st.f_frsize, st.f_blocks * st.f_frsize


def _read_trimmed(path: Path) -> str | None:
    try:
        return path.read_text(encoding="utf-8", errors="replace").strip()
    except OSError:
        return None


def _read_nvme_temp(dev_dir: Path) -> float | None:
    for pattern in ("hwmon*/temp1_input", "hwmon/hwmon*/temp1_input"):
        for candidate in dev_dir.glob(pattern):
            raw = _read_trimmed(candidate)
            if raw and raw.lstrip("-").isdigit():
                return int(raw) / 1000.0
    return None


def sample_user_proc_writes(uid: int) -> dict[str, dict[str, Any]]:
    out: dict[str, dict[str, Any]] = {}
    if IS_DARWIN:
        return out
    proc = Path("/proc")
    if not proc.is_dir():
        return out
    for entry in proc.iterdir():
        if not entry.name.isdigit():
            continue
        try:
            if entry.stat().st_uid != uid:
                continue
            io_text = (entry / "io").read_text(encoding="utf-8")
            wbytes = 0
            for line in io_text.splitlines():
                if line.startswith("write_bytes:"):
                    wbytes = int(line.split(":", 1)[1].strip())
                    break
            if wbytes > 0:
                comm = (entry / "comm").read_text(encoding="utf-8", errors="replace").strip()
                out[entry.name] = {"comm": comm, "write_bytes": wbytes}
        except OSError:
            continue
    return out


def top_delta_writers(
    prev_procs: dict[str, dict[str, Any]],
    curr_procs: dict[str, dict[str, Any]],
    limit: int = 3,
) -> list[str]:
    deltas: list[tuple[int, str]] = []
    for pid, info in curr_procs.items():
        curr_b = int(info.get("write_bytes", 0))
        prev_info = prev_procs.get(pid)
        prev_b = (
            int(prev_info.get("write_bytes", 0))
            if prev_info and prev_info.get("comm") == info.get("comm")
            else 0
        )
        delta = max(0, curr_b - prev_b)
        if delta >= 64 * MIB:
            deltas.append((delta, f"{info['comm']}[{pid}] ({fmt_bytes(delta)})"))
    deltas.sort(reverse=True)
    return [desc for _, desc in deltas[:limit]]


def bytes_written_in_window(history: list[dict[str, Any]], window_sec: float, now: float) -> int:
    if len(history) < 2:
        return 0
    latest = int(history[-1]["bytes"])
    cutoff = now - window_sec
    baseline = None
    for sample in history:
        if float(sample["ts"]) >= cutoff:
            baseline = int(sample["bytes"])
            break
    if baseline is None or latest < baseline:
        return 0
    return latest - baseline


def check_nvme_writes(
    state: dict[str, Any],
    warn_10m_bytes: int,
    warn_60m_bytes: int,
    cooldown_sec: int = 1800,
) -> None:
    now = time.time()
    uid = os.getuid()
    devices = read_nvme_devices()
    histories: dict[str, list[dict[str, Any]]] = state.setdefault("nvme_history", {})
    alerts: dict[str, float] = state.setdefault("nvme_alerts", {})
    smart_alerts: dict[str, float] = state.setdefault("smart_alerts", {})
    prev_procs: dict[str, dict[str, Any]] = state.get("proc_writes", {})
    curr_procs = sample_user_proc_writes(uid)

    for dev in devices:
        name = dev["name"]

        # Hardware SMART status check on macOS (Linux uses smartd).
        smart = str(dev.get("smart") or "n/a")
        if IS_DARWIN and smart not in {"Verified", "Not Supported", "n/a", "ok"}:
            if now - float(smart_alerts.get(name, 0.0)) >= 21600:
                notify(
                    "SSD SMART Health Warning",
                    f"{name} ({dev['model']}) reported SMART status: {smart}",
                    urgency="critical",
                )
                smart_alerts[name] = now

        hist = histories.setdefault(name, [])
        if hist and int(dev["write_bytes"]) < int(hist[-1]["bytes"]):
            hist.clear()
        hist.append({"ts": now, "bytes": dev["write_bytes"]})
        cutoff = now - 4200
        histories[name] = [s for s in hist if float(s["ts"]) >= cutoff]
        hist = histories[name]

        w10 = bytes_written_in_window(hist, 600, now)
        w60 = bytes_written_in_window(hist, 3600, now)
        last_alert = float(alerts.get(name, 0.0))

        if now - last_alert < cooldown_sec:
            continue

        reason = None
        if w10 >= warn_10m_bytes:
            reason = f"{fmt_bytes(w10)} written in the last 10 min"
        elif w60 >= warn_60m_bytes:
            reason = f"{fmt_bytes(w60)} written in the last 60 min"

        if reason:
            writers = top_delta_writers(prev_procs, curr_procs)
            body = f"{name} ({dev['model']}): {reason}."
            if writers:
                body += f"\nTop user writers: {', '.join(writers)}"
            notify("High SSD Write Activity", body, urgency="critical")
            alerts[name] = now

    state["proc_writes"] = curr_procs


def check_disk_space(
    state: dict[str, Any],
    warn_free_bytes: int,
    cooldown_sec: int = 21600,
) -> None:
    if warn_free_bytes <= 0:
        return
    try:
        free_b, total_b = read_root_space()
    except OSError:
        return

    space_alert: dict[str, Any] = state.setdefault("space_alert", {})
    if free_b >= warn_free_bytes:
        state["space_alert"] = {}
        return

    now = time.time()
    last_ts = float(space_alert.get("ts", 0.0))
    last_free = int(space_alert.get("free_bytes", total_b))
    # Alert on first breach, after 6h cooldown, or if free space dropped by another 50%.
    if now - last_ts < cooldown_sec and free_b > last_free // 2:
        return

    pct_free = (free_b / total_b * 100.0) if total_b > 0 else 0.0
    hint = "Run `nix-collect-garbage -d` or `ssd-guard --status` to inspect pileup."
    notify(
        "Low SSD Free Space",
        f"Only {fmt_bytes(free_b)} free of {fmt_bytes(total_b)} ({pct_free:.1f}%). {hint}",
        urgency="critical",
    )
    state["space_alert"] = {"ts": now, "free_bytes": free_b}


def default_targets(extra_dirs: list[str]) -> tuple[list[tuple[Path, int]], list[Path]]:
    home = Path.home()
    unity_dirs = [home / ".config" / "unity3d"]
    if IS_DARWIN:
        unity_dirs.append(home / "Library" / "Logs" / "Unity")

    targets: list[tuple[Path, int]] = [
        (home / ".config" / "unity3d", 5),
        (home / ".local" / "state", 4),
        (home / ".cache", 4),
        (Path("/tmp"), 2),
    ]
    if IS_DARWIN:
        targets.insert(0, (home / "Library" / "Logs", 4))
        tmpdir = os.environ.get("TMPDIR")
        if tmpdir:
            targets.append((Path(tmpdir), 2))

    for extra in extra_dirs:
        targets.append((Path(extra).expanduser(), 4))
    return targets, unity_dirs


def print_status(args: argparse.Namespace) -> int:
    state_path = runtime_state_path()
    state = load_state(state_path)
    now = time.time()
    devices = read_nvme_devices()
    histories: dict[str, list[dict[str, Any]]] = state.get("nvme_history", {})

    print("=== SSD Write & Hardware Status ===")
    if not devices:
        print("  No NVMe/SSD block statistics detected.")
    for dev in devices:
        name = dev["name"]
        hist = list(histories.get(name, [])) + [{"ts": now, "bytes": dev["write_bytes"]}]
        w10 = bytes_written_in_window(hist, 600, now)
        w60 = bytes_written_in_window(hist, 3600, now)
        if IS_DARWIN:
            extra_col = f"smart={dev.get('smart', 'n/a'):<10}"
        else:
            temp_str = f"{dev['temp_c']:.1f}°C" if dev["temp_c"] is not None else "n/a"
            extra_col = f"fw={dev['firmware']:<8} temp={temp_str:<7}"
        print(
            f"  {name:<8} {dev['model']:<22} {extra_col} "
            f"boot_writes={fmt_bytes(dev['write_bytes']):<10} 10m={fmt_bytes(w10):<10} 60m={fmt_bytes(w60)}"
        )

    try:
        free_b, total_b = read_root_space()
        used_b = max(0, total_b - free_b)
        pct_free = (free_b / total_b * 100.0) if total_b > 0 else 0.0
        print(
            f"\n=== Root Volume Space ===\n"
            f"  Free: {fmt_bytes(free_b)} / {fmt_bytes(total_b)} ({pct_free:.1f}% free, {fmt_bytes(used_b)} used)"
        )
    except OSError:
        pass

    targets, _ = default_targets(args.watch_dir)
    logs = collect_watched_logs(targets, os.getuid())
    logs.sort(key=lambda item: item[1].st_size, reverse=True)

    print("\n=== Watched Log Files (Top 5) ===")
    if not logs:
        print("  No watched .log files currently present.")
    for path, st in logs[:5]:
        print(f"  {fmt_bytes(st.st_size):>10}  {path}")

    print(
        f"\nThresholds: warn_log={args.warn_log_mib} MiB, "
        f"max_log_cap={args.max_player_log_mib} MiB, "
        f"warn_write_10m={args.warn_write_10m_gib} GiB, "
        f"warn_write_60m={args.warn_write_60m_gib} GiB, "
        f"warn_free_space={args.warn_free_gib} GiB"
    )
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="ssd-guard",
        description="Protect SSDs against runaway log files, disk pileup, and abnormal write bursts.",
    )
    parser.add_argument(
        "mode",
        nargs="?",
        choices=("check", "status"),
        default="check",
        help="Run a watchdog check pass (default) or print current status.",
    )
    parser.add_argument(
        "--status",
        action="store_true",
        help="Print SSD write statistics, free space, and largest watched log files.",
    )
    parser.add_argument(
        "--warn-log-mib",
        type=int,
        default=int(os.environ.get("SSD_GUARD_WARN_LOG_MIB", "512")),
        help="Alert when a watched .log file exceeds this size in MiB (default: 512).",
    )
    parser.add_argument(
        "--max-player-log-mib",
        type=int,
        default=int(os.environ.get("SSD_GUARD_MAX_PLAYER_LOG_MIB", "2048")),
        help="Hard cap in MiB for stopping runaway Unity Player logs and truncating closed huge logs (default: 2048).",
    )
    parser.add_argument(
        "--warn-write-10m-gib",
        type=float,
        default=float(os.environ.get("SSD_GUARD_WARN_WRITE_10M_GIB", "25")),
        help="Alert if an SSD writes more than this GiB in 10 minutes (default: 25).",
    )
    parser.add_argument(
        "--warn-write-60m-gib",
        type=float,
        default=float(os.environ.get("SSD_GUARD_WARN_WRITE_60M_GIB", "80")),
        help="Alert if an SSD writes more than this GiB in 60 minutes (default: 80).",
    )
    parser.add_argument(
        "--warn-free-gib",
        type=float,
        default=float(os.environ.get("SSD_GUARD_WARN_FREE_GIB", "30")),
        help="Alert when free disk space on / drops below this GiB (default: 30).",
    )
    parser.add_argument(
        "--watch-dir",
        action="append",
        default=[],
        help="Additional directory to scan for oversized .log files.",
    )
    return parser


def main() -> int:
    parser = build_parser()
    args = parser.parse_args()

    if args.status or args.mode == "status":
        return print_status(args)

    state_path = runtime_state_path()
    state = load_state(state_path)
    targets, unity_dirs = default_targets(args.watch_dir)

    check_logs(
        state=state,
        targets=targets,
        unity_dirs=unity_dirs,
        warn_bytes=args.warn_log_mib * MIB,
        max_player_bytes=args.max_player_log_mib * MIB,
    )
    check_nvme_writes(
        state=state,
        warn_10m_bytes=int(args.warn_write_10m_gib * GIB),
        warn_60m_bytes=int(args.warn_write_60m_gib * GIB),
    )
    check_disk_space(
        state=state,
        warn_free_bytes=int(args.warn_free_gib * GIB),
    )
    save_state(state_path, state)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

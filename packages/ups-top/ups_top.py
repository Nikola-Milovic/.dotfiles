"""Small read-only dashboard for Network UPS Tools (standard library only)."""

import argparse
from datetime import datetime
import math
import subprocess
import sys
import time


def number(data, key):
    try:
        value = float(data[key])
        return value if math.isfinite(value) and value >= 0 else None
    except (KeyError, ValueError):
        return None


def measurement(data, key, unit):
    value = number(data, key)
    return "unavailable" if value is None else f"{value:g} {unit}"


def bar(data, key):
    value = number(data, key)
    if value is None:
        return "unavailable"
    filled = round(min(value, 100) / 5)
    return f"[{'#' * filled}{'-' * (20 - filled)}] {value:g}%"


def render(data, target):
    codes = data.get("ups.status", "unknown").split()
    labels = {
        "OL": "On mains", "OB": "ON BATTERY", "CHRG": "Charging",
        "DISCHRG": "Discharging", "LB": "LOW BATTERY", "RB": "REPLACE BATTERY",
        "OVER": "OVERLOADED", "BYPASS": "Bypass", "OFF": "Output off",
        "FSD": "FORCED SHUTDOWN", "CAL": "Calibration",
    }
    runtime = number(data, "battery.runtime")
    if runtime is None:
        remaining = "unavailable"
    else:
        minutes, seconds = divmod(int(runtime), 60)
        hours, minutes = divmod(minutes, 60)
        remaining = f"{hours:d}h {minutes:02d}m {seconds:02d}s (estimate)"
    return "\n".join([
        f"UPS TOP  |  {target}  |  {datetime.now():%H:%M:%S}",
        data.get("ups.model", data.get("device.model", "Unknown UPS")),
        "",
        f"  Status    {' / '.join(labels.get(code, code) for code in codes)}",
        f"  Power     {measurement(data, 'ups.realpower', 'W')}",
        f"  Load      {bar(data, 'ups.load')}",
        f"  Battery   {bar(data, 'battery.charge')}",
        f"  Runtime   {remaining}",
        f"  Output    {measurement(data, 'output.voltage', 'V')}",
        "",
        "Power is UPS output, not wall consumption. Ctrl+C to quit.",
    ])


def read_ups(target):
    result = subprocess.run(
        ["upsc", target], capture_output=True, text=True, timeout=5, check=False
    )
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or "upsc failed")
    return dict(line.split(": ", 1) for line in result.stdout.splitlines() if ": " in line)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", nargs="?", default="eaton@127.0.0.1")
    parser.add_argument("--once", action="store_true", help="print one snapshot and exit")
    parser.add_argument("--interval", type=float, default=2, help="refresh seconds (default: 2)")
    args = parser.parse_args()
    if not math.isfinite(args.interval) or args.interval <= 0:
        parser.error("--interval must be a positive finite number")
    interactive = sys.stdout.isatty() and not args.once
    try:
        while True:
            failed = False
            try:
                screen = render(read_ups(args.target), args.target)
            except (OSError, subprocess.TimeoutExpired, RuntimeError) as error:
                failed = True
                screen = (f"UPS TOP | {args.target}\n\nReadings unavailable: {error}\n\n"
                          "Check: systemctl status upsd upsdrv")
                if interactive:
                    screen += "\nRetrying automatically; Ctrl+C to quit."
            if interactive:
                print("\033[H\033[2J", end="")
            print(screen, flush=True)
            if args.once or not interactive:
                return int(failed)
            time.sleep(args.interval)
    except KeyboardInterrupt:
        print()
        return 0


if __name__ == "__main__":
    sys.exit(main())

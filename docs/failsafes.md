---
description: Workstation memory-pressure prevention, monitoring, and Magic SysRq recovery procedures.
updated_at: 2026-08-21
---

# Workstation failsafes

These procedures apply to the NixOS workstation running Sway. They are intended
to keep the desktop responsive during memory exhaustion and provide recovery
paths that are safer than pressing the reset button.

## Activate and verify

The failsafes are configured in
`modules/nixos/system/general/default.nix`. Apply them with:

```sh
cd ~/.dotfiles
just nixos-switch
```

A reboot is not required. Verify the active configuration:

```sh
cat /proc/sys/kernel/sysrq
systemctl is-active earlyoom
systemctl status earlyoom --no-pager
systemctl show earlyoom --property=Environment
```

The expected SysRq value is `244`, and `earlyoom` should be `active`. The
generated earlyoom arguments should contain:

```text
-m15,5 -s100,100 --sort-by-rss --prefer '^MainThread$'
```

## Automatic memory protection

earlyoom sends `SIGTERM` when available memory drops below 15%, then escalates
to `SIGKILL` below 5%. Both swap thresholds are 100%, which is earlyoom's
documented way to make the decision depend on available RAM instead of waiting
for the 64 GiB swapfile to fill.

Victims are selected by resident memory (`--sort-by-rss`). Node and Vitest
workers appear as `MainThread` and are preferred. Sway, Foot, btop, and QEMU are
deprioritized. `--avoid` is a preference rather than absolute immunity; under
severe pressure, earlyoom must still be able to free memory.

Inspect automatic interventions with:

```sh
journalctl -u earlyoom -b --no-pager
journalctl -u earlyoom -f
```

`systemd-oomd` remains enabled but has no monitored cgroups. Do not enable OOM
killing on `user.slice` until desktop applications and heavy jobs are placed in
separate cgroups; otherwise it may kill the entire Sway session scope.

## Contain heavy commands

For unusually expensive tests, builds, or agent jobs, run the command in a
transient scope with explicit resource limits:

```sh
systemd-run --user --scope --collect \
  -p MemoryHigh=16G \
  -p MemoryMax=20G \
  -p MemorySwapMax=2G \
  -p TasksMax=256 \
  -p CPUWeight=25 \
  -p IOWeight=25 \
  -- command arguments...
```

`MemoryHigh` starts throttling and reclaim. `MemoryMax` confines an OOM kill to
the scope, while `MemorySwapMax` prevents that workload from filling system
swap. The CPU and I/O weights give ordinary desktop work preference during
contention.

When limiting Vitest, pass its option before the argument separator:

```sh
pnpm -C packages/backend/core test --maxWorkers=5
```

Do not use `test -- --maxWorkers=5`; that reaches Vitest as
`vitest run -- --maxWorkers=5`, so the worker limit is not parsed.

## Recovery order

Use the least destructive option that still responds:

1. Open `btop` and terminate the largest unexpected process.
2. Switch to a virtual console with `Ctrl+Alt+F3`, log in, and run `btop`.
3. SSH into the workstation from another device and kill the workload.
4. Invoke the kernel OOM killer with `Alt+SysRq+f`.
5. Use the REISUB sequence for a safer forced reboot.
6. Use the hardware reset or power button only if the kernel does not respond.

From a functioning shell, terminate a process gracefully before forcing it:

```sh
kill PID
kill -KILL PID
```

## Magic SysRq

On a standard PC keyboard, SysRq is the Print Screen key. Hold `Alt` and SysRq,
then press the command key. On keyboards that cannot register all three keys:

1. Hold `Alt`.
2. Press and release SysRq/Print Screen.
3. Press the command key.
4. Release `Alt`.

The configured mask `244` enables only the groups needed for keyboard recovery:

| Key | Action | Notes |
| --- | --- | --- |
| `f` | Invoke the kernel OOM killer | Try this first during memory exhaustion; repeat after a few seconds if it kills an unhelpful small process. |
| `r` | Restore the keyboard from raw mode | First step of REISUB. |
| `e` | Send `SIGTERM` to every process except init | Destructive; gives processes a chance to exit cleanly. |
| `i` | Send `SIGKILL` to every process except init | Destructive; unsaved work is lost. |
| `s` | Sync mounted filesystems | Safe to use as a keyboard test. |
| `u` | Remount filesystems read-only | Protects filesystems before reboot. |
| `b` | Reboot immediately | Does not sync by itself; use only after `s` and `u`. |

### Safe keyboard test

Watch the kernel log:

```sh
sudo journalctl -kf
```

Press `Alt+SysRq+s`. The log should report an emergency filesystem sync. Do not
test `f`, `e`, `i`, or `b` during normal operation.

### Memory-pressure recovery

Press:

```text
Alt+SysRq+f
```

This asks the kernel to select and kill a memory hog. The kernel uses its own
OOM scoring, so it may choose a disposable browser process first. Wait briefly
and repeat if the system remains stalled.

### Safer forced reboot

Hold `Alt+SysRq` and type the following keys slowly, pausing about one second
between them:

```text
r e i s u b
```

This restores keyboard control, terminates processes, kills remaining
processes, syncs filesystems, remounts them read-only, and reboots. Unsaved work
is lost, but the filesystem risk is lower than an immediate reset.

Administrators can also invoke SysRq through `/proc/sysrq-trigger`. This path
bypasses the keyboard mask, so use it carefully:

```sh
echo s | sudo tee /proc/sysrq-trigger
echo f | sudo tee /proc/sysrq-trigger
```

## Diagnose the previous boot

After recovering or rebooting, inspect memory and the previous kernel log:

```sh
free -h
swapon --show
cat /proc/pressure/memory
cat /proc/pressure/io
journalctl --list-boots --no-pager
journalctl -b -1 -k --no-pager \
  | rg -i 'oom|out of memory|killed process|blocked for more than|hung task'
```

Also inspect earlyoom decisions from the affected boot:

```sh
journalctl -b -1 -u earlyoom --no-pager
```

Magic SysRq cannot recover every failure. A kernel hard lock, hardware fault,
or some GPU failures may prevent the keyboard handler from running.

## References

- [Linux Magic SysRq documentation](https://docs.kernel.org/admin-guide/sysrq.html)
- [earlyoom README](https://github.com/rfjakob/earlyoom/blob/v1.9.0/README.md)
- [earlyoom manual](https://github.com/rfjakob/earlyoom/blob/v1.9.0/MANPAGE.md)
- [systemd-oomd documentation](https://www.freedesktop.org/software/systemd/man/latest/systemd-oomd.html)

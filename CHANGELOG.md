# Changelog

## Unreleased

Nothing yet.

## 1.1.0 - 2026-12-16

- Optional `-Fix` cleanup plan and `-Undo` restore. It asks before every change, default No, and saves old values to `undo.json` first. Plain runs and `-Json` stay read-only.
- NVMe SMART log (spare, percentage used, media errors, total written), disk errors in the last 7 days, top writers since boot, GPU temperature/VRAM via nvidia-smi, and last restart time.
- Fixed a false “may be failing” on healthy SSDs (HealthStatus is a number, 0 = Healthy), a double colon in drive lines, run-together detail sentences, duplicate startup entries, and help text printing on one line.
- A few on-screen messages are worded less stiffly.

## 1.0.0 - 2026-12-16

First release, after a friend's SSD died without warning.

- One command, `pchealth`, checks drives, memory, processor, graphics driver, battery, devices, recent crashes, internet, antivirus/firewall, Windows activation and updates, and startup programs.
- Plain output: a verdict, a score out of 100, one short line per check, and a WHAT TO DO list when something needs attention.
- Flags for details, deep checks, JSON, a saved report, no admin, and no network.
- Hash-verified install into `%LOCALAPPDATA%\PCHealth`, with update and uninstall. Windows 10/11, PowerShell 5.1 and 7.

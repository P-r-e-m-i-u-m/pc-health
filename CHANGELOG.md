# Changelog

## Unreleased

Nothing yet.

## 1.2.0 - 2026-12-18

- SSD lifespan estimate from total data written and wear, with a small history file, a `-Tbw` rating option, and a plain Good / Watch it / Replace soon verdict. CrystalDiskInfo comparison and read-before-install notes in the README.

## 1.1.3 - 2026-12-17

- Added `pchealth -Share` (cleaned Details report for issues), friendlier issue templates, and labels. Readme now says plainly this is an early version tested on one laptop.

## 1.1.2 - 2026-12-17

- NVMe health log now always prints one line in `-Details` (values or a skip reason). Duplicate free-space and temperature lines removed. Top writers renamed to Disk activity with separate lines.

## 1.1.1 - 2026-12-16

- Fixed `-Details` splitting decimals into one word per line.
- Fixed absurd per-process CPU percentages (now matched by Id + start time, over 100% shown as unknown).
- Storage counters now come from `Get-PhysicalDisk | Get-StorageReliabilityCounter` first, so wear/temperature/errors stop showing as unknown on machines where that works.
- NVMe line always prints in `-Details`, values or a skip reason.
- `-Fix` prints the full plan before asking, top writers renamed to I/O writes, and `-Version` added.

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

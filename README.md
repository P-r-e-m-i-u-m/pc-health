# pc-health

[![CI](https://img.shields.io/github/actions/workflow/status/P-r-e-m-i-u-m/pc-health/ci.yml?branch=main)](https://github.com/P-r-e-m-i-u-m/pc-health/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

`pchealth` checks your Windows PC and tells you, in plain words, whether anything needs attention.

This is an early version. It works on my PC, and it will get things wrong on other PCs.

I built this after a friend's SSD died. He runs a lot of AI tools and local models, so his disk was always busy, and nobody saw the failure coming. I wanted one command anyone could run to get a straight answer, without reading a wall of event logs.

## Install

Paste this in PowerShell and press Enter:

```powershell
irm https://raw.githubusercontent.com/P-r-e-m-i-u-m/pc-health/main/install.ps1 | iex
```

Then type `pchealth`. You don't need admin to install. It goes in `%LOCALAPPDATA%\PCHealth`, adds itself to your PATH, and checks the SHA256 hash of the download before copying anything. Not sure yet? The same trick with `run.ps1` instead of `install.ps1` runs it once from a temp folder and installs nothing.

## What it looks like

A short run looks like this:

```text
Your PC is healthy. 1 thing needs attention. 96/100

[OK]  Storage      Drive is healthy. 97% life left. 39 C.
[OK]  Memory       Memory has room to spare.
[!]   Battery      Battery holds less charge than when it was new.
[OK]  Internet     Internet is working.

WHAT TO DO
1. Expect shorter time away from the charger. A replacement is optional for now.
```

Want cleanup too? `pchealth -Fix` shows a plan first and asks before every change. `pchealth -Undo` puts things back.

## What it checks

It looks at your drives (health warnings, free space, and the big folders AI tools leave behind, like Ollama models and Docker data), RAM and the page file, the processor, the graphics driver, battery wear, devices Windows reports as broken, recent blue screens and sudden shutdowns, your internet, antivirus and firewall, Windows activation and updates, and the programs that start with Windows. If a check can't run it says Skipped instead of guessing. Flags are listed in [docs/flags.md](docs/flags.md), and `pchealth -Help` shows them too.

## Is it safe?

pchealth never changes anything unless you run -Fix and say yes. Plain runs and -Json only read things. They don't change settings, delete files, install or remove programs, and it doesn't send your data anywhere (the internet check does one ping and one DNS lookup). The SHA256 check catches a broken or half-downloaded file, but it can't protect you if someone changes the repo itself. You can read every line of `install.ps1` and `pchealth.ps1` before running anything, and I'd encourage you to. Windows 10 and 11, PowerShell 5.1 or 7.

It asks for admin because a couple of checks need it (drive failure prediction is the main one). Click No and it carries on anyway, those checks just show as Skipped.

## Known limits

A few things to take with a grain of salt. Some PCs don't report temperature at all, and when they do it can be wrong, so I don't score you down for a weird sensor reading. An old graphics driver date doesn't mean it's broken, either. CPU load is just whatever it happens to be that second.

Honestly, I've mostly tested this on fresh Windows VMs in CI and with fake data in tests, not on lots of real laptops and old desktops. Odd hardware may confuse it. If you get a strange result, that's likely a bug in my checks. Please report it.

The NVMe SMART log reading (spare, percentage used, media errors) is new and experimental. I tested it on only a few drives, and CI VMs have no NVMe drives at all, so if it looks wrong on yours, please report it with what `pchealth -Details` printed.

## Why not CrystalDiskInfo?

CrystalDiskInfo is great. It shows a lot more SSD detail than I do, so if you want the raw numbers, use it. I built this for people who don't know what to check. One command covers the whole PC with plain words advice, and the SSD check is just one part of it.

## Contributing

Bugs and false alarms are welcome as issues. If you can, paste what `pchealth -Details` printed (delete anything personal first). Code details are in [CONTRIBUTING.md](CONTRIBUTING.md).

## Help me improve this

I've only tested this on one Windows 11 laptop. It will get things wrong on other PCs. If it does, please [open an issue](https://github.com/P-r-e-m-i-u-m/pc-health/issues/new/choose). I read all of them.

If it just worked on your PC, a one line report helps too. Type, rough age, and what result you got. That's enough for me to see which hardware it runs on.

MIT. See [LICENSE](LICENSE).

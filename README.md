# pc-health

One command to check your PC, in plain words.

Paste one line in PowerShell, then type `pchealth`. You get a short
answer like "Your PC is healthy. 94/100" and a simple list of anything
worth fixing. No error walls, no tech words.

pc-health only reads information. It never changes settings, files, or
programs, and it sends nothing anywhere (no telemetry).

## Install

Paste this one line in PowerShell and press Enter:

```powershell
irm https://raw.githubusercontent.com/P-r-e-m-i-u-m/pc-health/main/install.ps1 | iex
```

Then, in the same window, type:

```powershell
pchealth
```

That is it. No admin rights are needed to install. It installs to
`%LOCALAPPDATA%\PCHealth` and adds that folder to your user PATH.

The installer checks a SHA256 hash before installing, so a damaged or
tampered download is rejected.

## Try it without installing

```powershell
irm https://raw.githubusercontent.com/P-r-e-m-i-u-m/pc-health/main/run.ps1 | iex
```

This downloads the tool to a temp folder, checks its hash, runs it once,
and deletes the temp copy. Nothing is installed.

From a cloned repo you can also run a local build with flags:

```powershell
.\build.ps1
.\run.ps1 -Details
```

## Example output

```text
Your PC is healthy. 1 thing needs attention. 94/100

[OK]   Storage           Drive looks healthy and has free space.
[OK]   Memory            Memory has room to spare.
[!]    Battery           Battery holds less charge than when it was new.
[OK]   Internet          Internet is working.

WHAT TO DO
1. Expect shorter time away from the charger...
```

## What it checks

- **Storage** - SSD/drive health, failure warnings, free space, and
  the biggest space users (Ollama models, Docker data, caches)
- **Memory** - RAM use and the page file
- **Processor** - CPU load; heat when the PC reports it (said as
  "unknown" when it does not)
- **Graphics** - graphics card/device status and driver age
- **Battery** - battery wear (full charge vs design charge, from the
  Windows battery report). Desktops without a battery are expected
- **Devices** - driver problems, plus whether Wi-Fi, Bluetooth,
  camera, sound, and USB parts are found
- **Crashes** - blue screens, sudden shutdowns, and hardware errors
  in the last 30 days (90 with `-Deep`)
- **Internet** - reply time and website name lookup
- **Security** - antivirus and firewall. Windows Defender being off
  is fine when another antivirus is on
- **Windows** - whether Windows is activated and when updates last
  landed; a restart waiting to happen
- **Startup** - how many programs start with Windows

Every check is independent. If one cannot run, it is marked
"Skipped" and the rest still run. Missing values are shown as
unknown - pc-health never guesses numbers.

## Flags

| Flag | What it does |
| --- | --- |
| `-Details` | Shows more detail for every check |
| `-Deep` | Slower, deeper checks (more folders, 90 days of crashes) |
| `-Json` | Prints the result as JSON for other programs |
| `-Report` | Also saves `pchealth-report.txt` in the current folder |
| `-NoAdmin` | Does not ask for administrator rights |
| `-NoNetwork` | Skips the internet check |
| `-Help` | Shows help |

Example:

```powershell
pchealth -Details -Report
pchealth -Json -NoNetwork
```

pc-health asks for administrator rights automatically so more checks
can run. If you click **No**, it keeps going and marks those checks
as skipped. Adding `-Json` never pops up a prompt.

Exit codes: `0` healthy, `1` something needs attention,
`2` serious problem.

## Update

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/P-r-e-m-i-u-m/pc-health/main/install.ps1))) -Update
```

Or download `install.ps1` and run `.\install.ps1 -Update`.
Re-running the normal install line also updates.

## Uninstall

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/P-r-e-m-i-u-m/pc-health/main/install.ps1))) -Uninstall
```

Or download `install.ps1` and run `.\install.ps1 -Uninstall`.
This removes the install folder and its PATH entry.

## Good to know

- Works on Windows 10 and 11, in PowerShell 5.1 and PowerShell 7.
- Read-only: no settings are changed, nothing is deleted, no
  drivers are touched, and no data leaves your PC.
- A score below 100 usually just means one or two minor things
  (an old driver, a full disk) - read the "WHAT TO DO" list.
- If a check says "unknown", your PC simply does not report that
  detail. That is not counted against your score.

## Troubleshooting

- **`pchealth` not found right after install:** open a new PowerShell
  window and type `pchealth` again. The PATH update applies to new
  windows; the install line also updates the current window.
- **Blocked by execution policy:** the installed `pchealth` command
  runs with a per-process bypass, so no policy change is needed.
- **Some checks skipped:** run `pchealth` (not `-NoAdmin`) and allow
  the administrator prompt, or use `-Details` to see why each check
  was skipped.

## For developers

Source is split by check in `src/` (`src/Checks/*.ps1`, plus
`Helpers.ps1`, `Output.ps1`, and `Main.ps1`). Everything is pure
ASCII and PowerShell 5.1 compatible - no PS7-only syntax.

Build the single-file tool (writes `dist/pchealth.ps1` and its
SHA256 sidecar; the committed dist must match `build.ps1` output):

```powershell
.\build.ps1
```

Run the tests (Pester 5; all data is mocked, no real check runs):

```powershell
Install-Module Pester -RequiredVersion 5.5.0 -Scope CurrentUser -Force
Invoke-Pester -Path .\tests -Output Detailed
```

CI (`.github/workflows/ci.yml`) runs on `windows-latest` in both
PowerShell 5.1 and 7: build + SHA check, Pester tests, a real
`-Json` smoke run, the install / update / uninstall flow (local and
download), and the `run.ps1` smoke run.

## License

MIT. See [LICENSE](LICENSE).

# Flags

Mostly you just run `pchealth` and read the answer. These are for when you want a bit more, or a bit less.

```powershell
pchealth -Details    # show the numbers behind each line
pchealth -Deep       # slower. Also measures Downloads and Temp, and looks back 90 days for crashes instead of 30
pchealth -Json       # print JSON instead of the plain answer
pchealth -Report     # also save pchealth-report.txt in the current folder
pchealth -NoAdmin    # don't ask for admin rights (a few checks get skipped)
pchealth -NoNetwork  # skip the internet check
pchealth -Help       # show the short help
```

Two things worth knowing. `-Json` never pops up the admin prompt, because a script using JSON output usually can't deal with a popup in the middle. And the exit code means something: `0` healthy, `1` something needs attention, `2` a serious problem.

## Update and uninstall

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/P-r-e-m-i-u-m/pc-health/main/install.ps1))) -Update
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/P-r-e-m-i-u-m/pc-health/main/install.ps1))) -Uninstall
```

Or download `install.ps1` first and run `.\install.ps1 -Update` (or `-Uninstall`) yourself. Uninstall removes the install folder and takes its entry back out of your PATH. Just running the install line again also works as an update.

## Try it without installing

```powershell
irm https://raw.githubusercontent.com/P-r-e-m-i-u-m/pc-health/main/run.ps1 | iex
```

That downloads the tool into a temp folder, checks its hash, runs it, and deletes it afterwards. Nothing gets installed and your PATH doesn't change. One catch: pasting with `irm | iex` means you can't pass flags, so clone the repo and run `.\run.ps1 -Details` if you want flags without installing.

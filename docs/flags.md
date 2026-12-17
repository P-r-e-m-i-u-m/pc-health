# Flags

Mostly you just run `pchealth` and read the answer. These are for when you want a bit more, or a bit less.

```powershell
pchealth -Details    # show the numbers behind each line
pchealth -Deep       # slower. Also measures Downloads and Temp, and looks back 90 days for crashes instead of 30
pchealth -Json       # print JSON instead of the plain answer
pchealth -Report     # also save the report to your Desktop
pchealth -NoAdmin    # don't ask for admin rights (a few checks get skipped)
pchealth -NoNetwork  # skip the internet check
pchealth -Help       # show the short help
pchealth -Share      # cleaned Details report to paste into an issue
```

Two things worth knowing. `-Json` never pops up the admin prompt, because a script using JSON output usually can't deal with a popup in the middle. And the exit code means something: `0` healthy, `1` something needs attention, `2` a serious problem.

pchealth never changes anything unless you run -Fix and say yes. Plain runs and -Json stay read-only.

`-Share` prints the Details report with your Windows username, computer name, serial numbers, SID, and file paths replaced by X. Read it before you paste it anywhere.

## Cleanup (-Fix and -Undo)

```powershell
pchealth -Fix    # show a plan, ask before every change
pchealth -Undo   # put back what the last -Fix changed
```

`-Fix` lists startup entries, a few safe services, and running background apps, each with why it is suggested and how much RAM it uses now. Press Enter or type anything other than YES and nothing changes for that item. Type `all` at the first prompt to accept the safe group. Before it changes anything, `-Fix` saves the old values to `%LOCALAPPDATA%\PCHealth\undo.json`, and `-Undo` restores them.

What `-Fix` will never touch: Windows services, antivirus (Defender, McAfee, anything else), audio and input drivers, NVIDIA and Lenovo system services, Windows Update, and anything in System32. OneDrive is shown but the default answer stays No. Scheduled tasks are listed for info only and are never disabled. Edge background options can't be changed from outside, so `-Fix` prints one tip instead.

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

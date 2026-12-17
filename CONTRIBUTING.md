# Hacking on this

Short version: edit `src/`, run `.\build.ps1`, commit the rebuilt `dist/` too. CI checks that `dist/` matches what the build produces, so don't hand-edit the built file.

Tests are Pester 5, and they use fake data on purpose. The check functions talk to `Get-PcCim` and a few other wrappers, and the tests mock those, so running the tests never touches the real machine. CI is what runs the real thing, on `windows-latest` under both PowerShell 5.1 and 7.

```powershell
Install-Module Pester -RequiredVersion 5.5.0 -Scope CurrentUser -Force
.\build.ps1
Invoke-Pester -Path .\tests -Output Detailed
```

A few rules I try to stick to:

- It has to run on PowerShell 5.1 and 7. No ternary operators, no `??`, none of that. If it only works in 7, it doesn't go in.
- `.ps1` files stay pure ASCII. The build checks this and will moan if you add a smart quote.
- A new check goes in `src/Checks/`, gets added to the file list in `build.ps1`, and needs tests with mocked data.
- Anything the tool prints to a user should still make sense to someone who isn't a tech person. That's the whole point of the tool, so please keep new messages in plain words.
- Checks are read-only. If a check needs to change something to work, it's the wrong check.

Found a false alarm? Those are usually more useful than a crash report. Open an issue with the `-Details` output.

Small fixes welcome, open an issue first for big changes. Run the tests above and make sure CI is green before you push.

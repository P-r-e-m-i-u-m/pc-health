## What changed

<!-- Two or three sentences on why it changed. -->

## Checklist

- [ ] Ran `.\build.ps1` and committed the rebuilt `dist/`
- [ ] Ran the Pester tests (`Invoke-Pester -Path .\tests`)
- [ ] Still works on PowerShell 5.1 (no PS7-only syntax) and the `.ps1` files are ASCII only
- [ ] Any new message the tool prints still makes sense to a non-tech person

<!-- CI runs the build check, the tests, and the install/update/uninstall flow on both PowerShell versions. If CI goes red, that's the first thing to look at. -->

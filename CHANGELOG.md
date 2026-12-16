# Changelog

## Unreleased

- Rewrote the README and the rest of the docs. They read like a person now, praise included where it belongs (nowhere). Also added CONTRIBUTING, SECURITY, a code of conduct, issue/PR templates, and a short flags page under `docs/`.
- A few on-screen messages are worded less stiffly. Nothing changed about what gets checked.

## 1.0.0 - 2026-12-16

First release, after a friend's SSD died without warning.

- One command, `pchealth`, checks drives, memory, processor, graphics driver, battery, devices, recent crashes, internet, antivirus/firewall, Windows activation and updates, and startup programs.
- Plain output: a verdict, a score out of 100, one short line per check, and a WHAT TO DO list when something needs attention.
- Flags for details, deep checks, JSON, a saved report, no admin, and no network.
- Hash-verified install into `%LOCALAPPDATA%\PCHealth`, with update and uninstall. Windows 10/11, PowerShell 5.1 and 7.

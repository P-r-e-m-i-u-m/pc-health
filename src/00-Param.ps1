<#
.SYNOPSIS
    Checks your PC health and explains the result in plain words.

.DESCRIPTION
    Reads health information only. It never changes settings, files, or
    programs. Run it as: pchealth

.PARAMETER Details
    Shows more detail for every check.

.PARAMETER Deep
    Does slower, deeper checks (more folders, more history).

.PARAMETER Json
    Prints the result as JSON for other programs.

.PARAMETER Report
    Also saves the report as pchealth-report.txt on your Desktop.

.PARAMETER NoAdmin
    Does not ask for administrator rights. Some checks are skipped.

.PARAMETER NoNetwork
    Skips the internet check. Nothing is checked online.

.PARAMETER Fix
    Shows a plan of startup and background cleanups. Asks before every
    change, default No. Plain pchealth never changes anything.

.PARAMETER Undo
    Restores what the last -Fix run saved in undo.json.

.PARAMETER Help
    Shows this help text.

.PARAMETER Version
    Prints the version and exits.

.PARAMETER Share
    Prints a cleaned Details report for pasting into an issue.

.PARAMETER Tbw
    Rated endurance in TB written for the SSD lifespan estimate.

.EXAMPLE
    pchealth
    Shows a short health summary.

.EXAMPLE
    pchealth -Details
    Shows the short summary plus more detail.

.NOTES
    Version 1.2.0. No data is collected or sent anywhere. The only network activity is one ping and one DNS lookup for the internet check; turn it off with -NoNetwork.
#>
[CmdletBinding()]
param(
    [switch]$Details,
    [switch]$Deep,
    [switch]$Json,
    [switch]$Report,
    [switch]$NoAdmin,
    [switch]$NoNetwork,
    [switch]$Help,
    [switch]$Fix,
    [switch]$Undo,
    [switch]$Version,
    [switch]$Share,
    [double]$Tbw = 0
)

$script:PcHealthVersion = '1.2.0'
$script:PcAdminDenied = $false

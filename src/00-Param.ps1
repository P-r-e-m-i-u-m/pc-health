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

.PARAMETER Help
    Shows this help text.

.EXAMPLE
    pchealth
    Shows a short health summary.

.EXAMPLE
    pchealth -Details
    Shows the short summary plus more detail.

.NOTES
    Version 1.0.0. No data is sent anywhere.
#>
[CmdletBinding()]
param(
    [switch]$Details,
    [switch]$Deep,
    [switch]$Json,
    [switch]$Report,
    [switch]$NoAdmin,
    [switch]$NoNetwork,
    [switch]$Help
)

$script:PcHealthVersion = '1.0.0'
$script:PcAdminDenied = $false

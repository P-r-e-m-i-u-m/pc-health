<#
.SYNOPSIS
    Installs, updates, or removes pc-health for the current user.

.DESCRIPTION
    Installs to %LOCALAPPDATA%\PCHealth, adds that folder to your user
    PATH, and verifies the SHA256 hash before installing. No admin
    rights are needed to install.

    Install:  irm https://raw.githubusercontent.com/P-r-e-m-i-u-m/pc-health/main/install.ps1 | iex
    Update:   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/P-r-e-m-i-u-m/pc-health/main/install.ps1))) -Update
    Remove:   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/P-r-e-m-i-u-m/pc-health/main/install.ps1))) -Uninstall

.PARAMETER Update
    Downloads and installs the latest version over the old one.

.PARAMETER Uninstall
    Removes pc-health and its PATH entry.

.PARAMETER SourceDir
    Folder with pchealth.ps1 and pchealth.ps1.sha256 (used by tests).

.PARAMETER DownloadBaseUrl
    Base URL for the download (used by tests).

.PARAMETER InstallDir
    Install folder (used by tests). Default %LOCALAPPDATA%\PCHealth.

.PARAMETER FromDownload
    Always download, even when a local dist folder exists.
#>
[CmdletBinding()]
param(
    [switch]$Update,
    [switch]$Uninstall,
    [string]$SourceDir = '',
    [string]$DownloadBaseUrl = '',
    [string]$InstallDir = '',
    [switch]$FromDownload
)

$script:PcRepoOwner = 'P-r-e-m-i-u-m'
$script:PcRepoName = 'pc-health'
$script:PcRepoBranch = 'main'

function Get-PcExpectedHash {
    param([Parameter(Mandatory = $true)][string]$HashText)
    if ($HashText -match '([0-9a-fA-F]{64})') { return $Matches[1].ToLowerInvariant() }
    throw 'Hash file does not contain a SHA256 hash.'
}

function Update-PcUserPath {
    param(
        [Parameter(Mandatory = $true)][string]$Folder,
        [switch]$Remove
    )
    $targetFolder = $Folder.TrimEnd('\')
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if ($null -eq $userPath) { $userPath = '' }
    $entries = @()
    foreach ($entry in ($userPath -split ';')) {
        if (-not [string]::IsNullOrWhiteSpace($entry)) { $entries += $entry.Trim() }
    }
    $kept = @()
    $found = $false
    foreach ($entry in $entries) {
        if ($entry.TrimEnd('\') -eq $targetFolder) { $found = $true }
        else { $kept += $entry }
    }
    if ($Remove) {
        $newPath = ($kept -join ';')
    }
    elseif ($found) {
        $newPath = $userPath
    }
    else {
        $kept += $targetFolder
        $newPath = ($kept -join ';')
    }
    [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')

    $sessionEntries = @()
    foreach ($entry in (($env:Path) -split ';')) {
        if (-not [string]::IsNullOrWhiteSpace($entry) -and ($entry.Trim().TrimEnd('\') -ne $targetFolder)) {
            $sessionEntries += $entry.Trim()
        }
    }
    if (-not $Remove) { $sessionEntries += $targetFolder }
    $env:Path = ($sessionEntries -join ';')
}

function Test-PcSafeInstallDir {
    param([Parameter(Mandatory = $true)][string]$Path)
    $full = ''
    try { $full = [System.IO.Path]::GetFullPath($Path) } catch { return $false }
    $root = [System.IO.Path]::GetPathRoot($full)
    if ($full.TrimEnd('\') -eq $root.TrimEnd('\')) { return $false }
    if (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) {
        $profile = [System.IO.Path]::GetFullPath($env:USERPROFILE).TrimEnd('\')
        if ($full.TrimEnd('\') -eq $profile) { return $false }
    }
    if (-not [string]::IsNullOrWhiteSpace($env:SystemRoot)) {
        $winDir = [System.IO.Path]::GetFullPath($env:SystemRoot).TrimEnd('\')
        if ($full.TrimEnd('\') -eq $winDir) { return $false }
        if ($full.ToLowerInvariant().StartsWith(($winDir + '\system32').ToLowerInvariant())) { return $false }
    }
    return $true
}

function Invoke-PcDownloadFile {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$OutFile
    )
    try {
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
    }
    catch { }
    Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $OutFile -ErrorAction Stop
}

function Invoke-PcInstallerMain {
    param(
        [switch]$Update,
        [switch]$Uninstall,
        [string]$SourceDir = '',
        [string]$DownloadBaseUrl = '',
        [string]$InstallDir = '',
        [switch]$FromDownload
    )
    $staging = ''
    try {
        if ([string]::IsNullOrWhiteSpace($InstallDir)) {
            $InstallDir = Join-Path $env:LOCALAPPDATA 'PCHealth'
        }
        if (-not (Test-PcSafeInstallDir $InstallDir)) {
            Write-Output 'Install folder looks unsafe. Nothing was changed.'
            return 1
        }

        if ($Uninstall) {
            Update-PcUserPath -Folder $InstallDir -Remove
            if (Test-Path -LiteralPath $InstallDir) {
                Remove-Item -LiteralPath $InstallDir -Recurse -Force -ErrorAction Stop
                Write-Output 'pc-health was removed.'
            }
            else {
                Write-Output 'pc-health is not installed. Its PATH entry was removed if present.'
            }
            return 0
        }

        $wasInstalled = Test-Path -LiteralPath (Join-Path $InstallDir 'pchealth.ps1')
        $sourcePs1 = ''
        $sourceSha = ''

        if (-not [string]::IsNullOrWhiteSpace($SourceDir)) {
            $sourcePs1 = Join-Path $SourceDir 'pchealth.ps1'
            $sourceSha = Join-Path $SourceDir 'pchealth.ps1.sha256'
        }
        elseif ((-not $FromDownload) -and (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) -and (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'dist\pchealth.ps1'))) {
            $sourcePs1 = Join-Path $PSScriptRoot 'dist\pchealth.ps1'
            $sourceSha = Join-Path $PSScriptRoot 'dist\pchealth.ps1.sha256'
        }
        else {
            if ([string]::IsNullOrWhiteSpace($DownloadBaseUrl)) {
                $DownloadBaseUrl = 'https://raw.githubusercontent.com/' + $script:PcRepoOwner + '/' + $script:PcRepoName + '/' + $script:PcRepoBranch + '/dist'
            }
            $staging = Join-Path $env:TEMP ('pchealth-install-' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Force -Path $staging | Out-Null
            $sourcePs1 = Join-Path $staging 'pchealth.ps1'
            $sourceSha = Join-Path $staging 'pchealth.ps1.sha256'
            Invoke-PcDownloadFile -Url ($DownloadBaseUrl.TrimEnd('/') + '/pchealth.ps1') -OutFile $sourcePs1
            Invoke-PcDownloadFile -Url ($DownloadBaseUrl.TrimEnd('/') + '/pchealth.ps1.sha256') -OutFile $sourceSha
        }

        if (-not (Test-Path -LiteralPath $sourcePs1)) { throw 'Downloaded file pchealth.ps1 was not found.' }
        if (-not (Test-Path -LiteralPath $sourceSha)) { throw 'Hash file pchealth.ps1.sha256 was not found.' }
        $expected = Get-PcExpectedHash (Get-Content -LiteralPath $sourceSha -Raw)
        $actual = (Get-FileHash -LiteralPath $sourcePs1 -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $expected) { throw 'Download did not match its SHA256 hash. Nothing was installed.' }

        if (-not (Test-Path -LiteralPath $InstallDir)) {
            New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
        }
        Copy-Item -LiteralPath $sourcePs1 -Destination (Join-Path $InstallDir 'pchealth.ps1') -Force -ErrorAction Stop

        $wrapper = '@echo off' + "`r`n" + 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0pchealth.ps1" %*' + "`r`n"
        $encoding = New-Object System.Text.ASCIIEncoding
        [System.IO.File]::WriteAllText((Join-Path $InstallDir 'pchealth.cmd'), $wrapper, $encoding)

        Update-PcUserPath -Folder $InstallDir

        if ($Update -or $wasInstalled) {
            Write-Output 'pc-health updated.'
        }
        else {
            Write-Output 'pc-health installed.'
        }
        Write-Output 'Type pchealth and press Enter.'
        return 0
    }
    catch {
        $msg = ''
        try { $msg = $_.Exception.Message } catch { $msg = '' }
        Write-Output ('Install failed: ' + $msg)
        return 1
    }
    finally {
        if (-not [string]::IsNullOrWhiteSpace($staging) -and (Test-Path -LiteralPath $staging)) {
            Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $combined = @(Invoke-PcInstallerMain -Update:$Update -Uninstall:$Uninstall -SourceDir $SourceDir -DownloadBaseUrl $DownloadBaseUrl -InstallDir $InstallDir -FromDownload:$FromDownload)
    $code = 0
    if ($combined.Count -gt 0) {
        try { $code = [int]$combined[$combined.Count - 1] } catch { $code = 0 }
        if ($combined.Count -gt 1) {
            for ($i = 0; $i -lt ($combined.Count - 1); $i++) { Write-Output $combined[$i] }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { exit $code }
}

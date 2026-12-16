<#
.SYNOPSIS
    Tries pc-health without installing it.

.DESCRIPTION
    From a cloned repo it runs the local dist/pchealth.ps1. When pasted
    with irm | iex it downloads dist/pchealth.ps1, verifies its SHA256
    hash, runs it once, and deletes the temp copy. Nothing is added to
    PATH and nothing is installed.

    Try it:  irm https://raw.githubusercontent.com/P-r-e-m-i-u-m/pc-health/main/run.ps1 | iex
    Flags after iex are hard to pass, so for flags either clone the repo
    and run .\run.ps1 -Details, or install pc-health.

.PARAMETER RestArgs
    Any pchealth flags, for example -Details -NoNetwork -Json.
#>
[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$RestArgs = @()
)

function Get-PcRunExpectedHash {
    param([Parameter(Mandatory = $true)][string]$HashText)
    if ($HashText -match '([0-9a-fA-F]{64})') { return $Matches[1].ToLowerInvariant() }
    throw 'Hash file does not contain a SHA256 hash.'
}

function Invoke-PcRunMain {
    param([string[]]$RestArgs = @())
    $staging = ''
    try {
        $target = ''
        $localPs1 = ''
        if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
            $localPs1 = Join-Path $PSScriptRoot 'dist\pchealth.ps1'
        }
        if ((-not [string]::IsNullOrWhiteSpace($localPs1)) -and (Test-Path -LiteralPath $localPs1)) {
            $target = $localPs1
            $localSha = Join-Path $PSScriptRoot 'dist\pchealth.ps1.sha256'
            if (Test-Path -LiteralPath $localSha) {
                $expected = Get-PcRunExpectedHash (Get-Content -LiteralPath $localSha -Raw)
                $actual = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant()
                if ($actual -ne $expected) { throw 'Local file did not match its SHA256 hash. Nothing was run.' }
            }
        }
        else {
            try {
                [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
            }
            catch { }
            $baseUrl = 'https://raw.githubusercontent.com/P-r-e-m-i-u-m/pc-health/main/dist'
            $staging = Join-Path $env:TEMP ('pchealth-run-' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Force -Path $staging | Out-Null
            $target = Join-Path $staging 'pchealth.ps1'
            $shaFile = Join-Path $staging 'pchealth.ps1.sha256'
            Invoke-WebRequest -UseBasicParsing -Uri ($baseUrl + '/pchealth.ps1') -OutFile $target -ErrorAction Stop
            Invoke-WebRequest -UseBasicParsing -Uri ($baseUrl + '/pchealth.ps1.sha256') -OutFile $shaFile -ErrorAction Stop
            $expected = Get-PcRunExpectedHash (Get-Content -LiteralPath $shaFile -Raw)
            $actual = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actual -ne $expected) { throw 'Download did not match its SHA256 hash. Nothing was run.' }
        }

        $exePath = ''
        try { $exePath = (Get-Process -Id $PID).Path } catch { $exePath = '' }
        if ([string]::IsNullOrWhiteSpace($exePath)) { $exePath = 'powershell.exe' }
        & $exePath -NoProfile -ExecutionPolicy Bypass -File $target @RestArgs
        if ($null -eq $LASTEXITCODE) { return 0 }
        return [int]$LASTEXITCODE
    }
    catch {
        $msg = ''
        try { $msg = $_.Exception.Message } catch { $msg = '' }
        Write-Output ('pc-health could not run: ' + $msg)
        return 1
    }
    finally {
        if (-not [string]::IsNullOrWhiteSpace($staging) -and (Test-Path -LiteralPath $staging)) {
            Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $combined = @(Invoke-PcRunMain -RestArgs $RestArgs)
    $code = 0
    if ($combined.Count -gt 0) {
        try { $code = [int]$combined[$combined.Count - 1] } catch { $code = 0 }
        if ($combined.Count -gt 1) {
            for ($i = 0; $i -lt ($combined.Count - 1); $i++) { Write-Output $combined[$i] }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { exit $code }
}

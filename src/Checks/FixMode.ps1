# Opt-in fix mode (-Fix / -Undo). Plain pchealth and -Json never touch
# this file's actions. Every change asks first, default answer No,
# and every old value is saved to undo.json before anything changes.

$script:PcFixApprovedRunPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
$script:PcFixApprovedRun32Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32'
$script:PcFixApprovedFolderPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'

function Get-PcStartupApprovedBytes {
    # Task Manager format: 12 bytes, first byte 2 = enabled, 3 = disabled.
    param([Parameter(Mandatory = $true)][bool]$Enabled)
    $bytes = New-Object byte[] 12
    if ($Enabled) { $bytes[0] = 2 } else { $bytes[0] = 3 }
    return ,$bytes
}

function Test-PcStartupApprovedEnabled {
    param([AllowNull()]$Bytes)
    if (($null -eq $Bytes) -or ($Bytes.Length -lt 1)) { return $true }
    return ([byte]$Bytes[0] -eq 2)
}

function Get-PcStartupApprovedPath {
    param([Parameter(Mandatory = $true)][string]$Source)
    switch ($Source) {
        'Run32' { return $script:PcFixApprovedRun32Path }
        'StartupFolder' { return $script:PcFixApprovedFolderPath }
        default { return $script:PcFixApprovedRunPath }
    }
}

# Names and substrings that are never suggested, never changed.
# Windows services, antivirus, audio/input drivers, GPU vendor
# services, and system components live here. Matching is substring,
# case-insensitive, so variants like RealtekService still match.
$script:PcFixNeverTouch = @(
    'SecurityHealth', 'Windows Defender', 'Defender', 'McAfee', 'WinDefend',
    'Norton', 'Avast', 'AVG', 'Kaspersky', 'Bitdefender', 'ESET',
    'Realtek', 'RtkAudUService', 'Rtk', 'Audio Service',
    'NVIDIA', 'NvContainer', 'NvTelemetry', 'Touchpad', 'Synaptics', 'ELAN',
    'Lenovo', 'ImController', 'UDClient', 'Windows Update', 'wuauserv',
    'explorer', 'dwm', 'csrss', 'svchost', 'lsass', 'winlogon', 'System32',
    'SearchIndexer', 'Winmgmt', 'EventLog', 'RpcEptMapper', 'DcomLaunch'
)

# Apps that are fine to suggest disabling at startup when found.
$script:PcFixSuggestStartup = @(
    'utorrent', 'bittorrent', 'qBittorrent', 'transmission', 'deluge',
    'Docker Desktop', 'Ollama', 'Spotify', 'Discord', 'Steam', 'Rainmeter',
    'LocalSend', 'Comet', 'Brave', 'Opera', 'MicrosoftEdgeAutoLaunch',
    'Adobe', 'Dropbox', 'Zoom', 'Teams', 'Skype', 'Slack'
)

$script:PcFixSafeServices = @('chromoting')

function Test-PcFixProtected {
    param([AllowNull()][AllowEmptyString()][string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $true }
    $lower = $Name.ToLowerInvariant()
    foreach ($word in @($script:PcFixNeverTouch)) {
        if ($lower.Contains($word.ToLowerInvariant())) { return $true }
    }
    if ($lower -match 'system32') { return $true }
    return $false
}

function Test-PcFixSuggestStartup {
    param([AllowNull()][AllowEmptyString()][string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $false }
    if (Test-PcFixProtected $Name) { return $false }
    $lower = $Name.ToLowerInvariant()
    foreach ($word in @($script:PcFixSuggestStartup)) {
        if ($lower.Contains($word.ToLowerInvariant())) { return $true }
    }
    return $false
}

function Test-PcFixSafeService {
    param([AllowNull()][AllowEmptyString()][string]$Name)
    if ([string]::IsNullOrWhiteSpace($Name)) { return $false }
    if (Test-PcFixProtected $Name) { return $false }
    $lower = $Name.ToLowerInvariant()
    foreach ($word in @($script:PcFixSafeServices)) {
        if ($lower.Contains($word.ToLowerInvariant())) { return $true }
    }
    return $false
}

function Get-PcRegistryValueSafe {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Name
    )
    try {
        if (-not (Test-Path -LiteralPath $Path)) { return $null }
        $item = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop
        return $item.$Name
    }
    catch {
        return $null
    }
}

function Set-PcRegistryValueSafe {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Name,
        $Value
    )
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -Path $Path -Force -ErrorAction Stop | Out-Null
    }
    Set-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -Type Binary -ErrorAction Stop
}

function Get-PcStartupApprovedValue {
    param(
        [Parameter(Mandatory = $true)][string]$ApprovedPath,
        [Parameter(Mandatory = $true)][string]$ValueName
    )
    return (Get-PcRegistryValueSafe -Path $ApprovedPath -Name $ValueName)
}

function Set-PcStartupApproved {
    param(
        [Parameter(Mandatory = $true)][string]$ApprovedPath,
        [Parameter(Mandatory = $true)][string]$ValueName,
        [Parameter(Mandatory = $true)][bool]$Enabled
    )
    $bytes = Get-PcStartupApprovedBytes -Enabled $Enabled
    Set-PcRegistryValueSafe -Path $ApprovedPath -Name $ValueName -Value $bytes
}

function Get-PcFixUndoPath {
    $base = $env:LOCALAPPDATA
    if ([string]::IsNullOrWhiteSpace($base)) { $base = Join-Path $env:USERPROFILE 'AppData\Local' }
    return (Join-Path $base 'PCHealth\undo.json')
}

function Save-PcFixUndoPlan {
    param(
        [Parameter(Mandatory = $true)]$Plan,
        [string]$Path = ''
    )
    if ([string]::IsNullOrWhiteSpace($Path)) { $Path = Get-PcFixUndoPath }
    $dir = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($dir) -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    $obj = [PSCustomObject]@{
        Tool      = 'pc-health'
        Version   = $script:PcHealthVersion
        SavedAt   = (Get-Date).ToString('o')
        Items     = @($Plan)
    }
    $json = $obj | ConvertTo-Json -Depth 6
    $encoding = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $json, $encoding)
    return $Path
}

function Read-PcFixUndoPlan {
    param([string]$Path = '')
    if ([string]::IsNullOrWhiteSpace($Path)) { $Path = Get-PcFixUndoPath }
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $parsed = (Get-Content -LiteralPath $Path -Raw) | ConvertFrom-Json
    return $parsed
}

function Get-PcFixPlan {
    # Build the candidate list. Read-only: nothing is changed here.
    $plan = @()
    foreach ($entry in @(Get-PcFixStartupEntries)) {
        $name = [string]$entry.Name
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        $protected = Test-PcFixProtected $name
        $suggested = Test-PcFixSuggestStartup $name
        $isOneDrive = ($name -match 'OneDrive')
        $kind = 'Startup entry (folder shortcut)'
        if ($entry.Source -eq 'Run') { $kind = 'Startup entry (Run key)' }
        if ($entry.Source -eq 'Run32') { $kind = 'Startup entry (Run32 key)' }
        $why = 'This app starts with Windows and uses a little background time and power.'
        if ($protected) { $why = 'Kept. This is a Windows or driver part, so I never touch it.' }
        elseif ($isOneDrive) { $why = 'File sync starts too. It can be useful, so the default answer stays No.' }
        elseif (-not $suggested) { $why = 'Shown for info. I only suggest turning off well known background apps.' }
        $ramText = $null
        try { $ramText = Get-PcFixRunningRamText -ProcessHint $name } catch { $ramText = $null }
        $plan += [PSCustomObject]@{
            Key            = ('startup:' + $entry.Source + ':' + $name)
            Kind           = $kind
            Name           = $name
            Action         = $(if ($protected) { 'Protected' } elseif (($suggested -or $isOneDrive)) { 'Disable startup' } else { 'Info only' })
            DefaultYes     = $false
            Why            = $why
            RamNow         = $ramText
            Source         = [string]$entry.Source
            ApprovedPath   = (Get-PcStartupApprovedPath ([string]$entry.Source))
            ValueName      = $name
            OldApprovedHex = $(try { $v = Get-PcStartupApprovedValue -ApprovedPath (Get-PcStartupApprovedPath ([string]$entry.Source)) -ValueName $name; if ($null -eq $v) { $null } else { (($v | ForEach-Object { '{0:X2}' -f $_ }) -join '') } } catch { $null })
            ServiceName    = $null
            OldStartType   = $null
            ProcessNameTotal = $null
        }
    }

    foreach ($svc in @(Get-PcFixAutoServices)) {
        $svcName = [string]$svc.Name
        if (Test-PcFixProtected $svcName) { continue }
        $safe = Test-PcFixSafeService $svcName
        $display = ConvertTo-PcSafeText ([string]$svc.DisplayName)
        $title = $(if ([string]::IsNullOrWhiteSpace($display)) { $svcName } else { $display })
        $plan += [PSCustomObject]@{
            Key            = ('service:' + $svcName)
            Kind           = 'Service'
            Name           = $title
            Action         = $(if ($safe) { 'Set Manual and stop' } else { 'Info only' })
            DefaultYes     = $false
            Why            = $(if ($safe) { 'This service starts with Windows but rarely needs to. Manual still lets you start it when needed.' } else { 'Shown for info. I only change services I know are safe to make Manual.' })
            RamNow         = $null
            Source         = 'Service'
            ApprovedPath   = $null
            ValueName      = $null
            OldApprovedHex = $null
            ServiceName    = $svcName
            OldStartType   = 2
            ProcessNameTotal = $null
        }
    }

    foreach ($proc in @(Get-PcFixBackgroundProcesses)) {
        $pname = [string]$proc.Name
        if (Test-PcFixProtected $pname) { continue }
        $plan += [PSCustomObject]@{
            Key            = ('process:' + $pname)
            Kind           = 'Running app'
            Name           = $pname
            Action         = 'Close app'
            DefaultYes     = $false
            Why            = 'This app is running now. Closing it frees memory until you open it again. Save your work first.'
            RamNow         = $(try { '{0:N1} MB of RAM now' -f ([double]$proc.WorkingSetMB) } catch { $null })
            Source         = 'Process'
            ApprovedPath   = $null
            ValueName      = $null
            OldApprovedHex = $null
            ServiceName    = $null
            OldStartType   = $null
            ProcessNameTotal = $pname
        }
    }
    return $plan
}

function Get-PcFixStartupEntries {
    $entries = @()
    $seen = @{}
    foreach ($e in @(Get-PcFixRunEntries -Source 'Run')) {
        $k = ('Run|' + ([string]$e.Name).ToLowerInvariant())
        if ($seen.ContainsKey($k)) { continue }
        $seen[$k] = $true
        $entries += $e
    }
    foreach ($e in @(Get-PcFixRunEntries -Source 'Run32')) {
        $k = ('Run32|' + ([string]$e.Name).ToLowerInvariant())
        if ($seen.ContainsKey($k)) { continue }
        $seen[$k] = $true
        $entries += $e
    }
    $folder = Join-Path ([Environment]::GetFolderPath('Startup')) ''
    try {
        if (Test-Path -LiteralPath $folder) {
            foreach ($item in @(Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)) {
                $k = ('StartupFolder|' + ([string]$item).ToLowerInvariant())
                if ($seen.ContainsKey($k)) { continue }
                $seen[$k] = $true
                $entries += [PSCustomObject]@{ Name = [string]$item; Source = 'StartupFolder'; Command = '' }
            }
        }
    }
    catch { }
    return $entries
}

function Get-PcFixRunEntries {
    param([Parameter(Mandatory = $true)][string]$Source)
    $path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    if ($Source -eq 'Run32') { $path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run32' }
    $results = @()
    try {
        if (-not (Test-Path -LiteralPath $path)) { return @() }
        $props = (Get-ItemProperty -LiteralPath $path -ErrorAction Stop).PSObject.Properties
        foreach ($prop in $props) {
            if ($prop.Name -like 'PS*') { continue }
            $results += [PSCustomObject]@{ Name = [string]$prop.Name; Source = $Source; Command = [string]$prop.Value }
        }
    }
    catch { }
    return $results
}

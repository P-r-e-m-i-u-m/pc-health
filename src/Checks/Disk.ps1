# Storage check: drive health, failure prediction, free space, big folders.

function Get-PcHealthStorage {
    param([switch]$Deep)
    $details = @()
    $status = 'Ok'
    $advice = $null
    $summary = 'Drive looks healthy and has free space.'

    $logical = @(Get-PcCim -ClassName 'Win32_LogicalDisk' -Filter 'DriveType=3')
    $systemLetter = ''
    try { $systemLetter = $env:SystemDrive } catch { $systemLetter = 'C:' }
    $sysDrive = $logical | Where-Object { $_.DeviceID -eq $systemLetter } | Select-Object -First 1
    if ($null -eq $sysDrive) { $sysDrive = $logical | Select-Object -First 1 }

    $freeLine = 'Free space is unknown.'
    $lowSpace = $false
    $lowestPct = 100.0
    foreach ($d in $logical) {
        if (($null -ne $d.Size) -and ([double]$d.Size -gt 0)) {
            $pct = [double]$d.FreeSpace * 100.0 / [double]$d.Size
            if ($pct -lt $lowestPct) { $lowestPct = $pct }
            $details += ('Drive {0}: {1} free of {2} ({3:N0}% free).' -f $d.DeviceID, (Format-PcBytes ([double]$d.FreeSpace)), (Format-PcBytes ([double]$d.Size)), $pct)
        }
    }
    if ($null -ne $sysDrive) {
        $freeLine = ('System drive {0} has {1} free.' -f $sysDrive.DeviceID, (Format-PcBytes ([double]$sysDrive.FreeSpace)))
        if (($null -ne $sysDrive.Size) -and ([double]$sysDrive.Size -gt 0)) {
            $sysPct = [double]$sysDrive.FreeSpace * 100.0 / [double]$sysDrive.Size
            if ($sysPct -lt 10) { $lowSpace = $true }
        }
    }

    $diskBad = $false
    try {
        $disks = @(Get-PcCim -ClassName 'Win32_DiskDrive')
        foreach ($disk in $disks) {
            $details += ('Disk: {0} - status {1}.' -f (ConvertTo-PcSafeText ([string]$disk.Model)), (ConvertTo-PcSafeText ([string]$disk.Status)))
            if (-not [string]::IsNullOrWhiteSpace([string]$disk.Status) -and ([string]$disk.Status -ne 'OK')) { $diskBad = $true }
        }
    }
    catch {
        $details += 'Disk model and status are unknown.'
    }

    $predictBad = $false
    $predictUnknown = $false
    try {
        $predict = @(Get-PcCim -Namespace 'root\wmi' -ClassName 'MSStorageDriver_FailurePredictStatus')
        foreach ($p in $predict) {
            if ($p.PredictFailure -eq $true) { $predictBad = $true }
        }
        if ($predict.Count -eq 0) { $predictUnknown = $true }
    }
    catch {
        $predictUnknown = $true
    }

    $physicalBad = $false
    $physicalSeen = $false
    try {
        $physical = @(Get-PcCim -Namespace 'root\Microsoft\Windows\Storage' -ClassName 'MSFT_PhysicalDisk')
        foreach ($pd in $physical) {
            $physicalSeen = $true
            $hs = ''
            try { $hs = [string]$pd.HealthStatus } catch { $hs = '' }
            if (-not [string]::IsNullOrWhiteSpace($hs) -and ($hs -ne 'Healthy')) { $physicalBad = $true }
            $details += ('Drive health: {0}.' -f $(if ([string]::IsNullOrWhiteSpace($hs)) { 'unknown' } else { ConvertTo-PcSafeText $hs }))
        }
    }
    catch {
        $details += 'Detailed drive health is unknown.'
    }

    try {
        $smart = @(Get-PcCim -Namespace 'root\wmi' -ClassName 'MSStorageDriver_FailurePredictData')
        if ($smart.Count -gt 0) {
            $details += 'Drive warning data was found. Temperature and error counts inside it have no clear units, so they are not guessed.'
        }
    }
    catch {
        $details += 'Drive temperature and error counts are unknown on this PC.'
    }
    if ($predictUnknown -and $script:PcAdminDenied) {
        $details += 'Failure prediction was skipped because administrator rights were not given.'
    }

    $spaceUsers = @()
    try { $spaceUsers = @(Get-PcKnownSpaceUsers -Deep:$Deep) } catch { $spaceUsers = @() }
    foreach ($u in ($spaceUsers | Select-Object -First 3)) {
        $details += ('Big space user: {0} uses about {1}.' -f $u.Name, (Format-PcBytes ([double]$u.Bytes)))
    }

    if ($predictBad -or $physicalBad -or $diskBad) {
        $status = 'Fail'
        $summary = 'Warning signs from your drive. It may be failing.'
        $advice = 'Back up your files today.'
    }
    elseif ($lowSpace -or ($lowestPct -lt 10)) {
        $status = 'Warn'
        $summary = 'Space is low on at least one drive.'
        $advice = 'Free up space. Start with big folders like downloads, videos, and app caches.'
        if ($spaceUsers.Count -gt 0) {
            $advice = ('Free up space. Biggest found: {0} (about {1}).' -f $spaceUsers[0].Name, (Format-PcBytes ([double]$spaceUsers[0].Bytes)))
        }
    }
    elseif ($predictUnknown -and -not $physicalSeen) {
        $details += $freeLine
        $status = 'Ok'
        $summary = 'No drive warning was found. Some drive details are unknown.'
    }
    else {
        $details += $freeLine
    }

    return (New-PcResult -Category 'Storage' -Status $status -Summary $summary -Detail $details -Advice $advice)
}

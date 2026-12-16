# Memory (RAM) and page file check.

function Get-PcHealthMemory {
    $osList = @(Get-PcCim -ClassName 'Win32_OperatingSystem')
    $os = $osList | Select-Object -First 1
    if ($null -eq $os) {
        return (New-PcResult -Category 'Memory' -Status 'Skipped' -Summary 'Skipped - memory info is unknown.')
    }
    $totalKB = [double]$os.TotalVisibleMemorySize
    $freeKB = [double]$os.FreePhysicalMemory
    $usedPct = 100.0
    if ($totalKB -gt 0) { $usedPct = ($totalKB - $freeKB) * 100.0 / $totalKB }
    $details = @()
    $details += ('Memory: {0} total, {1} free ({2:N0}% used right now).' -f (Format-PcBytes ($totalKB * 1024)), (Format-PcBytes ($freeKB * 1024)), $usedPct)

    $pageWarn = $false
    try {
        $pages = @(Get-PcCim -ClassName 'Win32_PageFileUsage')
        foreach ($pf in $pages) {
            $alloc = [double]$pf.AllocatedBaseSize
            $used = [double]$pf.CurrentUsage
            $details += ('Page file: {0} MB used of {1} MB.' -f $used, $alloc)
            if (($alloc -gt 0) -and (($used * 100.0 / $alloc) -ge 85)) { $pageWarn = $true }
        }
        if ($pages.Count -eq 0) { $details += 'Page file is unknown or not present.' }
    }
    catch {
        $details += 'Page file info is unknown.'
    }

    if ((100.0 - $usedPct) -lt 10 -or $pageWarn) {
        return (New-PcResult -Category 'Memory' -Status 'Warn' -Summary 'Memory is nearly full right now.' -Detail $details -Advice 'Close apps you''re not using, then restart the PC.')
    }
    return (New-PcResult -Category 'Memory' -Status 'Ok' -Summary 'Memory has room to spare.' -Detail $details)
}

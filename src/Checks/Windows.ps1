# Windows updates and activation check (read-only).

function Get-PcHealthWindows {
    $details = @()
    $activationText = 'Activation is unknown.'
    $activationBad = $false
    try {
        $products = @(Get-PcCim -Namespace 'root\cimv2' -ClassName 'SoftwareLicensingProduct' -Filter 'PartialProductKey IS NOT NULL')
        $licensed = @($products | Where-Object { [int]$_.LicenseStatus -eq 1 })
        if ($licensed.Count -gt 0) {
            $activationText = 'Windows activation looks fine.'
        }
        elseif ($products.Count -gt 0) {
            $activationBad = $true
            $activationText = 'Windows activation needs attention.'
        }
        else {
            $activationText = 'Activation is unknown.'
        }
    }
    catch {
        $activationText = 'Activation is unknown.'
    }
    $details += $activationText

    $latest = $null
    try {
        $fixes = @(Get-PcCim -ClassName 'Win32_QuickFixEngineering')
        $parsed = @()
        foreach ($fix in $fixes) {
            $d = $null
            try { $d = [datetime]$fix.InstalledOn } catch { $d = $null }
            if ($null -ne $d) { $parsed += $d }
        }
        if ($parsed.Count -gt 0) { $latest = ($parsed | Sort-Object -Descending | Select-Object -First 1) }
    }
    catch {
        $latest = $null
    }

    $updateAgeDays = $null
    if ($null -ne $latest) {
        $updateAgeDays = ([datetime]::Now - $latest).TotalDays
        $details += ('Last Windows update found: {0} (about {1:N0} days ago).' -f $latest.ToString('yyyy-MM-dd'), $updateAgeDays)
    }
    else {
        $details += 'Last Windows update date is unknown.'
    }

    $pending = $false
    try {
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $pending = $true }
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $pending = $true }
    }
    catch { $pending = $false }
    if ($pending) { $details += 'A restart is waiting for updates to finish.' }

    if ($activationBad) {
        $advice = 'Open Settings, then System, then Activation and follow the steps there.'
        if ($pending) { $advice += ' Restart the PC when you can.' }
        return (New-PcResult -Category 'Windows' -Status 'Warn' -Summary 'Windows activation needs attention.' -Detail $details -Advice $advice)
    }
    if (($null -ne $updateAgeDays) -and ($updateAgeDays -gt 45)) {
        $adviceText = 'Open Settings, then Windows Update, and install updates.'
        if ($pending) { $adviceText += ' Restart the PC when updates ask you to.' }
        return (New-PcResult -Category 'Windows' -Status 'Warn' -Summary 'Windows updates may be missing.' -Detail $details -Advice $adviceText)
    }
    if ($pending) {
        return (New-PcResult -Category 'Windows' -Status 'Warn' -Summary 'Windows is waiting for a restart to finish updates.' -Detail $details -Advice 'Restart the PC when you can.')
    }
    return (New-PcResult -Category 'Windows' -Status 'Ok' -Summary 'Windows looks up to date.' -Detail $details)
}

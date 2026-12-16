# Crashes: blue screens, sudden shutdowns, hardware errors.

function Get-PcHealthCrashes {
    param([switch]$Deep)
    $days = 30
    if ($Deep) { $days = 90 }
    $start = (Get-Date).AddDays(-$days)
    $details = @()

    $systemEvents = @(Get-PcWinEventSafe -LogName 'System' -Id @(1001, 6008, 41) -StartTime $start -MaxEvents 100)
    $blue = @($systemEvents | Where-Object { [int]$_.Id -eq 1001 })
    $unexpected = @($systemEvents | Where-Object { ([int]$_.Id -eq 6008) -or ([int]$_.Id -eq 41) })

    $whea = @()
    try {
        $whea = @(Get-PcWinEventSafe -LogName 'System' -Id @(18, 19, 20) -StartTime $start -MaxEvents 50)
        $whea = @($whea | Where-Object { ([string]$_.ProviderName) -match 'WHEA' })
    }
    catch {
        $details += 'Hardware error history is unknown.'
        $whea = @()
    }

    $details += ('In the last {0} days: {1} blue screen(s), {2} sudden shutdown(s), {3} hardware error(s).' -f $days, $blue.Count, $unexpected.Count, $whea.Count)
    foreach ($ev in ($blue | Select-Object -First 2)) {
        $details += ('Blue screen: {0}.' -f ([datetime]$ev.TimeCreated).ToString('yyyy-MM-dd HH:mm'))
    }
    foreach ($ev in ($unexpected | Select-Object -First 2)) {
        $details += ('Sudden shutdown: {0}.' -f ([datetime]$ev.TimeCreated).ToString('yyyy-MM-dd HH:mm'))
    }
    foreach ($ev in ($whea | Select-Object -First 2)) {
        $details += ('Hardware error: {0}.' -f ([datetime]$ev.TimeCreated).ToString('yyyy-MM-dd HH:mm'))
    }

    if (($blue.Count -ge 2) -or ($whea.Count -ge 3)) {
        return (New-PcResult -Category 'Crashes' -Status 'Fail' -Summary 'This PC has crashed more than once recently.' -Detail $details -Advice 'Back up important files. Update Windows and drivers, then check again.')
    }
    if (($blue.Count -ge 1) -or ($whea.Count -ge 1) -or ($unexpected.Count -ge 2)) {
        return (New-PcResult -Category 'Crashes' -Status 'Warn' -Summary 'This PC crashed or shut down suddenly recently.' -Detail $details -Advice 'Note when it happens. Update Windows and drivers, and back up important files.')
    }
    if ($unexpected.Count -eq 1) {
        return (New-PcResult -Category 'Crashes' -Status 'Warn' -Summary 'This PC shut down suddenly once recently.' -Detail $details -Advice 'It may have been a power cut. If it happens again, back up your files.')
    }
    return (New-PcResult -Category 'Crashes' -Status 'Ok' -Summary 'No recent crashes were found.' -Detail $details)
}

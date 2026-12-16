# Driver problems and working parts (Wi-Fi, Bluetooth, camera, sound, USB).

function Get-PcHealthDevices {
    $details = @()
    $problems = @()
    $entities = @()
    try {
        $entities = @(Get-PcCim -ClassName 'Win32_PnPEntity')
        foreach ($e in $entities) {
            $code = 0
            try { if ($null -ne $e.ConfigManagerErrorCode) { $code = [int]$e.ConfigManagerErrorCode } } catch { $code = 0 }
            if ($code -ne 0) { $problems += $e }
        }
    }
    catch {
        $details += 'Device problem list is unknown.'
    }

    $checks = @(
        @{ Label = 'Wi-Fi'; Pattern = 'Wi-Fi|Wireless|802.11' }
        @{ Label = 'Bluetooth'; Pattern = 'Bluetooth' }
        @{ Label = 'Camera'; Pattern = 'Camera|Webcam' }
    )
    $foundText = @()
    try {
        $allPnp = $entities
        if ($allPnp.Count -eq 0) { $allPnp = @(Get-PcCim -ClassName 'Win32_PnPEntity') }
        foreach ($c in $checks) {
            $hit = $allPnp | Where-Object { ([string]$_.Name) -match $c.Pattern } | Select-Object -First 1
            if ($null -ne $hit) { $foundText += ($c.Label + ' found') }
            else { $foundText += ($c.Label + ' not found') }
        }
    }
    catch {
        $details += 'Wi-Fi, Bluetooth, and camera presence is unknown.'
    }
    try {
        $sound = @(Get-PcCim -ClassName 'Win32_SoundDevice')
        if ($sound.Count -gt 0) { $foundText += 'Sound found' } else { $foundText += 'Sound not found' }
    }
    catch { $foundText += 'Sound unknown' }
    try {
        $usb = @(Get-PcCim -ClassName 'Win32_USBController')
        if ($usb.Count -gt 0) { $foundText += 'USB found' } else { $foundText += 'USB not found' }
    }
    catch { $foundText += 'USB unknown' }
    $details += ('Parts: ' + ($foundText -join ', ') + '. Not found does not always mean the PC is broken - some PCs simply do not have that part.')

    foreach ($p in ($problems | Select-Object -First 5)) {
        $details += ('Problem device: ' + (ConvertTo-PcSafeText ([string]$p.Name)))
    }

    if ($problems.Count -ge 5) {
        return (New-PcResult -Category 'Devices' -Status 'Fail' -Summary ($problems.Count.ToString() + ' devices have a problem.') -Detail $details -Advice 'Open Device Manager and update drivers for the devices listed. Restart after each update.')
    }
    if ($problems.Count -ge 1) {
        return (New-PcResult -Category 'Devices' -Status 'Warn' -Summary ((Format-PcCount $problems.Count 'device has' 'devices have') + ' a problem.') -Detail $details -Advice 'Update the driver for that device. Run pchealth -Details to see its name.')
    }
    return (New-PcResult -Category 'Devices' -Status 'Ok' -Summary 'No device problems were found.' -Detail $details)
}

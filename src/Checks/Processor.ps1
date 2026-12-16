# Processor (CPU) load and heat check.

function Get-PcHealthProcessor {
    $cpus = @(Get-PcCim -ClassName 'Win32_Processor')
    $cpu = $cpus | Select-Object -First 1
    if ($null -eq $cpu) {
        return (New-PcResult -Category 'Processor' -Status 'Skipped' -Summary 'Skipped - processor info is unknown.')
    }
    $details = @()
    $name = ConvertTo-PcSafeText ([string]$cpu.Name)
    if (-not [string]::IsNullOrWhiteSpace($name)) { $details += ('Processor: ' + $name + '.') }
    $load = $null
    try { if ($null -ne $cpu.LoadPercentage) { $load = [int]$cpu.LoadPercentage } } catch { $load = $null }
    if ($null -ne $load) { $details += ('Processor load just now: {0}%. This is a moment in time, so one high reading alone is not a fault.' -f $load) }

    $tempC = $null
    try {
        $zones = @(Get-PcCim -Namespace 'root\wmi' -ClassName 'MSAcpi_ThermalZoneTemperature')
        $zone = $zones | Select-Object -First 1
        if (($null -ne $zone) -and ($null -ne $zone.CurrentTemperature)) {
            $tempC = ([double]$zone.CurrentTemperature / 10.0) - 273.15
        }
    }
    catch {
        $tempC = $null
    }
    if ($null -ne $tempC) {
        $details += ('Reported temperature near the processor: {0:N0} C.' -f $tempC)
    }
    else {
        $details += 'Processor temperature is unknown on this PC.'
    }

    if (($null -ne $tempC) -and ($tempC -ge 95)) {
        return (New-PcResult -Category 'Processor' -Status 'Fail' -Summary 'The processor area is very hot.' -Detail $details -Advice 'Save your work, close heavy programs, and let the PC cool down. Check the vents are not blocked.')
    }
    if (($null -ne $tempC) -and ($tempC -ge 85)) {
        return (New-PcResult -Category 'Processor' -Status 'Warn' -Summary 'The processor area is hot.' -Detail $details -Advice 'Close heavy programs and check the vents are not blocked.')
    }
    if (($null -ne $load) -and ($load -ge 95)) {
        return (New-PcResult -Category 'Processor' -Status 'Warn' -Summary 'The processor is very busy right now.' -Detail $details -Advice 'If the PC feels slow, close apps you are not using and check again later.')
    }
    return (New-PcResult -Category 'Processor' -Status 'Ok' -Summary 'Processor looks fine.' -Detail $details)
}

# Graphics card (GPU) and driver age check.

function Get-PcHealthGraphics {
    $gpus = @(Get-PcCim -ClassName 'Win32_VideoController')
    $gpus = @($gpus | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.Name) })
    if ($gpus.Count -eq 0) {
        return (New-PcResult -Category 'Graphics' -Status 'Skipped' -Summary 'Skipped - graphics info is unknown.')
    }
    $details = @()
    $worst = 'Ok'
    $oldestYears = 0.0
    $badStatus = $false
    foreach ($gpu in $gpus) {
        $line = 'Graphics: ' + (ConvertTo-PcSafeText ([string]$gpu.Name)) + '.'
        $details += $line
        if (-not [string]::IsNullOrWhiteSpace([string]$gpu.DriverVersion)) {
            $details += ('Driver version: {0}.' -f (ConvertTo-PcSafeText ([string]$gpu.DriverVersion)))
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$gpu.Status) -and ([string]$gpu.Status -ne 'OK')) { $badStatus = $true }
        $driverDate = $null
        try { $driverDate = [datetime]$gpu.DriverDate } catch { $driverDate = $null }
        if ($null -ne $driverDate) {
            $years = ([datetime]::UtcNow - $driverDate).TotalDays / 365.25
            if ($years -gt $oldestYears) { $oldestYears = $years }
            $details += ('Driver date: {0} (about {1:N1} years ago).' -f $driverDate.ToString('yyyy-MM-dd'), $years)
        }
        else {
            $details += 'Driver date is unknown.'
        }
    }
    if ($badStatus) {
        return (New-PcResult -Category 'Graphics' -Status 'Fail' -Summary 'A graphics device reports a problem.' -Detail $details -Advice 'Update the graphics driver from the maker of your PC or graphics card.')
    }
    if ($oldestYears -ge 3) {
        $worst = 'Warn'
        return (New-PcResult -Category 'Graphics' -Status $worst -Summary 'Your graphics driver is old.' -Detail $details -Advice 'Update the graphics driver. Windows Update or the PC maker website is safest.')
    }
    return (New-PcResult -Category 'Graphics' -Status 'Ok' -Summary 'Graphics looks fine.' -Detail $details)
}

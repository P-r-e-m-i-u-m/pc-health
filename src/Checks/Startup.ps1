# Startup programs check.

function Get-PcHealthStartup {
    param([switch]$Deep)
    $items = @(Get-PcCim -ClassName 'Win32_StartupCommand')
    $details = @()
    $details += ('Programs that start with Windows: {0}.' -f $items.Count)
    $names = @()
    foreach ($i in $items) {
        $n = ConvertTo-PcSafeText ([string]$i.Name)
        if (-not [string]::IsNullOrWhiteSpace($n)) { $names += $n }
    }
    if ($names.Count -gt 0) {
        $show = $names
        if (-not $Deep) { $show = @($names | Select-Object -First 10) }
        $details += ('Startup list: ' + ($show -join ', ') + '.')
    }
    if ($items.Count -gt 15) {
        return (New-PcResult -Category 'Startup' -Status 'Warn' -Summary 'Many programs start with Windows. This can make startup slow.' -Detail $details -Advice 'In Task Manager, turn off startup apps you do not need right away.')
    }
    return (New-PcResult -Category 'Startup' -Status 'Ok' -Summary 'Startup programs look fine.' -Detail $details)
}

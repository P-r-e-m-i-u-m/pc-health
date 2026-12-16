# Startup programs check.

function Get-PcHealthStartup {
    param([switch]$Deep)
    $items = @(Get-PcCim -ClassName 'Win32_StartupCommand')
    $details = @()
    # OneDrive sometimes registers twice (HKCU and HKLM). Count and
    # list unique names so a duplicate doesn't inflate the total.
    $nameSet = @{}
    $names = @()
    foreach ($i in $items) {
        $n = ConvertTo-PcSafeText ([string]$i.Name)
        if ([string]::IsNullOrWhiteSpace($n)) { continue }
        $key = $n.ToLowerInvariant()
        if (-not $nameSet.ContainsKey($key)) {
            $nameSet[$key] = $true
            $names += $n
        }
    }
    $uniqueCount = $names.Count
    $details += ('Programs that start with Windows: {0}.' -f $uniqueCount)
    if ($uniqueCount -ne $items.Count) {
        $details += ('Windows listed {0} startup entries, but some names appear twice, so I counted {1} unique programs.' -f $items.Count, $uniqueCount)
    }
    if ($names.Count -gt 0) {
        $show = $names
        if (-not $Deep) { $show = @($names | Select-Object -First 10) }
        $details += ('Startup list: ' + ($show -join ', ') + '.')
    }
    if ($uniqueCount -gt 25) {
        return (New-PcResult -Category 'Startup' -Status 'Warn' -Summary 'Many programs start with Windows. This can make startup slow.' -Detail $details -Advice 'Turn off startup apps you do not need right away, in Task Manager.')
    }
    return (New-PcResult -Category 'Startup' -Status 'Ok' -Summary 'Startup programs look fine.' -Detail $details)
}

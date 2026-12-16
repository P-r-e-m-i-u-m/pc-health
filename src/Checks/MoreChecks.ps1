# Extra checks: disk errors in the System log, top writers since boot,
# last restart, and NVIDIA GPU temperature/VRAM via nvidia-smi.

function Get-PcDiskEventCount7Days {
    $start = (Get-Date).AddDays(-7)
    $all = @()
    foreach ($provider in @('disk', 'Ntfs', 'stornvme', 'storahci')) {
        try {
            $rawEvents = Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = $provider; StartTime = $start; Level = 1, 2, 3 } -MaxEvents 100 -ErrorAction Stop
            foreach ($ev in @($rawEvents)) { if ($null -ne $ev) { $all += $ev } }
        }
        catch {
            $msg = ''
            try { $msg = $_.Exception.Message } catch { $msg = '' }
            if ($msg -match 'No events|no matching events|No entries') { continue }
            # A provider that is not installed errors the same way.
            # Treat any single provider failure as zero events so the
            # other providers still count.
            continue
        }
    }
    return $all.Count
}

function Get-PcTopWriters {
    param([int]$Count = 5)
    $procs = @(Get-PcCim -ClassName 'Win32_Process' -Property @('Name', 'WriteTransferCount'))
    $top = @($procs | Where-Object { $null -ne $_.WriteTransferCount } | Sort-Object -Property WriteTransferCount -Descending | Select-Object -First $Count)
    $results = @()
    foreach ($p in $top) {
        $results += [PSCustomObject]@{ Name = (ConvertTo-PcSafeText ([string]$p.Name)); Bytes = [double]$p.WriteTransferCount }
    }
    return $results
}

function Get-PcLastRestartDays {
    $osList = @(Get-PcCim -ClassName 'Win32_OperatingSystem')
    $os = $osList | Select-Object -First 1
    if ($null -eq $os) { return $null }
    $lastBoot = $null
    try { $lastBoot = [datetime]$os.LastBootUpTime } catch { $lastBoot = $null }
    if ($null -eq $lastBoot) { return $null }
    return ([datetime]::Now - $lastBoot).TotalDays
}

function ConvertTo-PcCpuPercent {
    # delta CPU seconds / elapsed seconds / cores * 100. Above 100
    # means clock or identity mismatch, so it is unknown, not a number.
    param(
        [double]$DeltaSeconds,
        [double]$ElapsedSeconds,
        [int]$Cores
    )
    if ($ElapsedSeconds -le 0 -or $Cores -lt 1 -or $DeltaSeconds -lt 0) { return $null }
    $pct = ($DeltaSeconds / $ElapsedSeconds / $Cores) * 100.0
    if ($pct -gt 100) { return $null }
    return $pct
}

function Get-PcCpuSample10s {
    # Read-only 10 second per-process CPU sample. Matches each
    # process by Id and StartTime across both snapshots.
    $cores = 1
    try { $cores = [int]$env:NUMBER_OF_PROCESSORS } catch { $cores = 1 }
    if ($cores -lt 1) { $cores = 1 }
    $before = @{}
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        try {
            $key = ([string]$p.Id) + '|' + ([string]$p.StartTime.Ticks)
            $before[$key] = [double]$p.CPU
        }
        catch { }
    }
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    Start-Sleep -Seconds 10
    $watch.Stop()
    $elapsed = $watch.Elapsed.TotalSeconds
    $rows = @()
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        try {
            $key = ([string]$p.Id) + '|' + ([string]$p.StartTime.Ticks)
            if (-not $before.ContainsKey($key)) { continue }
            $delta = [double]$p.CPU - [double]$before[$key]
            if ($delta -le 0) { continue }
            $pct = ConvertTo-PcCpuPercent -DeltaSeconds $delta -ElapsedSeconds $elapsed -Cores $cores
            if ($null -eq $pct) { continue }
            if ($pct -le 5) { continue }
            $rows += [PSCustomObject]@{ Name = [string]$p.ProcessName; Percent = [double]$pct }
        }
        catch { }
    }
    return @($rows | Sort-Object -Property Percent -Descending | Select-Object -First 5)
}

function Get-PcHealthDiskErrors {
    $count = Get-PcDiskEventCount7Days
    $details = @(('Disk errors in the last 7 days: {0}.' -f $count))
    if ($count -ge 10) {
        return (New-PcResult -Category 'Disk errors' -Status 'Fail' -Summary 'Lots of disk errors this week.' -Detail $details -Advice 'Back up important files today and run a disk check.')
    }
    if ($count -ge 1) {
        return (New-PcResult -Category 'Disk errors' -Status 'Warn' -Summary 'Disk errors were logged this week.' -Detail $details -Advice 'Copy important files somewhere safe, just in case.')
    }
    return (New-PcResult -Category 'Disk errors' -Status 'Ok' -Summary 'No disk errors this week.' -Detail $details)
}

function Get-PcHealthTopWriters {
    $writers = @(Get-PcTopWriters -Count 5)
    if ($writers.Count -eq 0) {
        return (New-PcResult -Category 'I/O writes since startup (can include non-disk activity)' -Status 'Skipped' -Summary 'Skipped - no process data was found.')
    }
    $details = @()
    $rank = 0
    foreach ($w in $writers) {
        $rank++
        $details += ('{0}. {1} wrote about {2} since startup.' -f $rank, $w.Name, (Format-PcBytes $w.Bytes))
    }
    $advice = $null
    $lifeLeft = $script:PcStorageLifeLeft
    if (($null -ne $lifeLeft) -and ([double]$lifeLeft -lt 80)) {
        $advice = 'Your drive has used a lot of its life. Programs that write a lot wear it faster.'
    }
    return (New-PcResult -Category 'I/O writes since startup (can include non-disk activity)' -Status 'Ok' -Summary 'I/O writes since startup are listed in Details.' -Detail $details -Advice $advice -Penalty 0)
}

function Get-PcHealthLastRestart {
    $days = Get-PcLastRestartDays
    if ($null -eq $days) {
        return (New-PcResult -Category 'Last restart' -Status 'Skipped' -Summary 'Skipped - last restart time is unknown.')
    }
    $details = @(('Last restart was about {0:N0} days ago.' -f [double]$days))
    if ([double]$days -ge 14) {
        return (New-PcResult -Category 'Last restart' -Status 'Warn' -Summary 'This PC has not restarted in a while.' -Detail $details -Advice 'Restart the PC when you can. Save your work first.')
    }
    return (New-PcResult -Category 'Last restart' -Status 'Ok' -Summary 'Restarted recently.' -Detail $details)
}

function Get-PcHealthGpuTemp {
    $info = Get-PcNvidiaSmiInfo
    if ($null -eq $info) {
        return (New-PcResult -Category 'GPU temp' -Status 'Skipped' -Summary 'Skipped - nvidia-smi was not found.')
    }
    $details = @()
    if ($null -ne $info.TemperatureC) {
        $details += ('GPU temperature: {0:N0} C.' -f [double]$info.TemperatureC)
    }
    else {
        $details += 'GPU temperature is unknown.'
    }
    if (($null -ne $info.MemoryUsedMB) -and ($null -ne $info.MemoryTotalMB) -and ([double]$info.MemoryTotalMB -gt 0)) {
        $details += ('Video memory used: {0:N0} MB of {1:N0} MB.' -f [double]$info.MemoryUsedMB, [double]$info.MemoryTotalMB)
    }
    elseif ($null -ne $info.MemoryUsedMB) {
        $details += ('Video memory used: {0:N0} MB.' -f [double]$info.MemoryUsedMB)
    }
    if (($null -ne $info.TemperatureC) -and ([double]$info.TemperatureC -ge 90)) {
        return (New-PcResult -Category 'GPU temp' -Status 'Fail' -Summary 'Graphics card is very hot.' -Detail $details -Advice 'Close heavy programs and check that the vents are not blocked.')
    }
    if (($null -ne $info.TemperatureC) -and ([double]$info.TemperatureC -ge 80)) {
        return (New-PcResult -Category 'GPU temp' -Status 'Warn' -Summary 'Graphics card is hot.' -Detail $details -Advice 'Close heavy programs and check that the vents are not blocked.')
    }
    return (New-PcResult -Category 'GPU temp' -Status 'Ok' -Summary 'GPU temperature looks fine.' -Detail $details)
}

function Get-PcNvidiaSmiInfo {
    $cmd = Get-Command nvidia-smi -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $cmd) { return $null }
    $output = & $cmd.Source --query-gpu=temperature.gpu,memory.used,memory.total --format=csv,noheader,nounits 2>$null | Select-Object -First 1
    if ($null -eq $output) { return $null }
    $parts = ([string]$output) -split ','
    if ($parts.Count -lt 3) { return $null }
    $temp = $null
    $used = $null
    $total = $null
    try { $temp = [double]$parts[0].Trim() } catch { $temp = $null }
    try { $used = [double]$parts[1].Trim() } catch { $used = $null }
    try { $total = [double]$parts[2].Trim() } catch { $total = $null }
    if (($null -eq $temp) -and ($null -eq $used)) { return $null }
    return [PSCustomObject]@{ TemperatureC = $temp; MemoryUsedMB = $used; MemoryTotalMB = $total }
}

# SSD lifespan estimate. The only file this tool writes (besides an
# explicit -Fix or -Report) is its own tiny history file below.

function Get-PcLifespanHistoryPath {
    return (Join-Path $env:LOCALAPPDATA 'pc-health\history.json')
}

function Read-PcLifespanHistory {
    param([string]$Path = '')
    if ([string]::IsNullOrWhiteSpace($Path)) { $Path = Get-PcLifespanHistoryPath }
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    try {
        $parsed = (Get-Content -LiteralPath $Path -Raw) | ConvertFrom-Json
        $rows = @()
        foreach ($item in @($parsed)) {
            $date = $null
            $written = $null
            try { $date = [datetime]$item.Date } catch { $date = $null }
            try { if ($null -ne $item.TotalWrittenTB) { $written = [double]$item.TotalWrittenTB } } catch { $written = $null }
            if (($null -ne $date) -and ($null -ne $written)) {
                $rows += [PSCustomObject]@{ Date = $date; TotalWrittenTB = $written }
            }
        }
        return @($rows | Sort-Object -Property Date)
    }
    catch {
        return @()
    }
}

function Save-PcLifespanHistoryPoint {
    param(
        [Parameter(Mandatory = $true)][double]$TotalWrittenTB,
        [datetime]$When = (Get-Date),
        [string]$Path = ''
    )
    if ([string]::IsNullOrWhiteSpace($Path)) { $Path = Get-PcLifespanHistoryPath }
    $rows = @(Read-PcLifespanHistory -Path $Path)
    $rows += [PSCustomObject]@{ Date = $When; TotalWrittenTB = [double]$TotalWrittenTB }
    $rows = @($rows | Sort-Object -Property Date)
    $dir = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($dir) -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    $clean = @()
    foreach ($r in $rows) {
        $clean += [PSCustomObject]@{ Date = $r.Date.ToString('o'); TotalWrittenTB = [double]$r.TotalWrittenTB }
    }
    $json = @($clean) | ConvertTo-Json
    $encoding = New-Object System.Text.ASCIIEncoding
    [System.IO.File]::WriteAllText($Path, $json, $encoding)
    return $Path
}

function Get-PcLifespanVerdict {
    # Pure math, used by the checks and tested with fake numbers.
    # Inputs may be null. Returns a plain verdict object.
    param(
        [AllowNull()]$WearPercent,
        [AllowNull()]$TotalWrittenTB,
        [AllowNull()]$DailyWriteTB,
        [AllowNull()]$TbwTB,
        [AllowNull()]$HistoryCount = 0
    )
    $count = 0
    try { $count = [int]$HistoryCount } catch { $count = 0 }
    $wear = $null
    $total = $null
    $daily = $null
    $tbw = $null
    try { if ($null -ne $WearPercent) { $wear = [double]$WearPercent } } catch { $wear = $null }
    try { if ($null -ne $TotalWrittenTB) { $total = [double]$TotalWrittenTB } } catch { $total = $null }
    try { if ($null -ne $DailyWriteTB) { $daily = [double]$DailyWriteTB } } catch { $daily = $null }
    try { if ($null -ne $TbwTB -and [double]$TbwTB -gt 0) { $tbw = [double]$TbwTB } } catch { $tbw = $null }

    $yearsLeft = $null
    if (($null -ne $tbw) -and ($null -ne $total) -and ($null -ne $daily) -and ($daily -gt 0)) {
        $remaining = $tbw - $total
        if ($remaining -lt 0) { $remaining = 0 }
        $yearsLeft = [math]::Round($remaining / $daily / 365.25, 1)
    }

    $verdict = 'Good'
    $reason = ''
    if (($null -ne $wear) -and ($wear -ge 90)) {
        $verdict = 'Replace soon'
        $reason = ('Wear is at {0:N0}%, so the drive has used most of its rated life.' -f $wear)
    }
    elseif (($null -ne $yearsLeft) -and ($yearsLeft -lt 1)) {
        $verdict = 'Replace soon'
        $reason = ('At about {0:N2} TB written per day, the rated endurance is nearly used up.' -f $daily)
    }
    elseif (($null -ne $wear) -and ($wear -ge 70)) {
        $verdict = 'Watch it'
        $reason = ('Wear is at {0:N0}%. Keep an eye on it and back up important files.' -f $wear)
    }
    elseif (($null -ne $yearsLeft) -and ($yearsLeft -lt 3)) {
        $verdict = 'Watch it'
        $reason = ('At about {0:N2} TB written per day, roughly {1:N1} years of rated endurance are left.' -f $daily, $yearsLeft)
    }
    elseif ($null -ne $yearsLeft) {
        $reason = ('At about {0:N2} TB written per day, roughly {1:N1} years of rated endurance are left.' -f $daily, $yearsLeft)
    }
    elseif (($null -ne $total) -and ($count -lt 2)) {
        $reason = 'Run this again in a few days to get a lifespan estimate.'
    }
    elseif ($null -ne $wear) {
        $reason = ('Used life is about {0:N0}%. Endurance rating is not available, so no years estimate is shown.' -f $wear)
    }
    elseif (($null -ne $total) -and ($count -ge 2)) {
        $reason = 'Daily write rate is not available yet, so no years estimate is shown.'
    }
    else {
        $reason = 'Wear and total written are not available on this drive.'
    }

    return [PSCustomObject]@{
        Verdict        = $verdict
        Reason         = $reason
        YearsLeft      = $yearsLeft
        DailyWriteTB   = $daily
        TotalWrittenTB = $total
        WearPercent    = $wear
        TbwTB          = $tbw
    }
}

function Get-PcLifespanEstimate {
    # Reads history, appends this run, and returns the verdict plus
    # the one detail line to print. Called from the storage check.
    param(
        [AllowNull()]$WearPercent,
        [AllowNull()]$TotalWrittenTB,
        [AllowNull()]$TbwTB,
        [string]$HistoryPath = ''
    )
    $history = @(Read-PcLifespanHistory -Path $HistoryPath)
    $total = $null
    try { if ($null -ne $TotalWrittenTB) { $total = [double]$TotalWrittenTB } } catch { $total = $null }
    $daily = $null
    if (($null -ne $total) -and ($history.Count -ge 1)) {
        $first = $history[0]
        $days = ([datetime]::Now - $first.Date).TotalDays
        $written = $total - [double]$first.TotalWrittenTB
        if (($days -gt 0) -and ($written -gt 0)) {
            $daily = $written / $days
        }
    }
    $result = Get-PcLifespanVerdict -WearPercent $WearPercent -TotalWrittenTB $total -DailyWriteTB $daily -TbwTB $TbwTB -HistoryCount ($history.Count + $(if ($null -ne $total) { 1 } else { 0 }))
    $line = ''
    if ($null -eq $total -and $null -eq $WearPercent) {
        $line = 'SSD lifespan: not available on this drive.'
    }
    elseif ($result.Verdict -ne 'Good') {
        $line = ('SSD lifespan: {0}. {1}' -f $result.Verdict, $result.Reason)
    }
    elseif ($null -ne $result.YearsLeft) {
        $line = ('SSD lifespan: {0}. {1}' -f $result.Verdict, $result.Reason)
    }
    elseif ($history.Count -lt 1) {
        $line = 'SSD lifespan: Run this again in a few days to get a lifespan estimate.'
    }
    else {
        $line = ('SSD lifespan: {0}. {1}' -f $result.Verdict, $result.Reason)
    }
    return [PSCustomObject]@{ Result = $result; Line = $line; HistoryCount = $history.Count }
}

# Scoring and plain-text output. Every category line stays under 80 columns.

function Get-PcScore {
    param([Parameter(Mandatory = $true)]$Results)
    $score = 100
    foreach ($r in @($Results)) {
        $score -= [int]$r.Penalty
    }
    if ($score -lt 0) { $score = 0 }
    if ($score -gt 100) { $score = 100 }
    return [int]$score
}

function Get-PcVerdictText {
    param(
        [Parameter(Mandatory = $true)]$Results,
        [Parameter(Mandatory = $true)][int]$Score
    )
    $warn = @($Results | Where-Object { $_.Status -eq 'Warn' }).Count
    $fail = @($Results | Where-Object { $_.Status -eq 'Fail' }).Count
    $need = $warn + $fail
    if ($fail -gt 0) {
        $thingText = $(if ($need -eq 1) { '1 thing needs attention' } else { ('{0} things need attention' -f $need) })
        return ('Your PC needs attention now. {0}. {1}/100' -f $thingText, $Score)
    }
    if ($warn -gt 0) {
        $thingText = $(if ($warn -eq 1) { '1 thing needs attention' } else { ('{0} things need attention' -f $warn) })
        return ('Your PC is healthy. {0}. {1}/100' -f $thingText, $Score)
    }
    return ('Your PC is healthy. {0}/100' -f $Score)
}

function Format-PcCategoryLine {
    param([Parameter(Mandatory = $true)]$Result)
    $marker = '[?]   '
    switch ($Result.Status) {
        'Ok' { $marker = '[OK]  ' }
        'Warn' { $marker = '[!]   ' }
        'Fail' { $marker = '[X]   ' }
        'Skipped' { $marker = '[-]   ' }
    }
    $category = ([string]$Result.Category).PadRight(12)
    $prefix = $marker + $category + ' '
    $avail = 79 - $prefix.Length
    if ($avail -lt 10) { $avail = 10 }
    $summaryLines = @(Format-PcWrappedText -Text ([string]$Result.Summary) -Width $avail -Indent '')
    if ($summaryLines.Count -eq 0) { return $prefix.TrimEnd() }
    $outLines = @($prefix + $summaryLines[0])
    $pad = ' ' * $prefix.Length
    for ($i = 1; $i -lt $summaryLines.Count; $i++) {
        $outLines += $pad + $summaryLines[$i]
    }
    return ($outLines -join "`r`n")
}

function Format-PcAdviceLines {
    param([Parameter(Mandatory = $true)]$Results)
    $lines = @()
    $seen = @{}
    $n = 0
    foreach ($r in @($Results)) {
        if (($r.Status -eq 'Warn' -or $r.Status -eq 'Fail') -and -not [string]::IsNullOrWhiteSpace([string]$r.Advice)) {
            $advice = ConvertTo-PcSafeText ([string]$r.Advice)
            if ($seen.ContainsKey($advice)) { continue }
            $seen[$advice] = $true
            $n++
            $wrapped = Format-PcWrappedText -Text ($n.ToString() + '. ' + $advice) -Width 79 -Indent ''
            foreach ($line in $wrapped) { $lines += $line }
        }
    }
    return $lines
}

function ConvertTo-PcJsonText {
    param(
        [Parameter(Mandatory = $true)]$Results,
        [Parameter(Mandatory = $true)][int]$Score,
        [Parameter(Mandatory = $true)][string]$Verdict,
        [bool]$IsAdmin = $false,
        [bool]$AdminDenied = $false,
        [string]$ReportPath = ''
    )
    $warn = @($Results | Where-Object { $_.Status -eq 'Warn' }).Count
    $fail = @($Results | Where-Object { $_.Status -eq 'Fail' }).Count
    $skipped = @($Results | Where-Object { $_.Status -eq 'Skipped' }).Count
    $cleanResults = @()
    foreach ($r in @($Results)) {
        $cleanResults += [PSCustomObject]@{
            Category = [string]$r.Category
            Status   = [string]$r.Status
            Summary  = [string]$r.Summary
            Detail   = [string]$r.Detail
            Advice   = $(if ($null -eq $r.Advice) { '' } else { [string]$r.Advice })
        }
    }
    $obj = [PSCustomObject]@{
        Tool         = 'pc-health'
        Version      = $script:PcHealthVersion
        GeneratedAt  = (Get-Date).ToString('o')
        Score        = $Score
        Verdict      = $Verdict
        Counts       = [PSCustomObject]@{ Ok = @($Results | Where-Object { $_.Status -eq 'Ok' }).Count; Warn = $warn; Fail = $fail; Skipped = $skipped }
        IsAdmin      = [bool]$IsAdmin
        AdminDenied  = [bool]$AdminDenied
        ReportPath   = $ReportPath
        Results      = @($cleanResults)
    }
    return ($obj | ConvertTo-Json -Depth 5)
}

function Format-PcReportText {
    param(
        [Parameter(Mandatory = $true)]$Results,
        [Parameter(Mandatory = $true)][int]$Score,
        [Parameter(Mandatory = $true)][string]$Verdict
    )
    $lines = @()
    $lines += 'PC Health Report'
    $lines += ('Version: {0}' -f $script:PcHealthVersion)
    $lines += ('Checked: {0}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))
    $lines += ''
    $lines += $Verdict
    $lines += ''
    foreach ($r in @($Results)) {
        $lines += (Format-PcCategoryLine $r)
        if (-not [string]::IsNullOrWhiteSpace([string]$r.Detail)) {
            $detailItems = @(([string]$r.Detail) -split ' (?=[A-Z])' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if ($detailItems.Count -le 1) { $detailItems = @([string]$r.Detail) }
            foreach ($item in $detailItems) {
                $itemText = ([string]$item).Trim()
                if ($itemText -notmatch '[.!?]$') { $itemText += '.' }
                foreach ($line in (Format-PcWrappedText -Text $itemText -Width 79 -Indent '       ')) { $lines += $line }
            }
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$r.Advice)) {
            foreach ($line in (Format-PcWrappedText -Text ('To do: ' + [string]$r.Advice) -Width 79 -Indent '       ')) { $lines += $line }
        }
        $lines += ''
    }
    $advice = @(Format-PcAdviceLines $Results)
    if ($advice.Count -gt 0) {
        $lines += 'WHAT TO DO'
        foreach ($line in $advice) { $lines += $line }
        $lines += ''
    }
    $lines += 'This check only reads information. It did not change anything.'
    return ($lines -join "`r`n")
}

function Write-PcReportFile {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [string]$Path = ''
    )
    if ([string]::IsNullOrWhiteSpace($Path)) {
        $desktop = [Environment]::GetFolderPath('Desktop')
        if ([string]::IsNullOrWhiteSpace($desktop)) { $desktop = (Get-Location).Path }
        $Path = Join-Path $desktop 'pchealth-report.txt'
    }
    $dir = Split-Path -Parent $Path
    if (-not [string]::IsNullOrWhiteSpace($dir) -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    $encoding = New-Object System.Text.ASCIIEncoding
    [System.IO.File]::WriteAllText($Path, $Text + "`r`n", $encoding)
    return $Path
}

function Show-PcHelpText {
    $lines = @(
        ('pc-health - plain words PC health check (version ' + $script:PcHealthVersion + ')'),
        '',
        'Usage: pchealth [flags]',
        '',
        '  -Details     Show more detail for every check',
        '  -Deep        Do slower, deeper checks',
        '  -Json        Print the result as JSON',
        '  -Report      Save the report to your Desktop',
        '  -NoAdmin     Do not ask for administrator rights',
        '  -NoNetwork   Skip the internet check',
        '  -Help        Show this help',
        '',
        'Examples:',
        '  pchealth',
        '  pchealth -Details',
        '  pchealth -Json -NoNetwork',
        '',
        'pchealth -Fix  Show a cleanup plan. Asks before every change.',
        'pchealth -Undo Restore what the last -Fix saved.',
        '',
        'pchealth only reads information. It never changes your PC.',
        'Exit codes: 0 = healthy, 1 = something needs attention, 2 = serious problem.'
    )
    foreach ($line in $lines) { Write-Output $line }
}

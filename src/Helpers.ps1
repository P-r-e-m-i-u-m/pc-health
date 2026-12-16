# Shared helpers for pc-health. Pure ASCII, PowerShell 5.1 and 7 compatible.

function New-PcResult {
    param(
        [Parameter(Mandatory = $true)][string]$Category,
        [Parameter(Mandatory = $true)][ValidateSet('Ok', 'Warn', 'Fail', 'Skipped')][string]$Status,
        [Parameter(Mandatory = $true)][string]$Summary,
        [string[]]$Detail = @(),
        [string]$Advice,
        [int]$Penalty = -1
    )
    if ($Penalty -lt 0) {
        switch ($Status) {
            'Fail' { $Penalty = 12 }
            'Warn' { $Penalty = 4 }
            default { $Penalty = 0 }
        }
    }
    $detailText = ''
    if ($Detail -and $Detail.Count -gt 0) {
        $parts = @()
        foreach ($d in $Detail) {
            if (-not [string]::IsNullOrWhiteSpace([string]$d)) { $parts += ConvertTo-PcSafeText ([string]$d) }
        }
        $detailText = ($parts -join ' ')
    }
    return [PSCustomObject]@{
        Category = $Category
        Status   = $Status
        Summary  = ConvertTo-PcSafeText $Summary
        Detail   = $detailText
        Advice   = $(if ([string]::IsNullOrWhiteSpace($Advice)) { $null } else { ConvertTo-PcSafeText $Advice })
        Penalty  = $Penalty
    }
}

function ConvertTo-PcSafeText {
    param([AllowNull()][AllowEmptyString()][string]$Text)
    if ($null -eq $Text) { return '' }
    $t = [string]$Text
    $t = $t -replace '[^\x20-\x7E]', ''
    $t = $t -replace '\s+', ' '
    return $t.Trim()
}

function Limit-PcLineText {
    param(
        [AllowNull()][AllowEmptyString()][string]$Text,
        [int]$Length = 79
    )
    $t = ConvertTo-PcSafeText $Text
    if ($t.Length -le $Length) { return $t }
    if ($Length -le 3) { return $t.Substring(0, $Length) }
    return $t.Substring(0, $Length - 3) + '...'
}

function Format-PcBytes {
    param([AllowNull()][double]$Bytes)
    if ($null -eq $Bytes) { return 'unknown' }
    if ($Bytes -lt 0) { return 'unknown' }
    $units = @('bytes', 'KB', 'MB', 'GB', 'TB')
    $value = [double]$Bytes
    $i = 0
    while (($value -ge 1024) -and ($i -lt ($units.Count - 1))) {
        $value = $value / 1024
        $i++
    }
    if ($i -eq 0) { return ('{0} bytes' -f [int]$value) }
    return ('{0:N1} {1}' -f $value, $units[$i])
}

function Format-PcCount {
    param(
        [int]$Count,
        [Parameter(Mandatory = $true)][string]$Singular,
        [Parameter(Mandatory = $true)][string]$Plural
    )
    if ($Count -eq 1) { return ('1 {0}' -f $Singular) }
    return ('{0} {1}' -f $Count, $Plural)
}

function Get-PcCim {
    param(
        [Parameter(Mandatory = $true)][string]$ClassName,
        [string]$Filter = '',
        [string]$Namespace = 'root\cimv2',
        [string[]]$Property = @()
    )
    if (-not [string]::IsNullOrWhiteSpace($Filter)) {
        $query = 'SELECT * FROM ' + $ClassName + ' WHERE ' + $Filter
        return @(Get-CimInstance -Query $query -Namespace $Namespace -ErrorAction Stop)
    }
    $params = @{
        ClassName   = $ClassName
        Namespace   = $Namespace
        ErrorAction = 'Stop'
    }
    if ($Property -and $Property.Count -gt 0) { $params['Property'] = $Property }
    return @(Get-CimInstance @params)
}

function Get-PcWinEventSafe {
    param(
        [Parameter(Mandatory = $true)][string]$LogName,
        [int[]]$Id = @(),
        [Parameter(Mandatory = $true)][datetime]$StartTime,
        [int]$MaxEvents = 50
    )
    $filter = @{ LogName = $LogName; StartTime = $StartTime }
    if ($Id -and $Id.Count -gt 0) { $filter['Id'] = $Id }
    try {
        return @(Get-WinEvent -FilterHashtable $filter -MaxEvents $MaxEvents -ErrorAction Stop)
    }
    catch {
        $msg = ''
        try { $msg = $_.Exception.Message } catch { $msg = '' }
        if ($msg -match 'No events|no matching events|No entries') { return @() }
        throw
    }
}

function Invoke-PcSafeCheck {
    param(
        [Parameter(Mandatory = $true)][string]$Category,
        [Parameter(Mandatory = $true)][scriptblock]$Check
    )
    try {
        $result = & $Check
        if ($null -eq $result) {
            return (New-PcResult -Category $Category -Status 'Skipped' -Summary 'Skipped - no result was returned.')
        }
        return $result
    }
    catch {
        $msg = ''
        try { $msg = ConvertTo-PcSafeText $_.Exception.Message } catch { $msg = '' }
        if ($msg.Length -gt 120) { $msg = $msg.Substring(0, 120) }
        return (New-PcResult -Category $Category -Status 'Skipped' -Summary 'Skipped - could not be checked.' -Detail @('Reason: ' + $msg))
    }
}

function Test-PcIsAdmin {
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    catch {
        return $false
    }
}

function Get-PcConnectionLatency {
    param([string]$ComputerName = '1.1.1.1')
    $reply = Test-Connection -ComputerName $ComputerName -Count 1 -ErrorAction Stop
    if ($null -eq $reply) { return $null }
    $reply = @($reply)[0]
    if ($null -eq $reply) { return $null }
    $props = $reply.PSObject.Properties.Name
    if ($props -contains 'Status') {
        if ([string]$reply.Status -ne 'Success') { return $null }
    }
    if ($props -contains 'ResponseTime') {
        if ($null -eq $reply.ResponseTime) { return $null }
        return [int]$reply.ResponseTime
    }
    if ($props -contains 'Latency') {
        if ($null -eq $reply.Latency) { return $null }
        return [int]$reply.Latency
    }
    return $null
}

function Test-PcDnsResolve {
    param([string]$Name = 'www.microsoft.com')
    try {
        $null = [System.Net.Dns]::GetHostByName($Name)
        return $true
    }
    catch {
        return $false
    }
}

function Get-PcFolderSizeBytes {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $null }
    $sum = (Get-ChildItem -LiteralPath $Path -File -Recurse -Force -ErrorAction SilentlyContinue |
        Measure-Object -Property Length -Sum).Sum
    if ($null -eq $sum) { return [double]0 }
    return [double]$sum
}

function Get-PcKnownSpaceUsers {
    param([switch]$Deep)
    $items = @(
        @{ Label = 'Ollama models'; Path = (Join-Path $env:USERPROFILE '.ollama\models') }
        @{ Label = 'Docker data'; Path = (Join-Path $env:LOCALAPPDATA 'Docker\wsl') }
        @{ Label = 'pip cache'; Path = (Join-Path $env:LOCALAPPDATA 'pip\Cache') }
        @{ Label = 'npm cache'; Path = (Join-Path $env:LOCALAPPDATA 'npm-cache') }
        @{ Label = 'cache folder'; Path = (Join-Path $env:USERPROFILE '.cache') }
        @{ Label = 'Ollama app'; Path = (Join-Path $env:LOCALAPPDATA 'Programs\Ollama') }
    )
    if ($Deep) {
        $items += @{ Label = 'Downloads folder'; Path = (Join-Path $env:USERPROFILE 'Downloads') }
        $items += @{ Label = 'Temp folder'; Path = $env:TEMP }
    }
    $results = @()
    foreach ($item in $items) {
        try {
            $bytes = Get-PcFolderSizeBytes -Path $item.Path
            if (($null -ne $bytes) -and ($bytes -gt 107374182)) {
                $results += [PSCustomObject]@{ Name = $item.Label; Bytes = [double]$bytes }
            }
        }
        catch {
            # One folder failing must not stop the rest.
        }
    }
    return @($results | Sort-Object -Property Bytes -Descending)
}

function Split-PcDetailSentences {
    # Split detail text into sentences on ". " + capital only, so
    # decimals like 82.1 stay inside one sentence. Each result ends
    # with a single period.
    param([AllowNull()][AllowEmptyString()][string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return @() }
    $clean = ConvertTo-PcSafeText $Text
    $parts = @()
    $current = ''
    $i = 0
    while ($i -lt $clean.Length) {
        $ch = $clean[$i]
        $current += $ch
        if ($ch -eq '.' -and $i + 2 -lt $clean.Length -and $clean[$i + 1] -eq ' ' -and ([char]::IsUpper($clean[$i + 2]))) {
            $parts += $current.Trim()
            $current = ''
            $i += 2
            continue
        }
        $i++
    }
    if (-not [string]::IsNullOrWhiteSpace($current)) { $parts += $current.Trim() }
    $out = @()
    foreach ($p in $parts) {
        $t = ([string]$p).Trim()
        if ($t -notmatch '[.!?]$') { $t += '.' }
        if (-not [string]::IsNullOrWhiteSpace($t)) { $out += $t }
    }
    if ($out.Count -eq 0) { $out += '.' }
    return $out
}

function Format-PcWrappedText {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [int]$Width = 76,
        [string]$Indent = ''
    )
    $clean = ConvertTo-PcSafeText $Text
    if ([string]::IsNullOrWhiteSpace($clean)) { return @() }
    $avail = $Width - $Indent.Length
    if ($avail -lt 1) { return @((Limit-PcLineText ($Indent + $clean) $Width)) }
    $words = $clean.Split(' ')
    $lines = @()
    $current = $Indent
    foreach ($wordRaw in $words) {
        if ([string]::IsNullOrWhiteSpace($wordRaw)) { continue }
        $word = [string]$wordRaw
        $candidate = $current
        if ($candidate -eq $Indent) { $candidate = $Indent + $word }
        else { $candidate = $current + ' ' + $word }
        if ($candidate.Length -le $Width) {
            $current = $candidate
            continue
        }
        if ($current -ne $Indent) {
            $lines += $current
            $current = $Indent
        }
        # Fresh line. A single word longer than the line gets chunked
        # onto the next line instead of being cut off.
        while ($word.Length -gt $avail) {
            $lines += $Indent + $word.Substring(0, $avail)
            $word = $word.Substring($avail)
        }
        $current = $Indent + $word
    }
    if ($current -ne $Indent) { $lines += $current }
    if ($lines.Count -eq 0) { $lines += Limit-PcLineText ($Indent + $clean) $Width }
    return $lines
}

function Resolve-PcGuardResult {
    # The main function returns its exit code last, after any output.
    # The entry guard captures all of it, re-emits the output part, and
    # exits with the last value. Without this, output would be lost.
    param([AllowEmptyCollection()]$Combined)
    $items = @($Combined)
    if ($items.Count -eq 0) {
        return [PSCustomObject]@{ ExitCode = 0; Lines = @() }
    }
    $exitCode = 0
    try { $exitCode = [int]$items[$items.Count - 1] } catch { $exitCode = 0 }
    $lines = @()
    if ($items.Count -gt 1) { $lines = @($items[0..($items.Count - 2)]) }
    return [PSCustomObject]@{ ExitCode = $exitCode; Lines = $lines }
}

function ConvertTo-PcQuotedArg {
    param([AllowNull()][AllowEmptyString()][string]$Value)
    if ([string]::IsNullOrEmpty($Value)) { return '""' }
    if ($Value -notmatch '[\s"]') { return $Value }
    return '"' + ($Value -replace '"', '\"') + '"'
}

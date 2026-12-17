# Share mode: print a cleaned -Details report for pasting into an
# issue. Read-only. Personal bits are replaced with X before printing.

function ConvertTo-PcShareText {
    param(
        [AllowNull()][AllowEmptyString()][string]$Text,
        [string[]]$Secrets = @()
    )
    if ($null -eq $Text) { return '' }
    $t = [string]$Text
    foreach ($secret in @($Secrets)) {
        $s = ([string]$secret).Trim()
        if ($s.Length -ge 2) {
            $t = $t.Replace($s, 'X')
            $t = $t.Replace($s.ToUpperInvariant(), 'X')
            $t = $t.Replace($s.ToLowerInvariant(), 'X')
        }
    }
    # Windows paths: C:\Users\Someone\... and C:\Program Files\...
    $t = $t -replace '[A-Za-z]:\\[^\s"''<>|]+', 'X'
    # UNC paths
    $t = $t -replace '\\\\[^\s"''<>|]+', 'X'
    # SIDs like S-1-5-21-...
    $t = $t -replace 'S-\d-\d+(-\d+)+', 'X'
    # Hex serial-like blobs (long runs of hex digits)
    $t = $t -replace '\b[0-9A-Fa-f]{16,}\b', 'X'
    $t = $t -replace '[^\x20-\x7E\r\n\t]', ''
    return $t
}

function Get-PcShareSecrets {
    $secrets = @()
    try { $secrets += [string]$env:USERNAME } catch { }
    try { $secrets += [string]$env:COMPUTERNAME } catch { }
    try { $secrets += [System.Security.Principal.WindowsIdentity]::GetCurrent().Name } catch { }
    try { $secrets += [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value } catch { }
    try {
        $cs = @(Get-PcCim -ClassName 'Win32_ComputerSystemProduct' -Property @('IdentifyingNumber', 'UUID')) | Select-Object -First 1
        if ($null -ne $cs) {
            if (-not [string]::IsNullOrWhiteSpace([string]$cs.IdentifyingNumber)) { $secrets += [string]$cs.IdentifyingNumber }
            if (-not [string]::IsNullOrWhiteSpace([string]$cs.UUID)) { $secrets += [string]$cs.UUID }
        }
    }
    catch { }
    try {
        $bios = @(Get-PcCim -ClassName 'Win32_BIOS' -Property @('SerialNumber')) | Select-Object -First 1
        if (($null -ne $bios) -and -not [string]::IsNullOrWhiteSpace([string]$bios.SerialNumber)) { $secrets += [string]$bios.SerialNumber }
    }
    catch { }
    try {
        $base = @(Get-PcCim -ClassName 'Win32_BaseBoard' -Property @('SerialNumber')) | Select-Object -First 1
        if (($null -ne $base) -and -not [string]::IsNullOrWhiteSpace([string]$base.SerialNumber)) { $secrets += [string]$base.SerialNumber }
    }
    catch { }
    $clean = @()
    foreach ($s in $secrets) {
        $t = ([string]$s).Trim()
        if (-not [string]::IsNullOrWhiteSpace($t) -and $t -notin @('To be filled by O.E.M.', 'Default string', 'None')) { $clean += $t }
    }
    return @($clean | Sort-Object -Unique)
}

function Invoke-PcHealthShare {
    $secrets = @(Get-PcShareSecrets)
    $lines = @()
    foreach ($r in @($script:PcShareResults)) {
        $lines += (Format-PcCategoryLine $r)
        if (-not [string]::IsNullOrWhiteSpace([string]$r.Detail)) {
            foreach ($item in @(Split-PcDetailSentences -Text ([string]$r.Detail))) {
                foreach ($line in (Format-PcWrappedText -Text $item -Width 80 -Indent '       ')) { $lines += $line }
            }
        }
    }
    $text = ($lines -join "`r`n")
    $clean = ConvertTo-PcShareText -Text $text -Secrets $secrets
    Write-Output 'Cleaned report (copy everything between the lines):'
    Write-Output '---'
    Write-Output $clean
    Write-Output '---'
    Write-Output 'Check it before you paste.'
    return 0
}

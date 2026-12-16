# Battery health check. Design/full-charge capacity come from the
# powercfg battery report XML. The temp file is created by this check
# and deleted again in the finally block.

function Invoke-PcBatteryReportXml {
    param([Parameter(Mandatory = $true)][string]$OutputPath)
    $powercfg = Join-Path $env:SystemRoot 'System32\powercfg.exe'
    if (-not (Test-Path -LiteralPath $powercfg)) { $powercfg = 'powercfg.exe' }
    & $powercfg /batteryreport /xml /output $OutputPath | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'powercfg battery report failed.' }
    if (-not (Test-Path -LiteralPath $OutputPath)) { throw 'powercfg battery report file was not made.' }
    return (Get-Content -LiteralPath $OutputPath -Raw)
}

function Get-PcXmlChildText {
    param(
        [Parameter(Mandatory = $true)]$Node,
        [Parameter(Mandatory = $true)][string]$Name
    )
    foreach ($child in $Node.ChildNodes) {
        if ($child.LocalName -eq $Name) { return ([string]$child.InnerText).Trim() }
    }
    return $null
}

function Get-PcBatteryData {
    $batteries = @(Get-PcCim -ClassName 'Win32_Battery')
    if ($batteries.Count -eq 0) { return $null }
    $tempFile = Join-Path $env:TEMP ('pchealth-battery-{0}.xml' -f [guid]::NewGuid().ToString('N'))
    try {
        $xmlText = Invoke-PcBatteryReportXml -OutputPath $tempFile
        $xml = New-Object System.Xml.XmlDocument
        $xml.LoadXml([string]$xmlText)
        $report = $xml.DocumentElement
        $batteryNodes = @()
        foreach ($level1 in $report.ChildNodes) {
            if ($level1.LocalName -eq 'Batteries') {
                foreach ($level2 in $level1.ChildNodes) {
                    if ($level2.LocalName -eq 'Battery') { $batteryNodes += $level2 }
                }
            }
        }
        $results = @()
        foreach ($node in $batteryNodes) {
            $designText = Get-PcXmlChildText -Node $node -Name 'DesignCapacity'
            $fullText = Get-PcXmlChildText -Node $node -Name 'FullChargeCapacity'
            $design = $null
            $full = $null
            try { if (-not [string]::IsNullOrWhiteSpace($designText)) { $design = [double]::Parse($designText) } } catch { $design = $null }
            try { if (-not [string]::IsNullOrWhiteSpace($fullText)) { $full = [double]::Parse($fullText) } } catch { $full = $null }
            $results += [PSCustomObject]@{
                DesignCapacity     = $design
                FullChargeCapacity = $full
                Name               = (Get-PcXmlChildText -Node $node -Name 'Name')
            }
        }
        if ($results.Count -eq 0) { return $null }
        return @($results)[0]
    }
    finally {
        try {
            if (Test-Path -LiteralPath $tempFile) { Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue }
        }
        catch { }
    }
}

function Get-PcHealthBattery {
    $data = Get-PcBatteryData
    if ($null -eq $data) {
        return (New-PcResult -Category 'Battery' -Status 'Skipped' -Summary 'No battery found. This is normal for a desktop PC.' -Detail @('Battery health is unknown because no battery was found.'))
    }
    $details = @()
    $design = $data.DesignCapacity
    $full = $data.FullChargeCapacity
    if (($null -eq $design) -or ($null -eq $full) -or ([double]$design -le 0)) {
        $details += 'Battery wear is unknown. The report did not give full numbers.'
        return (New-PcResult -Category 'Battery' -Status 'Skipped' -Summary 'Battery health is unknown.' -Detail $details)
    }
    $pct = [double]$full * 100.0 / [double]$design
    $details += ('Battery holds about {0:N0}% of its new charge ({1:N0} mWh of {2:N0} mWh).' -f $pct, [double]$full, [double]$design)
    if (-not [string]::IsNullOrWhiteSpace([string]$data.Name)) {
        $details += ('Battery name: ' + (ConvertTo-PcSafeText ([string]$data.Name)))
    }
    if ($pct -lt 50) {
        return (New-PcResult -Category 'Battery' -Status 'Fail' -Summary 'Battery is worn out and holds less than half its new charge.' -Detail $details -Advice 'Plan a battery replacement. Keep the charger nearby until then.')
    }
    if ($pct -lt 80) {
        return (New-PcResult -Category 'Battery' -Status 'Warn' -Summary 'Battery holds less charge than when it was new.' -Detail $details -Advice 'Expect shorter time away from the charger. A replacement is optional for now.')
    }
    return (New-PcResult -Category 'Battery' -Status 'Ok' -Summary 'Battery health is good.' -Detail $details)
}

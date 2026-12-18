# Storage check: drive health, failure prediction, wear, temperature,
# error counts, free space, and big folders.

function ConvertTo-PcDriveHealth {
    # MSFT_PhysicalDisk HealthStatus is a UInt16: 0 Healthy, 1 Warning,
    # 2 Unhealthy, 5 Unknown. Some mocks/sources give the string form.
    param([AllowNull()]$Value)
    if ($null -eq $Value) { return 'Unknown' }
    $text = ([string]$Value).Trim()
    switch ($text) {
        '0' { return 'Healthy' }
        '1' { return 'Warning' }
        '2' { return 'Unhealthy' }
        '5' { return 'Unknown' }
    }
    switch ($text.ToLowerInvariant()) {
        'healthy' { return 'Healthy' }
        'warning' { return 'Warning' }
        'unhealthy' { return 'Unhealthy' }
        'unknown' { return 'Unknown' }
        'ok' { return 'Healthy' }
        default { return 'Unknown' }
    }
}

function Get-PcHealthStorage {
    param([switch]$Deep, [AllowNull()]$TbwTB = $null)
    $details = @()
    $status = 'Ok'
    $advice = $null
    $summary = 'Drive looks healthy and has free space.'

    $logical = @(Get-PcCim -ClassName 'Win32_LogicalDisk' -Filter 'DriveType=3')
    $systemLetter = ''
    try { $systemLetter = $env:SystemDrive } catch { $systemLetter = 'C:' }
    $sysDrive = $logical | Where-Object { $_.DeviceID -eq $systemLetter } | Select-Object -First 1
    if ($null -eq $sysDrive) { $sysDrive = $logical | Select-Object -First 1 }

    $freeLine = 'Free space is unknown.'
    $sysPct = $null
    $lowestPct = 100.0
    foreach ($d in $logical) {
        if (($null -ne $d.Size) -and ([double]$d.Size -gt 0)) {
            $pct = [double]$d.FreeSpace * 100.0 / [double]$d.Size
            if ($pct -lt $lowestPct) { $lowestPct = $pct }
            $details += ('Drive {0} {1} free of {2} ({3:N0}% free).' -f ([string]$d.DeviceID), (Format-PcBytes ([double]$d.FreeSpace)), (Format-PcBytes ([double]$d.Size)), $pct)
        }
    }
    if ($null -ne $sysDrive) {
        $freeLine = ('System drive {0} has {1} free.' -f ([string]$sysDrive.DeviceID), (Format-PcBytes ([double]$sysDrive.FreeSpace)))
        if (($null -ne $sysDrive.Size) -and ([double]$sysDrive.Size -gt 0)) {
            $sysPct = [double]$sysDrive.FreeSpace * 100.0 / [double]$sysDrive.Size
        }
    }
    # Free space thresholds: Warn below 20% free, Fail below 10% free.
    $spaceFail = (($null -ne $sysPct) -and ($sysPct -lt 10))
    $spaceWarn = (($null -ne $sysPct) -and ($sysPct -lt 20)) -or ($lowestPct -lt 20)

    $diskStatusBad = $false
    try {
        $disks = @(Get-PcCim -ClassName 'Win32_DiskDrive')
        foreach ($disk in $disks) {
            $details += ('Disk: {0} - status {1}.' -f (ConvertTo-PcSafeText ([string]$disk.Model)), (ConvertTo-PcSafeText ([string]$disk.Status)))
            if (-not [string]::IsNullOrWhiteSpace([string]$disk.Status) -and ([string]$disk.Status -ne 'OK')) { $diskStatusBad = $true }
        }
    }
    catch {
        $details += 'Disk model and status are unknown.'
    }

    $predictBad = $false
    $predictUnknown = $false
    try {
        $predict = @(Get-PcCim -Namespace 'root\wmi' -ClassName 'MSStorageDriver_FailurePredictStatus')
        foreach ($p in $predict) {
            if ($p.PredictFailure -eq $true) { $predictBad = $true }
        }
        if ($predict.Count -eq 0) { $predictUnknown = $true }
    }
    catch {
        $predictUnknown = $true
    }

    $physicalUnhealthy = $false
    $physicalWarning = $false
    $physicalSeen = $false
    try {
        $physical = @(Get-PcCim -Namespace 'root\Microsoft\Windows\Storage' -ClassName 'MSFT_PhysicalDisk')
        foreach ($pd in $physical) {
            $physicalSeen = $true
            $mapped = 'Unknown'
            try { $mapped = ConvertTo-PcDriveHealth $pd.HealthStatus } catch { $mapped = 'Unknown' }
            if ($mapped -eq 'Unhealthy') { $physicalUnhealthy = $true }
            if ($mapped -eq 'Warning') { $physicalWarning = $true }
            $details += ('Drive health: {0}.' -f $mapped)
        }
    }
    catch {
        $details += 'Detailed drive health is unknown.'
    }

    # Reliability counters: Wear is percent of life USED, Temperature
    # is degrees C, plus read/write error counts. Nulls stay unknown.
    $wearMax = $null
    $tempMax = $null
    $readUncorrected = $null
    $writeUncorrected = $null
    $readCorrected = $null
    $writeCorrected = $null
    $counterSeen = $false
    $counters = @()
    $writtenKBTotal = $null
    $powerOnHoursMax = $null
    # Main source: the Storage cmdlets reach the counter through the
    # PhysicalDisk association. A bare CIM class query often returns
    # nothing on real machines. Direct CIM stays as a fallback below.
    $hasStorageCmdlet = $null
    try { $hasStorageCmdlet = Get-Command Get-PhysicalDisk -ErrorAction Stop } catch { $hasStorageCmdlet = $null }
    if ($null -ne $hasStorageCmdlet) {
        try {
            $physicalForCounters = @(Get-PhysicalDisk -ErrorAction Stop)
            foreach ($pdisk in $physicalForCounters) {
                try {
                    $got = @($pdisk | Get-StorageReliabilityCounter -ErrorAction Stop)
                    foreach ($g in $got) { if ($null -ne $g) { $counters += $g } }
                }
                catch { }
            }
        }
        catch {
            $counters = @()
        }
    }
    if ($counters.Count -eq 0) {
        try {
            $counters = @(Get-PcCim -Namespace 'root\Microsoft\Windows\Storage' -ClassName 'MSFT_StorageReliabilityCounter')
        }
        catch {
            $counters = @()
        }
    }
    try {
        foreach ($c in $counters) {
            $counterSeen = $true
            if ($null -eq $readUncorrected -and $null -ne $c.ReadErrorsUncorrected) { $readUncorrected = 0 }
            if ($null -eq $writeUncorrected -and $null -ne $c.WriteErrorsUncorrected) { $writeUncorrected = 0 }
            if ($null -eq $readCorrected -and $null -ne $c.ReadErrorsCorrected) { $readCorrected = 0 }
            if ($null -eq $writeCorrected -and $null -ne $c.WriteErrorsCorrected) { $writeCorrected = 0 }
            try {
                if ($null -ne $c.Wear) {
                    $w = [double]$c.Wear
                    if (($null -eq $wearMax) -or ($w -gt $wearMax)) { $wearMax = $w }
                }
            }
            catch { }
            try {
                if ($null -ne $c.Temperature) {
                    $t = [double]$c.Temperature
                    if (($null -eq $tempMax) -or ($t -gt $tempMax)) { $tempMax = $t }
                }
            }
            catch { }
            try { if ($null -ne $c.ReadErrorsUncorrected) { $readUncorrected += [long]$c.ReadErrorsUncorrected } } catch { }
            try { if ($null -ne $c.WriteErrorsUncorrected) { $writeUncorrected += [long]$c.WriteErrorsUncorrected } } catch { }
            try { if ($null -ne $c.ReadErrorsCorrected) { $readCorrected += [long]$c.ReadErrorsCorrected } } catch { }
            try { if ($null -ne $c.WriteErrorsCorrected) { $writeCorrected += [long]$c.WriteErrorsCorrected } } catch { }
            foreach ($propName in @('WriteBytes', 'WrittenBytes', 'BytesWritten', 'TotalBytesWritten')) {
                try {
                    $prop = $c.PSObject.Properties[$propName]
                    if (($null -ne $prop) -and ($null -ne $prop.Value)) {
                        $kb = [double]$prop.Value / 1024.0
                        if ($null -eq $writtenKBTotal) { $writtenKBTotal = 0 }
                        $writtenKBTotal += $kb
                    }
                }
                catch { }
            }
            try {
                if ($null -ne $c.PowerOnHours) {
                    $h = [double]$c.PowerOnHours
                    if (($null -eq $powerOnHoursMax) -or ($h -gt $powerOnHoursMax)) { $powerOnHoursMax = $h }
                }
            }
            catch { }
        }
    }
    catch {
        $counterSeen = $false
    }
    # NVMe SMART log fallback (experimental). Always exactly one
    # NVMe line in -Details: the values, or the skip reason with the
    # exception type and message.
    $script:PcNvmeLastError = ''
    $nvme = $null
    try { $nvme = Get-PcNvmeHealth } catch {
        $nvme = $null
        $reason = ''
        try { $reason = ($_.Exception.GetType().Name + ': ' + (ConvertTo-PcSafeText $_.Exception.Message)) } catch { $reason = 'query failed' }
        $script:PcNvmeLastError = $reason
    }
    $nvmeWearUsed = $null
    $nvmeStatus = $null
    $nvmeAdvice = $null
    if ($null -ne $nvme) {
        $nvmeWearUsed = [double]$nvme.PercentageUsed
        if ($null -eq $wearMax) { $wearMax = $nvmeWearUsed }
        if ($null -eq $tempMax -and $null -ne $nvme.TemperatureC) { $tempMax = [double]$nvme.TemperatureC }
        $details += ('NVMe health log: critical warning {0}, available spare {1}% (threshold {2}%), percentage used {3}%, media errors {4}, unsafe shutdowns {5}, data written about {6:N1} TB.' -f $nvme.CriticalWarning, $nvme.AvailableSpare, $nvme.SpareThreshold, $nvme.PercentageUsed, $nvme.MediaErrors, $nvme.UnsafeShutdowns, [double]$nvme.TotalWrittenTB)
        if ([int]$nvme.CriticalWarning -ne 0) {
            $nvmeStatus = 'Fail'
            $nvmeAdvice = 'Back up your files today.'
        }
        elseif (([int]$nvme.AvailableSpare -le [int]$nvme.SpareThreshold) -or ([int]$nvme.AvailableSpare -lt 20)) {
            $nvmeStatus = 'Warn'
            $nvmeAdvice = 'Copy important files somewhere safe, just in case.'
        }
        elseif ([long]$nvme.MediaErrors -gt 0) {
            $nvmeStatus = 'Warn'
            $nvmeAdvice = 'Copy important files somewhere safe, just in case.'
        }
    }
    else {
        $reason = ([string]$script:PcNvmeLastError).Trim()
        if ([string]::IsNullOrWhiteSpace($reason)) { $reason = 'No NVMe drive was found.' }
        $details += ('NVMe health log: skipped ({0}).' -f $reason)
    }

    $lifeLeft = $null
    if ($null -ne $wearMax) {
        $lifeLeft = 100 - $wearMax
        if ($lifeLeft -lt 0) { $lifeLeft = 0 }
    }
    if ($null -ne $tempMax) {
        $details += ('Drive temperature: {0:N0} C.' -f [double]$tempMax)
    }
    else {
        $details += 'Drive temperature is unknown.'
    }
    $script:PcStorageLifeLeft = $lifeLeft

    # Lifespan estimate. Total written comes from the reliability
    # counter when present, otherwise from the NVMe log total.
    $totalWrittenTBValue = $null
    if ($null -ne $writtenKBTotal) {
        $totalWrittenTBValue = [double]$writtenKBTotal / 1073741824.0
    }
    elseif ($null -ne $nvme) {
        try { $totalWrittenTBValue = [double]$nvme.TotalWrittenTB } catch { $totalWrittenTBValue = $null }
    }
    $tbwValue = $null
    try { if ($null -ne $TbwTB) { $tbwValue = [double]$TbwTB } } catch { $tbwValue = $null }
    $lifespan = $null
    try {
        $lifespan = Get-PcLifespanEstimate -WearPercent $wearMax -TotalWrittenTB $totalWrittenTBValue -TbwTB $tbwValue -HistoryPath $script:PcLifespanHistoryPathOverride
    }
    catch {
        $lifespan = $null
    }
    if ($null -ne $lifespan) {
        $details += $lifespan.Line
        $script:PcStorageLifeLeft = $lifeLeft
    }
    if ($null -ne $totalWrittenTBValue) {
        try { $null = Save-PcLifespanHistoryPoint -TotalWrittenTB $totalWrittenTBValue -Path $script:PcLifespanHistoryPathOverride } catch { }
    }
    if ($null -ne $powerOnHoursMax) {
        $details += ('Power-on hours: {0:N0}.' -f [double]$powerOnHoursMax)
    }

    if (($null -ne $lifeLeft) -and ([double]$lifeLeft -lt 80)) {
        $details += 'Your drive has used a lot of its life. Programs that write a lot wear it faster.'
    }
    if ($counterSeen -and (($null -ne $readUncorrected) -or ($null -ne $writeUncorrected) -or ($null -ne $readCorrected) -or ($null -ne $writeCorrected))) {
        $details += ('Uncorrected read errors: {0}.' -f $readUncorrected)
        $details += ('Uncorrected write errors: {0}.' -f $writeUncorrected)
        $details += ('Corrected read errors: {0}.' -f $readCorrected)
        $details += ('Corrected write errors: {0}.' -f $writeCorrected)
        $details += ('Read and write errors: {0} read and {1} write could not be corrected; {2} read and {3} write were corrected.' -f $readUncorrected, $writeUncorrected, $readCorrected, $writeCorrected)
    }
    else {
        $details += 'Read and write error counts are unknown.'
    }

    # FailurePredictData is intentionally not read here: its temperature
    # and error bytes have no clear units. Temperature and errors come
    # only from MSFT_StorageReliabilityCounter (and the NVMe log above),
    # and are reported as unknown only when those values really are null.
    # The single temperature line above is the only one printed.
    if ($predictUnknown -and $script:PcAdminDenied) {
        $details += 'Failure prediction was skipped because administrator rights were not given.'
    }

    $spaceUsers = @()
    try { $spaceUsers = @(Get-PcKnownSpaceUsers -Deep:$Deep) } catch { $spaceUsers = @() }
    foreach ($u in ($spaceUsers | Select-Object -First 3)) {
        $details += ('Big space user: {0} uses about {1}.' -f $u.Name, (Format-PcBytes ([double]$u.Bytes)))
    }

    # Only confirmed failure fails the drive: PredictFailure, or a
    # physical disk reporting Unhealthy, or wear at 90%+, or very hot.
    $confirmedFail = $predictBad -or $physicalUnhealthy
    $errorsBad = $false
    if (($null -ne $readUncorrected) -and ($readUncorrected -gt 0)) { $errorsBad = $true }
    if (($null -ne $writeUncorrected) -and ($writeUncorrected -gt 0)) { $errorsBad = $true }
    $freeAdvice = 'Free up some space. Start with downloads, videos, and app caches.'
    if ($spaceUsers.Count -gt 0) {
        $freeAdvice = ('Free up some space. Biggest one I found: {0} (about {1}).' -f $spaceUsers[0].Name, (Format-PcBytes ([double]$spaceUsers[0].Bytes)))
    }

    if ($confirmedFail) {
        $status = 'Fail'
        $summary = 'Warning signs from your drive. It may be failing.'
        $advice = 'Back up your files today.'
    }
    elseif ($nvmeStatus -eq 'Fail') {
        $status = 'Fail'
        $summary = 'NVMe drive reports a critical warning.'
        $advice = $nvmeAdvice
    }
    elseif (($null -ne $wearMax) -and ($wearMax -ge 90)) {
        $status = 'Fail'
        $summary = 'Drive is almost worn out.'
        $advice = 'Back up important files and plan a replacement drive.'
    }
    elseif (($null -ne $tempMax) -and ($tempMax -ge 70)) {
        $status = 'Fail'
        $summary = 'Drive is very hot.'
        $advice = 'Back up important files, then let the drive cool down. Check that the vents are not blocked.'
    }
    elseif ($spaceFail) {
        $status = 'Fail'
        $summary = 'A drive is almost full.'
        $advice = $freeAdvice
    }
    elseif ($nvmeStatus -eq 'Warn') {
        $status = 'Warn'
        $summary = 'NVMe drive needs attention.'
        $advice = $nvmeAdvice
    }
    elseif ($physicalWarning) {
        $status = 'Warn'
        $summary = 'Your drive reports a warning.'
        $advice = 'Copy important files somewhere safe, just in case.'
    }
    elseif (($null -ne $lifespan) -and ($lifespan.Result.Verdict -eq 'Watch it')) {
        $status = 'Warn'
        $summary = 'SSD lifespan: Watch it.'
        $advice = 'Start thinking about a replacement drive. Back up important files soon.'
    }
    elseif (($null -ne $wearMax) -and ($wearMax -ge 70)) {
        $status = 'Warn'
        $summary = 'Drive has used most of its life.'
        $advice = 'Start thinking about a replacement drive. Back up important files soon.'
    }
    elseif (($null -ne $tempMax) -and ($tempMax -ge 55)) {
        $status = 'Warn'
        $summary = 'Drive is running hot.'
        $advice = 'Check that the vents are not blocked, and back up important files soon.'
    }
    elseif ($errorsBad) {
        $status = 'Warn'
        $summary = 'Drive has read or write errors it could not correct.'
        $advice = 'Copy important files somewhere safe, just in case.'
    }
    elseif ($diskStatusBad) {
        $status = 'Warn'
        $summary = 'A drive reports a problem status.'
        $advice = 'Copy important files somewhere safe, just in case.'
    }
    elseif ($spaceWarn) {
        $status = 'Warn'
        $summary = 'A drive is getting full.'
        $advice = $freeAdvice
    }
    elseif ($predictUnknown -and -not $physicalSeen) {
        $status = 'Ok'
        $summary = 'No drive warning was found. Some drive details are unknown.'
    }
    else {
        if (($null -ne $lifeLeft) -or ($null -ne $tempMax)) {
            $okParts = @('Drive is healthy.')
            if ($null -ne $lifeLeft) { $okParts += ('{0:N0}% life left.' -f [double]$lifeLeft) }
            if ($null -ne $tempMax) { $okParts += ('{0:N0} C.' -f [double]$tempMax) }
            $summary = ($okParts -join ' ')
        }
        elseif ($null -ne $wearMax) {
            $summary = 'Drive is healthy.'
        }
    }

    return (New-PcResult -Category 'Storage' -Status $status -Summary $summary -Detail $details -Advice $advice)
}

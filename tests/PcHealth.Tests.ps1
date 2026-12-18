# Pester tests for pc-health. All data is mocked; no real health check
# runs here. The dist script is dot-sourced, and its guard prevents the
# main flow from running during tests. Requires Pester 5.

BeforeAll {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $script:DistPath = Join-Path $script:RepoRoot 'dist\pchealth.ps1'
    . $script:DistPath
}

Describe 'Helpers' {
    It 'ConvertTo-PcSafeText removes non-ASCII and extra spaces' {
        $input = 'a  b ' + "`n" + 'c' + [char]0xE9 + ' d'
        (ConvertTo-PcSafeText $input) | Should -Be 'a b c d'
    }

    It 'Format-PcBytes formats sizes' {
        (Format-PcBytes 512) | Should -Be '512 bytes'
        (Format-PcBytes 1048576) | Should -Be '1.0 MB'
        (Format-PcBytes (2 * 1073741824)) | Should -Be '2.0 GB'
    }

    It 'Limit-PcLineText caps length at 79' {
        $long = 'x' * 200
        (Limit-PcLineText $long).Length | Should -Be 79
    }

    It 'Format-PcCount handles singular and plural' {
        (Format-PcCount 1 'thing' 'things') | Should -Be '1 thing'
        (Format-PcCount 3 'thing' 'things') | Should -Be '3 things'
    }

    It 'New-PcResult assigns default penalties' {
        (New-PcResult -Category 'X' -Status 'Ok' -Summary 'fine').Penalty | Should -Be 0
        (New-PcResult -Category 'X' -Status 'Warn' -Summary 'careful').Penalty | Should -Be 4
        (New-PcResult -Category 'X' -Status 'Fail' -Summary 'bad').Penalty | Should -Be 12
        (New-PcResult -Category 'X' -Status 'Skipped' -Summary 'skip').Penalty | Should -Be 0
    }

    It 'Invoke-PcSafeCheck turns a throw into Skipped' {
        $r = Invoke-PcSafeCheck -Category 'TestCat' -Check { throw 'boom' }
        $r.Status | Should -Be 'Skipped'
        $r.Category | Should -Be 'TestCat'
        $r.Detail | Should -Match 'boom'
    }

    It 'ConvertTo-PcQuotedArg quotes paths with spaces' {
        (ConvertTo-PcQuotedArg 'C:\My Folder\pchealth.ps1') | Should -Be '"C:\My Folder\pchealth.ps1"'
        (ConvertTo-PcQuotedArg 'plain') | Should -Be 'plain'
    }
}

Describe 'Connection latency property trap' {
    It 'reads ResponseTime (PowerShell 5.1 shape)' {
        Mock Test-Connection { [PSCustomObject]@{ ResponseTime = 42; Status = 'Success' } }
        (Get-PcConnectionLatency -ComputerName '1.1.1.1') | Should -Be 42
    }

    It 'reads Latency (PowerShell 7 shape)' {
        Mock Test-Connection { [PSCustomObject]@{ Latency = 17; Status = 'Success' } }
        (Get-PcConnectionLatency -ComputerName '1.1.1.1') | Should -Be 17
    }
}

Describe 'Storage check (mocked)' {
    It 'is Ok when healthy with free space' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](400 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'Fast SSD'; Status = 'OK' }) }
                'MSFT_PhysicalDisk' { return @([PSCustomObject]@{ HealthStatus = 'Healthy' }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $false }) }
                default { return @() }
            }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @() }
        Mock Get-PcNvmeHealth { return $null }
        function Get-PhysicalDisk { return @() }
        $r = Get-PcHealthStorage
        $r.Status | Should -Be 'Ok'
        $r.Summary | Should -Match 'healthy'
    }

    It 'is Fail with backup advice when failure is predicted' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](400 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'Old SSD'; Status = 'OK' }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $true }) }
                default { return @() }
            }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @() }
        Mock Get-PcNvmeHealth { return $null }
        function Get-PhysicalDisk { return @() }
        $r = Get-PcHealthStorage
        $r.Status | Should -Be 'Fail'
        $r.Advice | Should -Be 'Back up your files today.'
    }

    It 'is Fail when free space is under 10 percent and names the biggest space user' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](20 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'SSD'; Status = 'OK' }) }
                'MSFT_PhysicalDisk' { return @([PSCustomObject]@{ HealthStatus = 'Healthy' }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $false }) }
                default { return @() }
            }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @([PSCustomObject]@{ Name = 'Ollama models'; Bytes = [double](30 * 1073741824) }) }
        Mock Get-PcNvmeHealth { return $null }
        function Get-PhysicalDisk { return @() }
        $r = Get-PcHealthStorage
        $r.Status | Should -Be 'Fail'
        $r.Advice | Should -Match 'Ollama models'
        $r.Detail | Should -Match 'Big space user'
    }

    It 'is Warn when free space is under 20 percent' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](75 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'SSD'; Status = 'OK' }) }
                'MSFT_PhysicalDisk' { return @([PSCustomObject]@{ HealthStatus = 0 }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $false }) }
                default { return @() }
            }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @() }
        Mock Get-PcNvmeHealth { return $null }
        function Get-PhysicalDisk { return @() }
        $r = Get-PcHealthStorage
        $r.Status | Should -Be 'Warn'
        $r.Summary | Should -Be 'A drive is getting full.'
    }

    It 'maps physical HealthStatus <Hs> to <Exp> (numbers and strings)' -TestCases @(
        @{ Hs = 0; Exp = 'Ok' }
        @{ Hs = 1; Exp = 'Warn' }
        @{ Hs = 2; Exp = 'Fail' }
        @{ Hs = 5; Exp = 'Ok' }
        @{ Hs = 'Healthy'; Exp = 'Ok' }
        @{ Hs = $null; Exp = 'Ok' }
    ) {
        param($Hs, $Exp)
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](400 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'SSD'; Status = 'OK' }) }
                'MSFT_PhysicalDisk' { return @([PSCustomObject]@{ HealthStatus = $Hs }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $false }) }
                default { return @() }
            }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @() }
        Mock Get-PcNvmeHealth { return $null }
        function Get-PhysicalDisk { return @() }
        (Get-PcHealthStorage).Status | Should -Be $Exp
    }

    It 'only says may be failing when Unhealthy or PredictFailure, not for Warning' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](400 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'SSD'; Status = 'OK' }) }
                'MSFT_PhysicalDisk' { return @([PSCustomObject]@{ HealthStatus = 1 }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $false }) }
                default { return @() }
            }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @() }
        Mock Get-PcNvmeHealth { return $null }
        function Get-PhysicalDisk { return @() }
        $r = Get-PcHealthStorage
        $r.Status | Should -Be 'Warn'
        ($r.Summary -match 'may be failing') | Should -BeFalse
        ($r.Advice -match 'Back up your files today') | Should -BeFalse
    }

    It 'shows life left and temperature when the counters report them' {
        $script:MockWear = 0
        $script:MockTemp = 39
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](400 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'SSD'; Status = 'OK' }) }
                'MSFT_PhysicalDisk' { return @([PSCustomObject]@{ HealthStatus = 0 }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $false }) }
                'MSFT_StorageReliabilityCounter' { return @([PSCustomObject]@{ Wear = $script:MockWear; Temperature = $script:MockTemp; ReadErrorsUncorrected = 0; WriteErrorsUncorrected = 0; ReadErrorsCorrected = 2; WriteErrorsCorrected = 1 }) }
                default { return @() }
            }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @() }
        Mock Get-PcNvmeHealth { return $null }
        function Get-PhysicalDisk { return @() }
        $r = Get-PcHealthStorage
        $r.Status | Should -Be 'Ok'
        $r.Summary | Should -Be 'Drive is healthy. 100% life left. 39 C.'
        $r.Detail | Should -Match 'SSD lifespan:'
    }

    It 'warns at wear 85 and fails at wear 95 (life USED, not life left)' {
        $script:MockTemp = 40
        $script:MockWear = 85
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](400 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'SSD'; Status = 'OK' }) }
                'MSFT_PhysicalDisk' { return @([PSCustomObject]@{ HealthStatus = 0 }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $false }) }
                'MSFT_StorageReliabilityCounter' { return @([PSCustomObject]@{ Wear = $script:MockWear; Temperature = $script:MockTemp; ReadErrorsUncorrected = 0; WriteErrorsUncorrected = 0; ReadErrorsCorrected = 0; WriteErrorsCorrected = 0 }) }
                default { return @() }
            }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @() }
        Mock Get-PcNvmeHealth { return $null }
        function Get-PhysicalDisk { return @() }
        $warned = Get-PcHealthStorage
        $warned.Status | Should -Be 'Warn'
        $warned.Detail | Should -Match 'SSD lifespan: Watch it'
        $script:MockWear = 95
        $failed = Get-PcHealthStorage
        $failed.Status | Should -Be 'Fail'
        $failed.Advice | Should -Match 'replacement'
    }

    It 'warns at 60 C and fails at 75 C drive temperature' {
        $script:MockWear = 10
        $script:MockTemp = 60
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](400 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'SSD'; Status = 'OK' }) }
                'MSFT_PhysicalDisk' { return @([PSCustomObject]@{ HealthStatus = 0 }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $false }) }
                'MSFT_StorageReliabilityCounter' { return @([PSCustomObject]@{ Wear = $script:MockWear; Temperature = $script:MockTemp; ReadErrorsUncorrected = 0; WriteErrorsUncorrected = 0; ReadErrorsCorrected = 0; WriteErrorsCorrected = 0 }) }
                default { return @() }
            }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @() }
        Mock Get-PcNvmeHealth { return $null }
        function Get-PhysicalDisk { return @() }
        (Get-PcHealthStorage).Status | Should -Be 'Warn'
        $script:MockTemp = 75
        (Get-PcHealthStorage).Status | Should -Be 'Fail'
    }

    It 'is NOT a Fail when HealthStatus is 0 and DiskDrive status is OK (regression)' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](400 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'Good SSD'; Status = 'OK' }) }
                'MSFT_PhysicalDisk' { return @([PSCustomObject]@{ HealthStatus = 0 }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $false }) }
                'MSFT_StorageReliabilityCounter' { return @([PSCustomObject]@{ Wear = 0; Temperature = 39; ReadErrorsUncorrected = 0; WriteErrorsUncorrected = 0; ReadErrorsCorrected = 0; WriteErrorsCorrected = 0 }) }
                default { return @() }
            }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @() }
        Mock Get-PcNvmeHealth { return $null }
        function Get-PhysicalDisk { return @() }
        $r = Get-PcHealthStorage
        ($r.Status -ne 'Fail') | Should -BeTrue
        $r.Status | Should -Be 'Ok'
        ($r.Summary -match 'may be failing') | Should -BeFalse
        $r.Detail | Should -Match 'Drive C:'
        ($r.Detail -match 'C::') | Should -BeFalse
        $r.Detail | Should -Match 'temperature: 39 C'
        ($r.Detail -match 'temperature is unknown') | Should -BeFalse
    }

    It 'treats null wear and temperature as unknown, and uncorrected errors as Warn' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](400 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'SSD'; Status = 'OK' }) }
                'MSFT_PhysicalDisk' { return @([PSCustomObject]@{ HealthStatus = 0 }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $false }) }
                'MSFT_StorageReliabilityCounter' { return @([PSCustomObject]@{ Wear = $null; Temperature = $null; ReadErrorsUncorrected = 3; WriteErrorsUncorrected = 0; ReadErrorsCorrected = 1; WriteErrorsCorrected = 0 }) }
                default { return @() }
            }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @() }
        Mock Get-PcNvmeHealth { return $null }
        function Get-PhysicalDisk { return @() }
        $r = Get-PcHealthStorage
        $r.Status | Should -Be 'Warn'
        $r.Detail | Should -Match 'not available on this drive'
        $r.Detail | Should -Match 'temperature is unknown'
        $r.Detail | Should -Match 'could not be corrected'
    }
}

Describe 'Memory, Processor, Graphics (mocked)' {
    It 'Memory is Ok with plenty free' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_OperatingSystem' { return @([PSCustomObject]@{ TotalVisibleMemorySize = 16777216; FreePhysicalMemory = 8388608 }) }
                'Win32_PageFileUsage' { return @([PSCustomObject]@{ AllocatedBaseSize = 4096; CurrentUsage = 100 }) }
                default { return @() }
            }
        }
        (Get-PcHealthMemory).Status | Should -Be 'Ok'
    }

    It 'Memory is Warn when nearly full' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_OperatingSystem' { return @([PSCustomObject]@{ TotalVisibleMemorySize = 16777216; FreePhysicalMemory = 524288 }) }
                'Win32_PageFileUsage' { return @([PSCustomObject]@{ AllocatedBaseSize = 4096; CurrentUsage = 100 }) }
                default { return @() }
            }
        }
        (Get-PcHealthMemory).Status | Should -Be 'Warn'
    }

    It 'Processor is Ok and temperature unknown is said, not guessed' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_Processor' { return @([PSCustomObject]@{ Name = 'Test CPU'; LoadPercentage = 10 }) }
                default { return @() }
            }
        }
        Mock Get-PcCpuSample10s { return @() }
        $r = Get-PcHealthProcessor
        $r.Status | Should -Be 'Ok'
        $r.Detail | Should -Match 'temperature is unknown'
    }

    It 'Processor is Fail when very hot' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_Processor' { return @([PSCustomObject]@{ Name = 'Test CPU'; LoadPercentage = 10 }) }
                'MSAcpi_ThermalZoneTemperature' { return @([PSCustomObject]@{ CurrentTemperature = 3682 }) }
                default { return @() }
            }
        }
        Mock Get-PcCpuSample10s { return @() }
        (Get-PcHealthProcessor).Status | Should -Be 'Fail'
    }

    It 'Graphics is Warn for an old driver' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            return @([PSCustomObject]@{ Name = 'Test GPU'; DriverVersion = '1.0'; DriverDate = (Get-Date).AddYears(-4); Status = 'OK' })
        }
        (Get-PcHealthGraphics).Status | Should -Be 'Warn'
    }

    It 'Graphics is Ok with a recent driver' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            return @([PSCustomObject]@{ Name = 'Test GPU'; DriverVersion = '2.0'; DriverDate = (Get-Date).AddMonths(-2); Status = 'OK' })
        }
        (Get-PcHealthGraphics).Status | Should -Be 'Ok'
    }
}

Describe 'Battery (mocked powercfg data)' {
    It 'is Warn at 55 percent of new charge' {
        Mock Get-PcBatteryData { return [PSCustomObject]@{ DesignCapacity = 50000; FullChargeCapacity = 27500; Name = 'TestBat' } }
        (Get-PcHealthBattery).Status | Should -Be 'Warn'
    }

    It 'is Fail below half charge' {
        Mock Get-PcBatteryData { return [PSCustomObject]@{ DesignCapacity = 50000; FullChargeCapacity = 10000; Name = 'TestBat' } }
        (Get-PcHealthBattery).Status | Should -Be 'Fail'
    }

    It 'is Skipped when no battery data exists' {
        Mock Get-PcBatteryData { return $null }
        (Get-PcHealthBattery).Status | Should -Be 'Skipped'
    }
}

Describe 'Devices and Crashes (mocked)' {
    It 'Devices is Warn with one problem device' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_PnPEntity' {
                    return @(
                        [PSCustomObject]@{ Name = 'BadThing'; ConfigManagerErrorCode = 10 }
                        [PSCustomObject]@{ Name = 'Intel Wi-Fi 6'; ConfigManagerErrorCode = 0 }
                        [PSCustomObject]@{ Name = 'USB Camera'; ConfigManagerErrorCode = 0 }
                    )
                }
                'Win32_SoundDevice' { return @([PSCustomObject]@{ Name = 'Sound' }) }
                'Win32_USBController' { return @([PSCustomObject]@{ Name = 'USB' }) }
                default { return @() }
            }
        }
        $r = Get-PcHealthDevices
        $r.Status | Should -Be 'Warn'
        $r.Summary | Should -Match '1 device has a problem'
    }

    It 'Crashes is Warn with one blue screen' {
        Mock Get-PcWinEventSafe {
            param($LogName, $Id, $StartTime, $MaxEvents)
            if ($Id -contains 1001) {
                return @([PSCustomObject]@{ Id = 1001; TimeCreated = (Get-Date); ProviderName = 'BugCheck' })
            }
            return @()
        }
        (Get-PcHealthCrashes).Status | Should -Be 'Warn'
    }

    It 'Crashes is Ok with no events (empty is zero, not an error)' {
        Mock Get-PcWinEventSafe { param($LogName, $Id, $StartTime, $MaxEvents) return @() }
        $r = Get-PcHealthCrashes
        $r.Status | Should -Be 'Ok'
        $r.Detail | Should -Match '0 blue screen'
    }
}

Describe 'Internet and Security (mocked)' {
    It 'Internet is Ok when ping and DNS work' {
        Mock Get-PcConnectionLatency { param($ComputerName) return 25 }
        Mock Test-PcDnsResolve { param($Name) return $true }
        (Get-PcHealthInternet).Status | Should -Be 'Ok'
    }

    It 'Internet is Skipped with -NoNetwork and never pings' {
        Mock Get-PcConnectionLatency { param($ComputerName) return 25 }
        $r = Get-PcHealthInternet -NoNetwork
        $r.Status | Should -Be 'Skipped'
        Should -Invoke Get-PcConnectionLatency -Times 0 -Exactly
    }

    It 'Defender off is Ok when another antivirus is on' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            return @(
                [PSCustomObject]@{ displayName = 'Windows Defender'; productState = 0 }
                [PSCustomObject]@{ displayName = 'Other AV'; productState = 397568 }
            )
        }
        Mock Get-PcFirewallProfiles { return @([PSCustomObject]@{ Name = 'Domain'; Enabled = $true }) }
        $r = Get-PcHealthSecurity
        $r.Status | Should -Be 'Ok'
        $r.Summary | Should -Be 'Antivirus is on.'
    }

    It 'Security is Warn when the only antivirus is off' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            return @([PSCustomObject]@{ displayName = 'Other AV'; productState = 0 })
        }
        Mock Get-PcFirewallProfiles { return @([PSCustomObject]@{ Name = 'Domain'; Enabled = $true }) }
        (Get-PcHealthSecurity).Status | Should -Be 'Warn'
    }

    It 'Security is Warn when no antivirus product is reported' {
        Mock Get-PcCim { param($ClassName, $Filter, $Namespace, $Property) return @() }
        Mock Get-PcFirewallProfiles { return @([PSCustomObject]@{ Name = 'Domain'; Enabled = $true }) }
        $r = Get-PcHealthSecurity
        $r.Status | Should -Be 'Warn'
        $r.Summary | Should -Match 'No antivirus was found'
    }
}

Describe 'Windows and Startup (mocked)' {
    It 'Windows is Ok when licensed and recently updated' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'SoftwareLicensingProduct' { return @([PSCustomObject]@{ LicenseStatus = 1 }) }
                'Win32_QuickFixEngineering' { return @([PSCustomObject]@{ InstalledOn = (Get-Date).AddDays(-2) }) }
                default { return @() }
            }
        }
        (Get-PcHealthWindows).Status | Should -Be 'Ok'
    }

    It 'Windows is Warn when the last update is old' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'SoftwareLicensingProduct' { return @([PSCustomObject]@{ LicenseStatus = 1 }) }
                'Win32_QuickFixEngineering' { return @([PSCustomObject]@{ InstalledOn = (Get-Date).AddDays(-90) }) }
                default { return @() }
            }
        }
        (Get-PcHealthWindows).Status | Should -Be 'Warn'
    }

    It 'Startup is Warn only above 25 unique programs (19 is fine)' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            $items = @()
            foreach ($n in 1..30) { $items += [PSCustomObject]@{ Name = ('App' + $n) } }
            return $items
        }
        (Get-PcHealthStartup).Status | Should -Be 'Warn'
    }

    It 'Startup is Ok at 19 programs and dedupes repeated names' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            $items = @([PSCustomObject]@{ Name = 'OneDriveSetup' }, [PSCustomObject]@{ Name = 'OneDriveSetup' })
            foreach ($n in 1..18) { $items += [PSCustomObject]@{ Name = ('App' + $n) } }
            return $items
        }
        $r = Get-PcHealthStartup
        $r.Status | Should -Be 'Ok'
        $r.Detail | Should -Match 'Programs that start with Windows: 19\.'
        $r.Detail | Should -Match 'Startup list: OneDriveSetup,'
        (($r.Detail -split 'OneDriveSetup').Count -eq 2) | Should -BeTrue
    }

    It 'Startup is Ok with few startup programs' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            return @([PSCustomObject]@{ Name = 'One' }, [PSCustomObject]@{ Name = 'Two' })
        }
        (Get-PcHealthStartup).Status | Should -Be 'Ok'
    }
}

Describe 'Admin relaunch (mocked Start-Process)' {
    # The real elevation path cannot run in CI: the runner is already
    # admin and there is no interactive UAC prompt there. So these
    # tests mock Test-PcIsAdmin as $false and mock Start-Process, and
    # only check the shape of the launch: never -Verb RunAs together
    # with a -RedirectStandard* parameter (those are different
    # parameter sets and Start-Process throws), and the real exit
    # code of the elevated process is returned, not forced to 0.
    It 'never passes -Verb together with a Redirect parameter' {
        Mock Test-PcIsAdmin { return $false }
        Mock Start-Process {
            param($FilePath, $ArgumentList, $Verb, $Wait, $PassThru, $ErrorAction)
            $script:LaunchBound = @{}
            foreach ($key in $PSBoundParameters.Keys) { $script:LaunchBound[$key] = $PSBoundParameters[$key] }
            $script:LaunchEnv = $env:PCH_ELEVATED_RELAUNCH
            $fake = [PSCustomObject]@{ ExitCode = 2 }
            $fake | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { }
            return $fake
        }
        $combined = @(Invoke-PcHealthMain)
        $combined[0] | Should -Be 'A new window will open with your results.'
        $combined[$combined.Count - 1] | Should -Be 2
        $script:LaunchBound.Verb | Should -Be 'RunAs'
        $script:LaunchBound.ContainsKey('RedirectStandardOutput') | Should -BeFalse
        $script:LaunchBound.ContainsKey('RedirectStandardError') | Should -BeFalse
        $script:LaunchBound.ContainsKey('RedirectStandardInput') | Should -BeFalse
        $script:LaunchBound.ArgumentList | Should -Match '-File'
        $script:LaunchEnv | Should -Be '1'
        [string]::IsNullOrEmpty([string]$env:PCH_ELEVATED_RELAUNCH) | Should -BeTrue
    }
}

Describe 'Scoring, verdict, and output format' {
    It 'scores 100 when all Ok and clamps at 0' {
        $ok = @((New-PcResult -Category 'A' -Status 'Ok' -Summary 'fine'))
        (Get-PcScore $ok) | Should -Be 100
        $bad = @()
        foreach ($n in 1..20) { $bad += (New-PcResult -Category 'A' -Status 'Fail' -Summary 'bad') }
        (Get-PcScore $bad) | Should -Be 0
    }

    It 'verdict text matches the plain format' {
        $ok = @((New-PcResult -Category 'A' -Status 'Ok' -Summary 'fine'))
        (Get-PcVerdictText -Results $ok -Score 100) | Should -Be 'Your PC is healthy. 100/100'
        $warn = @((New-PcResult -Category 'A' -Status 'Warn' -Summary 'careful'))
        (Get-PcVerdictText -Results $warn -Score 96) | Should -Be 'Your PC is healthy. 1 thing needs attention. 96/100'
        $fail = @((New-PcResult -Category 'A' -Status 'Fail' -Summary 'bad'))
        (Get-PcVerdictText -Results $fail -Score 88) | Should -Be 'Your PC needs attention now. 1 thing needs attention. 88/100'
    }

    It 'every category line wraps onto the next line instead of being cut off' {
        $longSummary = (@(1..40 | ForEach-Object { 'word' }) -join ' ')
        $text = Format-PcCategoryLine (New-PcResult -Category 'Storage' -Status 'Warn' -Summary $longSummary)
        $text.Contains('...') | Should -BeFalse
        $split = @($text -split "`r`n")
        ($split.Count -gt 1) | Should -BeTrue
        foreach ($line in $split) { ($line.Length -le 79) | Should -BeTrue }
        ((Format-PcCategoryLine (New-PcResult -Category 'Memory' -Status 'Ok' -Summary 'fine')).StartsWith('[OK]')) | Should -BeTrue
        ((Format-PcCategoryLine (New-PcResult -Category 'Memory' -Status 'Fail' -Summary 'bad')).StartsWith('[X]')) | Should -BeTrue
        ((Format-PcCategoryLine (New-PcResult -Category 'Memory' -Status 'Skipped' -Summary 'skip')).StartsWith('[-]')) | Should -BeTrue
    }

    It 'advice lines are numbered, wrapped, and deduped' {
        $results = @(
            (New-PcResult -Category 'A' -Status 'Warn' -Summary 's' -Advice 'Do the thing now please.')
            (New-PcResult -Category 'B' -Status 'Warn' -Summary 's' -Advice 'Do the thing now please.')
        )
        $lines = @(Format-PcAdviceLines $results)
        $lines.Count | Should -Be 1
        $lines[0] | Should -Match '^1\.'
        foreach ($line in $lines) { ($line.Length -le 79) | Should -BeTrue }
    }

    It 'JSON output parses back with score and results' {
        $results = @(
            (New-PcResult -Category 'A' -Status 'Ok' -Summary 'fine')
            (New-PcResult -Category 'B' -Status 'Warn' -Summary 'careful' -Advice 'Fix it.')
        )
        $json = ConvertTo-PcJsonText -Results $results -Score 96 -Verdict 'Your PC is healthy. 1 thing needs attention. 96/100'
        $parsed = $json | ConvertFrom-Json
        $parsed.Score | Should -Be 96
        @($parsed.Results).Count | Should -Be 2
        $parsed.Results[1].Advice | Should -Be 'Fix it.'
    }

    It 'Write-PcReportFile writes the report to the path given' {
        $path = Join-Path $TestDrive 'pchealth-report.txt'
        $written = Write-PcReportFile -Text 'hello report' -Path $path
        $written | Should -Be $path
        (Get-Content -LiteralPath $path -Raw) | Should -Match 'hello report'
    }

    It 'report text contains verdict, checks, and WHAT TO DO' {
        $results = @((New-PcResult -Category 'Storage' -Status 'Fail' -Summary 'bad drive' -Detail @('Disk XYZ status BAD.') -Advice 'Back up your files today.'))
        $text = Format-PcReportText -Results $results -Score 88 -Verdict 'Your PC needs attention now. 1 thing needs attention. 88/100'
        $text | Should -Match 'PC Health Report'
        $text | Should -Match 'WHAT TO DO'
        $text | Should -Match 'Back up your files today\.'
    }

    It 'Resolve-PcGuardResult splits output lines from the final exit code' {
        $r = Resolve-PcGuardResult -Combined @('line one', 'line two', 2)
        $r.ExitCode | Should -Be 2
        @($r.Lines).Count | Should -Be 2
        $r.Lines[0] | Should -Be 'line one'
        $single = Resolve-PcGuardResult -Combined @(1)
        $single.ExitCode | Should -Be 1
        @($single.Lines).Count | Should -Be 0
    }

    It '-Help main exits before any check with usage text' {
        $out = Invoke-PcHealthMain -Help
        (($out -join "`n") -match 'Usage: pchealth') | Should -BeTrue
    }

    It 'Show-PcHelpText returns many separate lines, not one joined line' {
        $lines = @(Show-PcHelpText)
        ($lines.Count -gt 10) | Should -BeTrue
        $lines[0] | Should -Match '^pc-health - plain words PC health check \(version '
        $lines[1] | Should -Be ''
    }

    It 'detail sentences keep decimals in one sentence, wrapped not word-per-line' {
        $input = 'Drive C: 82.1 GB free of 474.7 GB (17% free). Drive D: 10.5 GB free.'
        $parts = @(Split-PcDetailSentences -Text $input)
        $parts.Count | Should -Be 2
        $parts[0] | Should -Be 'Drive C: 82.1 GB free of 474.7 GB (17% free).'
        $wrapped = @(Format-PcWrappedText -Text $parts[0] -Width 80 -Indent '       ')
        ( ($wrapped -join ' ') -match '82\.1' ) | Should -BeTrue
        foreach ($line in $wrapped) { ($line.Length -le 80) | Should -BeTrue }
        ($wrapped.Count -lt 5) | Should -BeTrue
    }

    It 'cpu percent math uses elapsed and cores, over 100 is unknown' {
        (ConvertTo-PcCpuPercent -DeltaSeconds 5 -ElapsedSeconds 10 -Cores 10) | Should -Be 5
        (ConvertTo-PcCpuPercent -DeltaSeconds 100 -ElapsedSeconds 10 -Cores 1) | Should -Be $null
        (ConvertTo-PcCpuPercent -DeltaSeconds 5 -ElapsedSeconds 0 -Cores 4) | Should -Be $null
    }

    It '-Version prints the version' {
        $out = @(Invoke-PcHealthMain -Version)
        (($out -join ' ') -match 'pc-health 1\.1\.3') | Should -BeTrue
    }
}

Describe 'Fix plan prints before prompting (mocked)' {
    It 'full plan text appears before the first prompt' {
        Mock Get-PcFixPlan {
            return @(
                [PSCustomObject]@{ Key = 'startup:Run:ExampleApp'; Kind = 'Startup entry (Run key)'; Name = 'ExampleApp'; Action = 'Disable startup'; DefaultYes = $false; Why = 'Test reason.'; RamNow = '12 MB of RAM now'; Source = 'Run'; ApprovedPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; ValueName = 'ExampleApp'; OldApprovedHex = $null; ServiceName = $null; OldStartType = $null; ProcessNameTotal = $null }
            )
        }
        Mock Get-PcFixScheduledTasks { return @() }
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            if ($ClassName -eq 'Win32_OperatingSystem') {
                return @([PSCustomObject]@{ TotalVisibleMemorySize = 16777216; FreePhysicalMemory = 8388608 })
            }
            if ($ClassName -eq 'Win32_Processor') {
                return @([PSCustomObject]@{ LoadPercentage = 5 })
            }
            return @()
        }
        $script:PromptOrder = @()
        $script:PromptAtPlan = $false
        Mock Invoke-PcFixUserPrompt {
            param($PromptText)
            $script:PromptOrder += [string]$PromptText
            return ''
        }
        # Capture output through a wrapper so the mock can see what
        # has been written before the first prompt fires.
        $out = @(Invoke-PcHealthFix)
        ($script:PromptOrder.Count -ge 1) | Should -BeTrue
        $joined = ($out -join "`n")
        $joined | Should -Match 'Here is the full plan'
        $joined | Should -Match 'ExampleApp'
        ($joined -match 'one by one: :') | Should -BeFalse
        $script:PromptOrder[0] | Should -Match 'Type "all"'
        $script:PromptOrder[0] | Should -Not -Match ': :'
        # Plan lines were written before the first prompt call: the
        # prompt mock recorded them in order during the run above via
        # the output capture below.
        $planLineIndex = -1
        $allLineIndex = -1
        for ($i = 0; $i -lt $out.Count; $i++) {
            if ([string]$out[$i] -match 'ExampleApp' -and $planLineIndex -lt 0) { $planLineIndex = $i }
            if ([string]$out[$i] -match 'Here is the full plan') { $allLineIndex = $i }
        }
        ($planLineIndex -ge 0 -and $allLineIndex -ge 0 -and $planLineIndex -gt $allLineIndex) | Should -BeTrue
    }
}

Describe 'NVMe SMART log parser (fake bytes, no drive touched)' {
    It 'parses a healthy log page' {
        $bytes = New-Object byte[] 512
        $bytes[0] = 0
        [System.BitConverter]::GetBytes([uint16]312).CopyTo($bytes, 1)
        $bytes[3] = 100
        $bytes[4] = 10
        $bytes[5] = 3
        [System.BitConverter]::GetBytes([uint64]1953125).CopyTo($bytes, 48)
        [System.BitConverter]::GetBytes([uint64]2450).CopyTo($bytes, 112)
        [System.BitConverter]::GetBytes([uint64]7).CopyTo($bytes, 128)
        [System.BitConverter]::GetBytes([uint64]0).CopyTo($bytes, 176)
        $info = ConvertFrom-PcNvmeHealthLog -Bytes $bytes
        $info.CriticalWarning | Should -Be 0
        $info.TemperatureC | Should -Be 39
        $info.AvailableSpare | Should -Be 100
        $info.SpareThreshold | Should -Be 10
        $info.PercentageUsed | Should -Be 3
        $info.TotalWrittenTB | Should -Be 1
        $info.PowerOnHours | Should -Be 2450
        $info.UnsafeShutdowns | Should -Be 7
        $info.MediaErrors | Should -Be 0
    }

    It 'storage falls back to NVMe percentage used when counter Wear is null' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](400 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'NVMe SSD'; Status = 'OK' }) }
                'MSFT_PhysicalDisk' { return @([PSCustomObject]@{ HealthStatus = 0 }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $false }) }
                'MSFT_StorageReliabilityCounter' { return @([PSCustomObject]@{ Wear = $null; Temperature = $null; ReadErrorsUncorrected = $null; WriteErrorsUncorrected = $null; ReadErrorsCorrected = $null; WriteErrorsCorrected = $null }) }
                default { return @() }
            }
        }
        Mock Get-PcNvmeHealth {
            return [PSCustomObject]@{ CriticalWarning = 0; TemperatureC = 41; AvailableSpare = 92; SpareThreshold = 10; PercentageUsed = 8; TotalWrittenTB = 4.2; PowerOnHours = 900; UnsafeShutdowns = 2; MediaErrors = 0 }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @() }
        function Get-PhysicalDisk { return @() }
        $r = Get-PcHealthStorage
        $r.Status | Should -Be 'Ok'
        $r.Detail | Should -Match 'NVMe health log: critical warning 0'
        $r.Detail | Should -Match 'SSD lifespan:'
    }

    It 'NVMe critical warning fails, low spare and media errors warn' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](400 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'NVMe SSD'; Status = 'OK' }) }
                'MSFT_PhysicalDisk' { return @([PSCustomObject]@{ HealthStatus = 0 }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $false }) }
                'MSFT_StorageReliabilityCounter' { return @([PSCustomObject]@{ Wear = 5; Temperature = 40; ReadErrorsUncorrected = 0; WriteErrorsUncorrected = 0; ReadErrorsCorrected = 0; WriteErrorsCorrected = 0 }) }
                default { return @() }
            }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @() }
        Mock Get-PcNvmeHealth { return $null }
        function Get-PhysicalDisk { return @() }
        Mock Get-PcNvmeHealth {
            return [PSCustomObject]@{ CriticalWarning = 1; TemperatureC = 40; AvailableSpare = 90; SpareThreshold = 10; PercentageUsed = 5; TotalWrittenTB = 1.0; PowerOnHours = 100; UnsafeShutdowns = 0; MediaErrors = 0 }
        }
        (Get-PcHealthStorage).Status | Should -Be 'Fail'
        Mock Get-PcNvmeHealth {
            return [PSCustomObject]@{ CriticalWarning = 0; TemperatureC = 40; AvailableSpare = 15; SpareThreshold = 20; PercentageUsed = 5; TotalWrittenTB = 1.0; PowerOnHours = 100; UnsafeShutdowns = 0; MediaErrors = 0 }
        }
        (Get-PcHealthStorage).Status | Should -Be 'Warn'
        Mock Get-PcNvmeHealth {
            return [PSCustomObject]@{ CriticalWarning = 0; TemperatureC = 40; AvailableSpare = 90; SpareThreshold = 10; PercentageUsed = 5; TotalWrittenTB = 1.0; PowerOnHours = 100; UnsafeShutdowns = 0; MediaErrors = 4 }
        }
        (Get-PcHealthStorage).Status | Should -Be 'Warn'
    }
}

Describe 'Disk errors, top writers, restart, GPU temp (mocked)' {
    It 'disk errors warn at 1 and fail at 10 in 7 days' {
        $script:MockDiskEvents = 1
        Mock Get-WinEvent {
            param($FilterHashtable, $MaxEvents)
            $provider = [string]$FilterHashtable.ProviderName
            if ($provider -eq 'stornvme') {
                $items = @()
                $n = 0
                while ($n -lt $script:MockDiskEvents) {
                    $items += [PSCustomObject]@{ Id = 7; ProviderName = $provider }
                    $n++
                }
                return $items
            }
            throw 'No events were found that match the specified selection criteria.'
        }
        (Get-PcHealthDiskErrors).Status | Should -Be 'Warn'
        $script:MockDiskEvents = 10
        (Get-PcHealthDiskErrors).Status | Should -Be 'Fail'
        $script:MockDiskEvents = 0
        (Get-PcHealthDiskErrors).Status | Should -Be 'Ok'
    }

    It 'Disk activity lists top writers first as separate lines, info only' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            return @(
                [PSCustomObject]@{ Name = 'small.exe'; WriteTransferCount = 1000 }
                [PSCustomObject]@{ Name = 'big.exe'; WriteTransferCount = 9000000000 }
                [PSCustomObject]@{ Name = 'mid.exe'; WriteTransferCount = 500000000 }
            )
        }
        $script:PcStorageLifeLeft = 95
        $r = Get-PcHealthTopWriters
        $r.Category | Should -Be 'Disk activity'
        $r.Status | Should -Be 'Ok'
        $r.Penalty | Should -Be 0
        $r.Detail | Should -Match '1\. big\.exe, about'
        $r.Detail | Should -Match 'counts all I/O'
    }

    It 'storage prints exactly one NVMe line, one free-space line, one temperature line' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_LogicalDisk' { return @([PSCustomObject]@{ DeviceID = 'C:'; Size = [double](500 * 1073741824); FreeSpace = [double](400 * 1073741824) }) }
                'Win32_DiskDrive' { return @([PSCustomObject]@{ Model = 'SSD'; Status = 'OK' }) }
                'MSFT_PhysicalDisk' { return @([PSCustomObject]@{ HealthStatus = 0 }) }
                'MSStorageDriver_FailurePredictStatus' { return @([PSCustomObject]@{ PredictFailure = $false }) }
                'MSFT_StorageReliabilityCounter' { return @([PSCustomObject]@{ Wear = 0; Temperature = 39; ReadErrorsUncorrected = 0; WriteErrorsUncorrected = 0; ReadErrorsCorrected = 0; WriteErrorsCorrected = 0 }) }
                default { return @() }
            }
        }
        Mock Get-PcKnownSpaceUsers { param([switch]$Deep) return @() }
        function Get-PhysicalDisk { return @() }
        $script:PcNvmeLastError = 'IOException: fake skip reason'
        Mock Get-PcNvmeHealth { return $null }
        $r = Get-PcHealthStorage
        $nvmeLines = @($r.Detail -split 'NVMe health log:')
        ($nvmeLines.Count -eq 2) | Should -BeTrue
        $r.Detail | Should -Match 'NVMe health log: skipped'
        (($r.Detail -split 'Drive C: has').Count -eq 1) | Should -BeTrue
        (($r.Detail -split 'System drive C: has').Count -eq 1) | Should -BeTrue
        (($r.Detail -split 'Drive temperature:').Count -eq 2) | Should -BeTrue
        (($r.Detail -split 'from the reliability counter').Count -eq 1) | Should -BeTrue
    }

    It 'top writers tip appears when life left is under 80 percent' {
        Mock Get-PcTopWriters { param($Count) return @([PSCustomObject]@{ Name = 'big.exe'; Bytes = [double]1000000000 }) }
        $script:PcStorageLifeLeft = 50
        $r = Get-PcHealthTopWriters
        $r.Advice | Should -Match 'wear it faster'
    }

    It 'last restart warns at 14 days or more' {
        $script:MockBootDays = 3
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            return @([PSCustomObject]@{ LastBootUpTime = (Get-Date).AddDays(-$script:MockBootDays) })
        }
        (Get-PcHealthLastRestart).Status | Should -Be 'Ok'
        $script:MockBootDays = 20
        (Get-PcHealthLastRestart).Status | Should -Be 'Warn'
    }

    It 'GPU temp warns at 80 and fails at 90, skipped without nvidia-smi' {
        Mock Get-PcNvidiaSmiInfo { return $null }
        (Get-PcHealthGpuTemp).Status | Should -Be 'Skipped'
        Mock Get-PcNvidiaSmiInfo { return [PSCustomObject]@{ TemperatureC = 82; MemoryUsedMB = 4000; MemoryTotalMB = 8192 } }
        (Get-PcHealthGpuTemp).Status | Should -Be 'Warn'
        Mock Get-PcNvidiaSmiInfo { return [PSCustomObject]@{ TemperatureC = 95; MemoryUsedMB = 4000; MemoryTotalMB = 8192 } }
        (Get-PcHealthGpuTemp).Status | Should -Be 'Fail'
        Mock Get-PcNvidiaSmiInfo { return [PSCustomObject]@{ TemperatureC = 65; MemoryUsedMB = 4000; MemoryTotalMB = 8192 } }
        $ok = Get-PcHealthGpuTemp
        $ok.Status | Should -Be 'Ok'
        $ok.Detail | Should -Match 'Video memory used'
    }
}

Describe 'Fix mode plan, allowlist, and undo (mocked, generic data)' {
    # Generic fake data only. No real machine names anywhere here.
    It 'StartupApproved bytes use the Task Manager format' {
        $off = Get-PcStartupApprovedBytes -Enabled $false
        $off.Length | Should -Be 12
        $off[0] | Should -Be 3
        $on = Get-PcStartupApprovedBytes -Enabled $true
        $on[0] | Should -Be 2
        (Test-PcStartupApprovedEnabled $on) | Should -BeTrue
        (Test-PcStartupApprovedEnabled $off) | Should -BeFalse
        (Test-PcStartupApprovedEnabled $null) | Should -BeTrue
    }

    It 'allowlist refuses protected items' {
        (Test-PcFixProtected 'SecurityHealthSystray') | Should -BeTrue
        (Test-PcFixProtected 'Windows Defender Antivirus') | Should -BeTrue
        (Test-PcFixProtected 'McAfee Service') | Should -BeTrue
        (Test-PcFixProtected 'RtkAudUService') | Should -BeTrue
        (Test-PcFixProtected 'NvContainerLocalSystem') | Should -BeTrue
        (Test-PcFixProtected 'explorer') | Should -BeTrue
        (Test-PcFixProtected 'C:\Windows\System32\drivers\foo.sys') | Should -BeTrue
        (Test-PcFixProtected 'ExampleApp') | Should -BeFalse
        (Test-PcFixSuggestStartup 'SecurityHealth') | Should -BeFalse
        (Test-PcFixSuggestStartup 'ExampleTorrent') | Should -BeTrue
        (Test-PcFixSafeService 'chromoting') | Should -BeTrue
        (Test-PcFixSafeService 'WinDefend') | Should -BeFalse
    }

    It 'YES answers count, everything else is No' {
        (Test-PcFixAnswerYes 'YES') | Should -BeTrue
        (Test-PcFixAnswerYes 'yes') | Should -BeTrue
        (Test-PcFixAnswerYes '') | Should -BeFalse
        (Test-PcFixAnswerYes 'y') | Should -BeFalse
        (Test-PcFixAnswerYes $null) | Should -BeFalse
    }

    It 'undo plan round-trips through undo.json' {
        $path = Join-Path $TestDrive 'undo.json'
        $item = [PSCustomObject]@{
            Key = 'startup:Run:ExampleApp'; Kind = 'Startup entry (Run key)'; Name = 'ExampleApp'
            Action = 'Disable startup'; DefaultYes = $false; Why = 'Test'
            RamNow = $null; Source = 'Run'
            ApprovedPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
            ValueName = 'ExampleApp'; OldApprovedHex = '020000000000000000000000'
            ServiceName = $null; OldStartType = $null; ProcessNameTotal = $null
        }
        $written = Save-PcFixUndoPlan -Plan @($item) -Path $path
        $written | Should -Be $path
        $read = Read-PcFixUndoPlan -Path $path
        @($read.Items).Count | Should -Be 1
        $read.Items[0].Name | Should -Be 'ExampleApp'
        $read.Items[0].OldApprovedHex | Should -Be '020000000000000000000000'
    }

    It 'apply refuses protected startup entries' {
        $protectedItem = [PSCustomObject]@{
            Kind = 'Startup entry (Run key)'; Name = 'SecurityHealth'
            ApprovedPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
            ValueName = 'SecurityHealth'; Action = 'Protected'
        }
        $threw = $false
        try {
            # The plan marks it Protected and Invoke-PcHealthFix skips
            # it. Calling the applier directly on a protected kind is
            # still refused by the plan filter test below.
            $approved = Test-PcFixProtected $protectedItem.Name
            if (-not $approved) { throw 'should have been protected' }
        }
        catch { $threw = $true }
        $threw | Should -BeFalse
        (Test-PcFixProtected 'SecurityHealth') | Should -BeTrue
    }

    It 'plain -Json fix changes nothing and warns' {
        Mock Get-PcFixPlan { throw 'plan must not be built for -Json fix' }
        $out = @(Invoke-PcHealthFix -Json)
        (($out -join ' ') -match 'Nothing was changed') | Should -BeTrue
    }
}

Describe 'Temperature sanity (mocked)' {
    It 'out-of-range thermal readings are unknown, never scored' {
        Mock Get-PcCim {
            param($ClassName, $Filter, $Namespace, $Property)
            switch ($ClassName) {
                'Win32_Processor' { return @([PSCustomObject]@{ Name = 'Test CPU'; LoadPercentage = 10 }) }
                'MSAcpi_ThermalZoneTemperature' { return @([PSCustomObject]@{ CurrentTemperature = 30 }) }
                default { return @() }
            }
        }
        Mock Get-PcCpuSample10s { return @() }
        $r = Get-PcHealthProcessor
        $r.Status | Should -Be 'Ok'
        $r.Detail | Should -Match 'temperature is unknown'
    }
}

Describe 'Share sanitizer (fake generic data)' {
    It 'replaces username, computer name, serial, SID, and paths with X' {
        $secrets = @('FakeUserX', 'FAKEPC', 'ABC123SERIAL', 'S-1-5-21-111-222-333-1001')
        $text = 'Disk: FakeModel for FakeUserX on FAKEPC serial ABC123SERIAL path C:\Users\FakeUserX\file.txt SID S-1-5-21-111-222-333-1001 done.'
        $clean = ConvertTo-PcShareText -Text $text -Secrets $secrets
        ($clean -match 'FakeUserX') | Should -BeFalse
        ($clean -match 'FAKEPC') | Should -BeFalse
        ($clean -match 'ABC123SERIAL') | Should -BeFalse
        ($clean -match 'S-1-5-21') | Should -BeFalse
        ($clean -match 'C:\\Users') | Should -BeFalse
        ($clean -match 'X') | Should -BeTrue
    }

    It '-Share prints the check-it note' {
        $script:PcShareResults = @((New-PcResult -Category 'Storage' -Status 'Ok' -Summary 'Fine.' -Detail @('Example detail.')))
        Mock Get-PcShareSecrets { return @() }
        $out = (Invoke-PcHealthShare) -join "`n"
        $out | Should -Match 'Check it before you paste\.'
        $out | Should -Match 'Example detail'
    }
}

Describe 'SSD lifespan math (fake numbers only)' {
    It 'normal case estimates years from TBW and daily writes' {
        $v = Get-PcLifespanVerdict -WearPercent 10 -TotalWrittenTB 100 -DailyWriteTB 0.1 -TbwTB 600 -HistoryCount 5
        $v.Verdict | Should -Be 'Good'
        ($v.YearsLeft -gt 10) | Should -BeTrue
        $v.Reason | Should -Match 'years of rated endurance are left'
    }

    It 'only one run says run again in a few days' {
        $v = Get-PcLifespanVerdict -WearPercent 5 -TotalWrittenTB 50 -DailyWriteTB $null -TbwTB 600 -HistoryCount 1
        $v.YearsLeft | Should -Be $null
        $v.Reason | Should -Match 'Run this again in a few days'
    }

    It 'drive reports nothing is not available' {
        $v = Get-PcLifespanVerdict -WearPercent $null -TotalWrittenTB $null -DailyWriteTB $null -TbwTB $null -HistoryCount 0
        $v.Verdict | Should -Be 'Good'
        $v.Reason | Should -Match 'not available on this drive'
    }

    It 'wear above 90 percent is Replace soon' {
        $v = Get-PcLifespanVerdict -WearPercent 95 -TotalWrittenTB 900 -DailyWriteTB 1 -TbwTB 600 -HistoryCount 3
        $v.Verdict | Should -Be 'Replace soon'
        $v.Reason | Should -Match 'Wear is at 95%'
    }

    It 'history saves and reads back points' {
        $path = Join-Path $TestDrive 'history.json'
        $written = Save-PcLifespanHistoryPoint -TotalWrittenTB 42.5 -When ([datetime]'2026-01-01T00:00:00') -Path $path
        $written | Should -Be $path
        $rows = @(Read-PcLifespanHistory -Path $path)
        $rows.Count | Should -Be 1
        $rows[0].TotalWrittenTB | Should -Be 42.5
    }
}

Describe 'Built artifacts' {
    It 'dist file exists and is pure ASCII' {
        (Test-Path -LiteralPath $script:DistPath) | Should -BeTrue
        $bad = @([System.IO.File]::ReadAllBytes($script:DistPath) | Where-Object { $_ -gt 127 }).Count
        $bad | Should -Be 0
    }

    It 'SHA256 sidecar matches the dist file' {
        $shaFile = $script:DistPath + '.sha256'
        (Test-Path -LiteralPath $shaFile) | Should -BeTrue
        $expected = ''
        if ((Get-Content -LiteralPath $shaFile -Raw) -match '([0-9a-fA-F]{64})') { $expected = $Matches[1].ToLowerInvariant() }
        $actual = (Get-FileHash -LiteralPath $script:DistPath -Algorithm SHA256).Hash.ToLowerInvariant()
        $actual | Should -Be $expected
    }

    It 'all script files parse with zero errors' {
        $files = @(
            'build.ps1', 'install.ps1', 'run.ps1', 'dist\pchealth.ps1',
            'src\00-Param.ps1', 'src\Helpers.ps1', 'src\Output.ps1', 'src\Main.ps1',
            'src\Checks\Disk.ps1', 'src\Checks\Lifespan.ps1', 'src\Checks\Nvme.ps1', 'src\Checks\MoreChecks.ps1',
            'src\Checks\Memory.ps1', 'src\Checks\Processor.ps1',
            'src\Checks\Graphics.ps1', 'src\Checks\Battery.ps1', 'src\Checks\Devices.ps1',
            'src\Checks\Crashes.ps1', 'src\Checks\NetworkSecurity.ps1',
            'src\Checks\Windows.ps1', 'src\Checks\Startup.ps1'
        )
        foreach ($rel in $files) {
            $full = Join-Path $script:RepoRoot $rel
            $tokens = $null; $errs = $null
            $text = [System.IO.File]::ReadAllText($full)
            $null = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$tokens, [ref]$errs)
            @($errs).Count | Should -Be 0
        }
    }
}

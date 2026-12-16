# Main flow: optional elevation, run every check safely, print plain output.

function Invoke-PcHealthMain {
    param(
        [switch]$Details,
        [switch]$Deep,
        [switch]$Json,
        [switch]$Report,
        [switch]$NoAdmin,
        [switch]$NoNetwork,
        [switch]$Help
    )
    if ($Help) {
        Show-PcHelpText
        return 0
    }

    $isAdmin = Test-PcIsAdmin
    if ((-not $NoAdmin) -and (-not $isAdmin) -and (-not $Json)) {
        $elevatedCode = $null
        $elevatedOut = Join-Path $env:TEMP ('pchealth-elevated-{0}.txt' -f [guid]::NewGuid().ToString('N'))
        $elevatedErr = Join-Path $env:TEMP ('pchealth-elevated-{0}.err.txt' -f [guid]::NewGuid().ToString('N'))
        $exePath = ''
        try { $exePath = (Get-Process -Id $PID).Path } catch { $exePath = '' }
        if ([string]::IsNullOrWhiteSpace($exePath)) { $exePath = 'powershell.exe' }
        $argParts = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (ConvertTo-PcQuotedArg ([string]$PSCommandPath)))
        if ($Details) { $argParts += '-Details' }
        if ($Deep) { $argParts += '-Deep' }
        if ($Report) { $argParts += '-Report' }
        if ($NoNetwork) { $argParts += '-NoNetwork' }
        $argString = ($argParts -join ' ')
        Write-Output 'Asking for administrator rights... a new window may open.'
        try {
            $proc = Start-Process -FilePath $exePath -ArgumentList $argString -Verb RunAs -Wait -PassThru -RedirectStandardOutput $elevatedOut -RedirectStandardError $elevatedErr -ErrorAction Stop
            try { $proc.WaitForExit() } catch { }
            $elevatedCode = $proc.ExitCode
            if (Test-Path -LiteralPath $elevatedOut) {
                $captured = Get-Content -LiteralPath $elevatedOut -Raw -ErrorAction SilentlyContinue
                if (-not [string]::IsNullOrWhiteSpace([string]$captured)) { Write-Output ([string]$captured).TrimEnd() }
            }
        }
        catch {
            # Some Windows setups reject redirected elevated processes.
            # Fall back to an elevated window that stays open to read.
            try {
                $fallbackArgs = '-NoProfile -NoExit -ExecutionPolicy Bypass -File ' + (ConvertTo-PcQuotedArg ([string]$PSCommandPath))
                if ($Details) { $fallbackArgs += ' -Details' }
                if ($Deep) { $fallbackArgs += ' -Deep' }
                if ($Report) { $fallbackArgs += ' -Report' }
                if ($NoNetwork) { $fallbackArgs += ' -NoNetwork' }
                $proc2 = Start-Process -FilePath $exePath -ArgumentList $fallbackArgs -Verb RunAs -Wait -PassThru -ErrorAction Stop
                try { $proc2.WaitForExit() } catch { }
                $elevatedCode = 0
            }
            catch {
                $elevatedCode = $null
                $script:PcAdminDenied = $true
            }
        }
        finally {
            try { if (Test-Path -LiteralPath $elevatedOut) { Remove-Item -LiteralPath $elevatedOut -Force -ErrorAction SilentlyContinue } } catch { }
            try { if (Test-Path -LiteralPath $elevatedErr) { Remove-Item -LiteralPath $elevatedErr -Force -ErrorAction SilentlyContinue } } catch { }
        }
        if ($null -ne $elevatedCode) { return [int]$elevatedCode }
        $isAdmin = Test-PcIsAdmin
    }
    elseif (-not $NoAdmin -and -not $isAdmin -and $Json) {
        # JSON callers get no pop-ups; admin-only parts are marked skipped.
        $script:PcAdminDenied = $true
    }

    $results = @()
    $results += Invoke-PcSafeCheck -Category 'Storage' -Check { Get-PcHealthStorage -Deep:$Deep }
    $results += Invoke-PcSafeCheck -Category 'Memory' -Check { Get-PcHealthMemory }
    $results += Invoke-PcSafeCheck -Category 'Processor' -Check { Get-PcHealthProcessor }

    $more = @()
    $more += Invoke-PcSafeCheck -Category 'Graphics' -Check { Get-PcHealthGraphics }
    $more += Invoke-PcSafeCheck -Category 'Battery' -Check { Get-PcHealthBattery }
    $more += Invoke-PcSafeCheck -Category 'Devices' -Check { Get-PcHealthDevices }
    $more += Invoke-PcSafeCheck -Category 'Crashes' -Check { Get-PcHealthCrashes -Deep:$Deep }
    $more += Invoke-PcSafeCheck -Category 'Internet' -Check { Get-PcHealthInternet -NoNetwork:$NoNetwork }
    $more += Invoke-PcSafeCheck -Category 'Security' -Check { Get-PcHealthSecurity }
    $more += Invoke-PcSafeCheck -Category 'Windows' -Check { Get-PcHealthWindows }
    $more += Invoke-PcSafeCheck -Category 'Startup' -Check { Get-PcHealthStartup -Deep:$Deep }
    $results = @($results + $more)

    $score = Get-PcScore $results
    $verdict = Get-PcVerdictText -Results $results -Score $score

    $reportPath = ''
    if ($Report) {
        try {
            $reportText = Format-PcReportText -Results $results -Score $score -Verdict $verdict
            $reportPath = Write-PcReportFile -Text $reportText
        }
        catch {
            $reportPath = ''
        }
    }

    if ($Json) {
        Write-Output (ConvertTo-PcJsonText -Results $results -Score $score -Verdict $verdict -IsAdmin $isAdmin -AdminDenied ([bool]$script:PcAdminDenied) -ReportPath $reportPath)
    }
    else {
        Write-Output $verdict
        Write-Output ''
        foreach ($r in $results) {
            Write-Output (Format-PcCategoryLine $r)
            if ($Details -and -not [string]::IsNullOrWhiteSpace([string]$r.Detail)) {
                foreach ($line in (Format-PcWrappedText -Text ([string]$r.Detail) -Width 79 -Indent '       ')) {
                    Write-Output $line
                }
            }
        }
        $adviceLines = @(Format-PcAdviceLines $results)
        if ($adviceLines.Count -gt 0) {
            Write-Output ''
            Write-Output 'WHAT TO DO'
            foreach ($line in $adviceLines) { Write-Output $line }
        }
        $skipped = @($results | Where-Object { $_.Status -eq 'Skipped' }).Count
        if ($skipped -gt 0) {
            Write-Output ''
            Write-Output ((Format-PcCount $skipped 'check was skipped' 'checks were skipped') + '. Use -Details to see why.')
        }
        if ($Report) {
            Write-Output ''
            if (-not [string]::IsNullOrWhiteSpace($reportPath)) {
                Write-Output ('Report saved to: ' + $reportPath)
            }
            else {
                Write-Output 'Report could not be saved in this folder.'
            }
        }
        if ($script:PcAdminDenied) {
            Write-Output ''
            Write-Output 'Administrator rights were not given. Some checks were skipped.'
        }
    }

    $failCount = @($results | Where-Object { $_.Status -eq 'Fail' }).Count
    $warnCount = @($results | Where-Object { $_.Status -eq 'Warn' }).Count
    if ($failCount -gt 0) { return 2 }
    if ($warnCount -gt 0) { return 1 }
    return 0
}

if ($MyInvocation.InvocationName -ne '.') {
    $combined = @(Invoke-PcHealthMain -Details:$Details -Deep:$Deep -Json:$Json -Report:$Report -NoAdmin:$NoAdmin -NoNetwork:$NoNetwork -Help:$Help)
    $guardResult = Resolve-PcGuardResult -Combined $combined
    foreach ($line in $guardResult.Lines) { Write-Output $line }
    exit $guardResult.ExitCode
}

# Main flow: optional elevation, run every check safely, print plain output.

function Invoke-PcHealthMain {
    param(
        [switch]$Details,
        [switch]$Deep,
        [switch]$Json,
        [switch]$Report,
        [switch]$NoAdmin,
        [switch]$NoNetwork,
        [switch]$Help,
        [switch]$Fix,
        [switch]$Undo,
        [switch]$Version,
        [switch]$Share,
        [double]$Tbw = 0
    )
    if ($Version) {
        Write-Output ('pc-health ' + $script:PcHealthVersion)
        return 0
    }
    if ($Help) {
        Show-PcHelpText
        return 0
    }
    if ($Fix) {
        return (Invoke-PcHealthFix -Json:$Json)
    }
    if ($Undo) {
        return (Invoke-PcHealthUndo)
    }

    $isAdmin = Test-PcIsAdmin
    if ((-not $NoAdmin) -and (-not $isAdmin) -and (-not $Json)) {
        $elevatedCode = $null
        $exePath = ''
        try { $exePath = (Get-Process -Id $PID).Path } catch { $exePath = '' }
        if ([string]::IsNullOrWhiteSpace($exePath)) { $exePath = 'powershell.exe' }
        $argParts = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (ConvertTo-PcQuotedArg ([string]$PSCommandPath)))
        if ($Details) { $argParts += '-Details' }
        if ($Deep) { $argParts += '-Deep' }
        if ($Report) { $argParts += '-Report' }
        if ($NoNetwork) { $argParts += '-NoNetwork' }
        $argString = ($argParts -join ' ')
        Write-Output 'A new window will open with your results.'
        try {
            # The elevated copy sees this flag and waits for Enter before
            # closing, so the results stay on screen. Its exit code is
            # still the real one. Note: Start-Process cannot combine
            # -Verb RunAs with the -RedirectStandard* parameters, so the
            # elevated window shows the output itself.
            $env:PCH_ELEVATED_RELAUNCH = '1'
            $proc = Start-Process -FilePath $exePath -ArgumentList $argString -Verb RunAs -Wait -PassThru -ErrorAction Stop
            try { $proc.WaitForExit() } catch { }
            $elevatedCode = $proc.ExitCode
        }
        catch {
            $elevatedCode = $null
            $script:PcAdminDenied = $true
        }
        finally {
            try { Remove-Item -LiteralPath 'Env:\PCH_ELEVATED_RELAUNCH' -ErrorAction SilentlyContinue } catch { }
        }
        if ($null -ne $elevatedCode) { return [int]$elevatedCode }
        $isAdmin = Test-PcIsAdmin
    }
    elseif (-not $NoAdmin -and -not $isAdmin -and $Json) {
        # JSON callers get no pop-ups; admin-only parts are marked skipped.
        $script:PcAdminDenied = $true
    }

    $results = @()
    $tbwValue = $null
    if ($Tbw -gt 0) { $tbwValue = [double]$Tbw }
    $results += Invoke-PcSafeCheck -Category 'Storage' -Check { Get-PcHealthStorage -Deep:$Deep -TbwTB $tbwValue }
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
    $more += Invoke-PcSafeCheck -Category 'Disk errors' -Check { Get-PcHealthDiskErrors }
    $more += Invoke-PcSafeCheck -Category 'Disk activity' -Check { Get-PcHealthTopWriters }
    $more += Invoke-PcSafeCheck -Category 'Last restart' -Check { Get-PcHealthLastRestart }
    $more += Invoke-PcSafeCheck -Category 'GPU temp' -Check { Get-PcHealthGpuTemp }
    $results = @($results + $more)

    $score = Get-PcScore $results
    $verdict = Get-PcVerdictText -Results $results -Score $score

    if ($Share) {
        $script:PcShareResults = $results
        return (Invoke-PcHealthShare)
    }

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
                # One detail per line. Split only on ". " followed by a
                # capital, never inside decimals like 82.1. Wrap at 80.
                $detailItems = @(Split-PcDetailSentences -Text ([string]$r.Detail))
                foreach ($item in $detailItems) {
                    foreach ($line in (Format-PcWrappedText -Text $item -Width 80 -Indent '       ')) {
                        Write-Output $line
                    }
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
                Write-Output 'Report could not be saved on your Desktop.'
            }
        }
        if ($script:PcAdminDenied) {
            Write-Output ''
            Write-Output 'You said no to admin, so some checks were skipped.'
        }
    }

    $failCount = @($results | Where-Object { $_.Status -eq 'Fail' }).Count
    $warnCount = @($results | Where-Object { $_.Status -eq 'Warn' }).Count
    if ($failCount -gt 0) { return 2 }
    if ($warnCount -gt 0) { return 1 }
    return 0
}

if ($MyInvocation.InvocationName -ne '.') {
    $combined = @(Invoke-PcHealthMain -Details:$Details -Deep:$Deep -Json:$Json -Report:$Report -NoAdmin:$NoAdmin -NoNetwork:$NoNetwork -Help:$Help -Fix:$Fix -Undo:$Undo -Version:$Version -Share:$Share -Tbw $Tbw)
    $guardResult = Resolve-PcGuardResult -Combined $combined
    foreach ($line in $guardResult.Lines) { Write-Output $line }
    if ($env:PCH_ELEVATED_RELAUNCH -eq '1') {
        try {
            Write-Output ''
            $null = Read-Host 'Press Enter to close this window'
        }
        catch { }
    }
    exit $guardResult.ExitCode
}

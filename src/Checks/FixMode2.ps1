# Fix mode, part 2: live data probes, prompts, apply, and undo.
# Split from FixMode.ps1 so each file stays easy to read.

function Get-PcFixRunningRamText {
    param([AllowNull()][AllowEmptyString()][string]$ProcessHint)
    if ([string]::IsNullOrWhiteSpace($ProcessHint)) { return $null }
    $hint = $ProcessHint.ToLowerInvariant()
    $total = 0.0
    $found = $false
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        try {
            if (([string]$p.ProcessName).ToLowerInvariant().Contains($hint) -or $hint.Contains(([string]$p.ProcessName).ToLowerInvariant())) {
                $total += [double]$p.WorkingSet64 / 1048576.0
                $found = $true
            }
        }
        catch { }
    }
    if (-not $found) { return $null }
    return ('{0:N1} MB of RAM now' -f $total)
}

function Get-PcFixAutoServices {
    $services = @(Get-PcCim -ClassName 'Win32_Service' -Filter 'StartMode="Auto"')
    $results = @()
    foreach ($s in $services) {
        $state = ''
        try { $state = [string]$s.State } catch { $state = '' }
        $results += [PSCustomObject]@{
            Name        = [string]$s.Name
            DisplayName = [string]$s.DisplayName
            State       = $state
            PathName    = [string]$s.PathName
        }
    }
    return $results
}

function Get-PcFixBackgroundProcesses {
    $names = @('msedge', 'msedgewebview2', 'chrome', 'brave', 'opera', 'docker', 'ollama', 'spotify', 'discord', 'steam', 'onedrive')
    $results = @()
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        $lower = ([string]$p.ProcessName).ToLowerInvariant()
        $hit = $false
        foreach ($n in $names) { if ($lower -eq $n) { $hit = $true } }
        if (-not $hit) { continue }
        if (Test-PcFixProtected ([string]$p.ProcessName)) { continue }
        $mb = 0.0
        try { $mb = [double]$p.WorkingSet64 / 1048576.0 } catch { $mb = 0.0 }
        $results += [PSCustomObject]@{ Name = [string]$p.ProcessName; WorkingSetMB = $mb }
    }
    return @($results | Sort-Object -Property WorkingSetMB -Descending)
}

function Get-PcFixScheduledTasks {
    $tasks = @()
    try {
        $all = @(Get-ScheduledTask -ErrorAction Stop)
        foreach ($t in $all) {
            $tasks += [PSCustomObject]@{ TaskName = [string]$t.TaskName; TaskPath = [string]$t.TaskPath }
        }
    }
    catch { }
    return $tasks
}

function Test-PcFixAnswerYes {
    param([AllowNull()][AllowEmptyString()][string]$Answer)
    if ($null -eq $Answer) { return $false }
    return ([string]$Answer).Trim().ToLowerInvariant() -eq 'yes'
}

function Invoke-PcFixUserPrompt {
    # Isolated so tests can mock it. Returns the raw answer string.
    param([Parameter(Mandatory = $true)][string]$PromptText)
    return (Read-Host $PromptText)
}

function Invoke-PcFixApplyItem {
    param([Parameter(Mandatory = $true)]$Item)
    switch ([string]$Item.Kind) {
        'Service' {
            $svc = Get-Service -Name ([string]$Item.ServiceName) -ErrorAction Stop
            Set-Service -Name ([string]$Item.ServiceName) -StartupType Manual -ErrorAction Stop
            if ($svc.Status -eq 'Running') { Stop-Service -Name ([string]$Item.ServiceName) -ErrorAction Stop }
            return $true
        }
        'Running app' {
            Stop-Process -Name ([string]$Item.ProcessNameTotal) -ErrorAction Stop
            return $true
        }
        default {
            Set-PcStartupApproved -ApprovedPath ([string]$Item.ApprovedPath) -ValueName ([string]$Item.ValueName) -Enabled $false
            return $true
        }
    }
}

function Invoke-PcFixUndoItem {
    param([Parameter(Mandatory = $true)]$Item)
    switch ([string]$Item.Kind) {
        'Service' {
            Set-Service -Name ([string]$Item.ServiceName) -StartupType Automatic -ErrorAction Stop
            return $true
        }
        'Running app' {
            return $false
        }
        default {
            $oldHex = [string]$Item.OldApprovedHex
            if ([string]::IsNullOrWhiteSpace($oldHex)) {
                # No saved value meant the entry had no StartupApproved
                # record, which Task Manager treats as enabled.
                Set-PcStartupApproved -ApprovedPath ([string]$Item.ApprovedPath) -ValueName ([string]$Item.ValueName) -Enabled $true
            }
            else {
                $bytes = New-Object byte[] ($oldHex.Length / 2)
                for ($i = 0; $i -lt $bytes.Length; $i++) {
                    $bytes[$i] = [Convert]::ToByte($oldHex.Substring($i * 2, 2), 16)
                }
                Set-PcRegistryValueSafe -Path ([string]$Item.ApprovedPath) -Name ([string]$Item.ValueName) -Value $bytes
            }
            return $true
        }
    }
}

function Show-PcFixUndoSummary {
    param([Parameter(Mandatory = $true)]$Results)
    $lines = @()
    foreach ($r in @($Results)) { $lines += [string]$r }
    return $lines
}

function Invoke-PcHealthUndo {
    $plan = Read-PcFixUndoPlan
    if ($null -eq $plan -or $null -eq $plan.Items -or @($plan.Items).Count -eq 0) {
        Write-Output 'Nothing to undo. No saved fix was found.'
        return 0
    }
    Write-Output 'Restoring what -Fix changed...'
    Write-Output ''
    $done = @()
    $skipped = @()
    foreach ($item in @($plan.Items)) {
        try {
            $ok = Invoke-PcFixUndoItem -Item $item
            if ($ok) {
                $done += ('Restored: ' + [string]$item.Name)
            }
            else {
                $skipped += ('Not restored (was closed, not changed): ' + [string]$item.Name)
            }
        }
        catch {
            $skipped += ('Could not restore: ' + [string]$item.Name)
        }
    }
    foreach ($line in $done) { Write-Output $line }
    foreach ($line in $skipped) { Write-Output $line }
    Write-Output ''
    Write-Output (('Restored {0}.' -f $done.Count))
    return 0
}

function Invoke-PcHealthFix {
    param([switch]$Json)
    if ($Json) {
        # -Json stays read-only by design. Fix needs a person at the
        # keyboard, so JSON callers get no changes and no prompts.
        Write-Output 'Fix mode needs a normal run (not -Json). Nothing was changed.'
        return 1
    }

    $plan = @(Get-PcFixPlan)
    Write-Output 'I found these things that start with Windows or run in the background.'
    Write-Output 'Nothing changes until you type YES for a single item (or "all" for the safe group).'
    Write-Output 'The default answer is No. Press Enter to skip.'
    Write-Output ''

    $cpuLow = $false
    $ramLow = $false
    try {
        $os = @(Get-PcCim -ClassName 'Win32_OperatingSystem') | Select-Object -First 1
        if ($null -ne $os) {
            $total = [double]$os.TotalVisibleMemorySize
            $free = [double]$os.FreePhysicalMemory
            if (($total -gt 0) -and ((($total - $free) * 100.0 / $total) -lt 60)) { $ramLow = $true }
        }
    }
    catch { }
    try {
        $cpu = @(Get-PcCim -ClassName 'Win32_Processor') | Select-Object -First 1
        if (($null -ne $cpu) -and ($null -ne $cpu.LoadPercentage) -and ([int]$cpu.LoadPercentage -lt 20)) { $cpuLow = $true }
    }
    catch { }
    if ($cpuLow -and $ramLow) {
        Write-Output 'Honest note: nothing here is running wild right now (CPU and RAM look low).'
        Write-Output 'These changes only trim background load a little. They will not make a bad PC fast.'
        Write-Output ''
    }

    Write-Output 'Here is the full plan. Read it before you answer anything.'
    Write-Output ''
    $number = 0
    foreach ($item in $plan) {
        $number++
        $ramPart = ''
        if (-not [string]::IsNullOrWhiteSpace([string]$item.RamNow)) {
            $ramPart = ' - RAM now: ' + [string]$item.RamNow
        }
        Write-Output ('{0}. {1} - will {2} - {3}{4}' -f $number, $item.Name, $item.Action, $item.Why, $ramPart)
    }
    Write-Output ''

    $safeGroup = @($plan | Where-Object { $_.Action -eq 'Disable startup' -or $_.Action -eq 'Set Manual and stop' })
    $chosenKeys = @{}
    $planPrinted = $true
    if ($safeGroup.Count -gt 0) {
        $answer = Invoke-PcFixUserPrompt ('Type "all" to change the {0} safe items above, or press Enter to pick one by one' -f $safeGroup.Count)
        if ($planPrinted -and (([string]$answer).Trim().ToLowerInvariant() -eq 'all')) {
            foreach ($item in $safeGroup) { $chosenKeys[[string]$item.Key] = $true }
        }
    }

    $number = 0
    foreach ($item in $plan) {
        $number++
        Write-Output ('{0}. {1} - {2}' -f $number, $item.Name, $item.Kind)
        Write-Output ('   Action: {0}' -f $item.Action)
        Write-Output ('   Why: {0}' -f $item.Why)
        if (-not [string]::IsNullOrWhiteSpace([string]$item.RamNow)) {
            Write-Output ('   Using now: {0}' -f $item.RamNow)
        }
        if ($item.Action -eq 'Protected' -or $item.Action -eq 'Info only') {
            Write-Output '   I will not change this one.'
            Write-Output ''
            continue
        }
        if ($item.Kind -eq 'Running app') {
            Write-Output '   Save your work in this app first. It will close.'
            if (([string]$item.Name).ToLowerInvariant() -eq 'msedgewebview2') {
                Write-Output '   Note: this also closes widgets inside other apps.'
            }
        }
        $already = $chosenKeys.ContainsKey([string]$item.Key)
        if (-not $already) {
            $answer = Invoke-PcFixUserPrompt ('Change this one? Type YES to change, anything else keeps it as is: ')
            if (Test-PcFixAnswerYes $answer) { $chosenKeys[[string]$item.Key] = $true }
        }
        else {
            Write-Output '   You picked "all" for the safe group.'
        }
        Write-Output ''
    }

    Write-Output 'One thing I cannot change for you: in Edge, open edge://settings/system and turn off "Start up faster" and "Continue running background apps when Microsoft Edge is closed".'
    $tasks = @(Get-PcFixScheduledTasks)
    if ($tasks.Count -gt 0) {
        Write-Output ('For info only, {0} scheduled tasks exist (updaters and such). I never disable tasks.' -f $tasks.Count)
    }
    Write-Output ''

    $toApply = @($plan | Where-Object { $chosenKeys.ContainsKey([string]$_.Key) -and $_.Action -ne 'Protected' -and $_.Action -ne 'Info only' })
    if ($toApply.Count -eq 0) {
        Write-Output 'Nothing changed. Run pchealth -Fix again any time.'
        return 0
    }

    $savedPath = Save-PcFixUndoPlan -Plan $toApply
    Write-Output ('Old settings saved to: ' + $savedPath)
    Write-Output 'Run pchealth -Undo to put them back.'
    Write-Output ''

    $done = @()
    $failed = @()
    foreach ($item in $toApply) {
        try {
            $ok = Invoke-PcFixApplyItem -Item $item
            if ($ok) { $done += ('Changed: ' + $item.Name) }
            else { $failed += ('Skipped: ' + $item.Name) }
        }
        catch {
            $failed += ('Could not change: ' + $item.Name)
        }
    }
    foreach ($line in $done) { Write-Output $line }
    foreach ($line in $failed) { Write-Output $line }
    Write-Output ''
    Write-Output (('Changed {0} thing(s).' -f $done.Count))
    if (@($failed).Count -gt 0) {
        foreach ($line in $failed) { Write-Output $line }
    }
    return 0
}

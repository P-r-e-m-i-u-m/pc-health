# Internet check and antivirus/firewall check.

function Get-PcHealthInternet {
    [System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = '1.1.1.1 is a public resolver address used as a ping target, not a computer name.')]
    param([switch]$NoNetwork)
    if ($NoNetwork) {
        return (New-PcResult -Category 'Internet' -Status 'Skipped' -Summary 'Skipped - you chose not to check the internet.' -Detail @('Use pchealth without -NoNetwork to check the internet.'))
    }
    $details = @()
    $latency = $null
    try { $latency = Get-PcConnectionLatency -ComputerName '1.1.1.1' } catch { $latency = $null }
    $dnsOk = $false
    try { $dnsOk = Test-PcDnsResolve -Name 'www.microsoft.com' } catch { $dnsOk = $false }

    if ($null -ne $latency) {
        $details += ('Internet reply time: {0} ms.' -f $latency)
    }
    else {
        $details += 'Internet reply time is unknown (ping did not answer).'
    }
    if ($dnsOk) { $details += 'Website names resolve (DNS works).' }
    else { $details += 'Website names did not resolve (DNS check failed).' }

    if (($null -ne $latency) -and ($latency -gt 300)) {
        return (New-PcResult -Category 'Internet' -Status 'Warn' -Summary 'Internet works but is very slow to answer.' -Detail $details -Advice 'If pages feel slow, restart the router. VPN and satellite internet can also look like this.')
    }
    if ($null -ne $latency) {
        return (New-PcResult -Category 'Internet' -Status 'Ok' -Summary 'Internet is working.' -Detail $details)
    }
    if ($dnsOk) {
        return (New-PcResult -Category 'Internet' -Status 'Warn' -Summary 'Websites work, but the reply-time check failed.' -Detail $details -Advice 'This is often normal. If websites open fine, no action is needed.')
    }
    return (New-PcResult -Category 'Internet' -Status 'Fail' -Summary 'Internet does not seem to work.' -Detail $details -Advice 'Restart the router, then check the cable or Wi-Fi connection.')
}

function Get-PcFirewallProfiles {
    return @(Get-NetFirewallProfile -ErrorAction Stop)
}

function Get-PcHealthSecurity {
    $details = @()
    $avSeen = $false
    $avOn = $false
    $avNamesOn = @()
    try {
        $products = @(Get-PcCim -Namespace 'root\SecurityCenter2' -ClassName 'AntivirusProduct')
        foreach ($p in $products) {
            $avSeen = $true
            $name = ConvertTo-PcSafeText ([string]$p.displayName)
            $state = 0
            try { $state = [int]$p.productState } catch { $state = 0 }
            $isOn = (($state -band 0xF000) -eq 0x1000)
            $outdated = (($state -band 0x0010) -ne 0)
            if ($isOn) {
                $avOn = $true
                $avNamesOn += $name
                $details += ('Antivirus on: {0}{1}.' -f $name, $(if ($outdated) { ' (virus definitions may be out of date)' } else { '' }))
            }
            else {
                $details += ('Antivirus off: {0}.' -f $name)
            }
        }
        if (-not $avSeen) { $details += 'No antivirus product was reported by Windows security.' }
    }
    catch {
        $details += 'Antivirus info is unknown.'
    }

    $fwUnknown = $false
    $fwAnyOff = $false
    try {
        $profiles = @(Get-PcFirewallProfiles)
        foreach ($prof in $profiles) {
            $pname = ConvertTo-PcSafeText ([string]$prof.Name)
            $enabled = $false
            try { $enabled = ([string]$prof.Enabled) -eq 'True' } catch { $enabled = $false }
            if ($enabled) { $details += ('Firewall on: {0}.' -f $pname) }
            else {
                $fwAnyOff = $true
                $details += ('Firewall off: {0}.' -f $pname)
            }
        }
        if ($profiles.Count -eq 0) { $fwUnknown = $true }
    }
    catch {
        $fwUnknown = $true
        $details += 'Firewall info is unknown.'
    }

    # Important: Windows Defender being off is normal when another
    # antivirus is on. Only the combined result matters here.
    if ((-not $avOn -and $avSeen) -and $fwAnyOff) {
        return (New-PcResult -Category 'Security' -Status 'Fail' -Summary 'Antivirus is turned off.' -Detail $details -Advice 'Turn on antivirus in Windows Security settings.')
    }
    if (-not $avSeen) {
        return (New-PcResult -Category 'Security' -Status 'Warn' -Summary 'No antivirus was found.' -Detail $details -Advice 'Open Windows Security and turn on antivirus protection.')
    }
    if (-not $avOn) {
        return (New-PcResult -Category 'Security' -Status 'Warn' -Summary 'Antivirus is turned off.' -Detail $details -Advice 'Turn on antivirus in Windows Security settings.')
    }
    if ($fwAnyOff) {
        return (New-PcResult -Category 'Security' -Status 'Warn' -Summary 'Antivirus is on, but a firewall profile is off.' -Detail $details -Advice 'Turn the firewall on in Windows Security settings.')
    }
    if ($avOn) {
        $details += ('Active antivirus: ' + ($avNamesOn -join ', ') + '.')
        return (New-PcResult -Category 'Security' -Status 'Ok' -Summary 'Antivirus is on.' -Detail $details)
    }
    return (New-PcResult -Category 'Security' -Status 'Skipped' -Summary 'Skipped - security info is unknown.' -Detail $details)
}

function Test-RemoteLinuxReachability {
    <#
    .SYNOPSIS
        Prueft die Erreichbarkeit der Remote-Linux-Geraete und sammelt Diagnosedaten.

    .DESCRIPTION
        Oeffentliche Debug-Funktion am Laufende der Wartung. Prueft die
        in Get-RemoteLinuxDeviceDefinition hinterlegten Geraete per SSH im
        BatchMode (ohne sudo und ohne Passwortabfrage). Nicht erreichbare
        Geraete sind kein Fehler: die Funktion wirft nicht, sondern liefert je
        Geraet ein Ergebnisobjekt. Bei erreichbaren Geraeten werden Boot-ID,
        Uptime, Kernel, Systemzustand, Temperatur, Throttling, fehlgeschlagene
        Einheiten und die letzten Journal-Fehlerzeilen bestmoeglich
        eingesammelt.

    .PARAMETER DeviceId
        Zu pruefende Geraete-Ids. Ohne Angabe werden alle bekannten Geraete
        geprueft.

    .PARAMETER TimeoutSeconds
        Zeitlimit je Geraet in Sekunden (Standard 20).

    .EXAMPLE
        Test-RemoteLinuxReachability

    .OUTPUTS
        PSCustomObject je Geraet mit DeviceId, DisplayName, SshAlias, HostName,
        Reachable, Status, Message, BootId, UptimeSeconds, Uptime, Kernel,
        SystemState, Temperature, Throttled, FailedUnits, JournalErrors,
        ElapsedSeconds und CheckedAt.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [string[]]$DeviceId = @(),

        [ValidateRange(1, 120)]
        [int]$TimeoutSeconds = 20
    )

    $definitions = @(Get-RemoteLinuxDeviceDefinition)
    $selected = @()
    if (@($DeviceId).Count -eq 0) {
        $selected = $definitions
    }
    else {
        foreach ($requestedId in @($DeviceId)) {
            if ([string]::IsNullOrWhiteSpace($requestedId)) { continue }
            $device = $definitions | Where-Object { $_.Id -eq $requestedId } | Select-Object -First 1
            if ($null -eq $device) {
                throw "Unbekanntes Remote-Linux-Geraet '$requestedId'."
            }
            if (@($selected | Where-Object { $_.Id -eq $device.Id }).Count -eq 0) {
                $selected += $device
            }
        }
    }

    $probeScript = @'
printf 'BOOT_ID=%s\n' "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || true)"
printf 'UPTIME_SECONDS=%s\n' "$(awk '{print $1}' /proc/uptime 2>/dev/null || true)"
printf 'KERNEL=%s\n' "$(uname -r 2>/dev/null || true)"
printf 'SYSTEM_STATE=%s\n' "$(systemctl is-system-running 2>/dev/null || true)"
printf 'TEMPERATURE=%s\n' "$(vcgencmd measure_temp 2>/dev/null || true)"
printf 'THROTTLED=%s\n' "$(vcgencmd get_throttled 2>/dev/null || true)"
printf 'FAILED_UNITS_BEGIN\n'
systemctl --failed --no-legend --no-pager 2>/dev/null || true
printf 'FAILED_UNITS_END\n'
printf 'JOURNAL_BEGIN\n'
journalctl -b -p err --no-pager -n 10 2>/dev/null || true
printf 'JOURNAL_END\n'
'@

    $results = @()
    foreach ($device in $selected) {
        $checkedAt = Get-Date
        $sshResult = Invoke-RemoteLinuxSshProcess -SshAlias $device.SshAlias -RemoteCommand $probeScript -TimeoutSeconds $TimeoutSeconds
        $reachable = $false
        $message = ''
        if (-not $sshResult.Started) {
            $detail = ([string]$sshResult.ErrorOutput).Trim()
            if ([string]::IsNullOrWhiteSpace($detail)) { $detail = 'SSH-Prozess konnte nicht gestartet werden.' }
            $message = "SSH zu '$($device.SshAlias)' nicht startbar: $detail"
        }
        elseif ($sshResult.TimedOut) {
            $message = "SSH zu '$($device.SshAlias)' hat das Zeitlimit von $TimeoutSeconds Sekunden ueberschritten."
        }
        elseif ([int]$sshResult.ExitCode -ne 0) {
            $detail = ([string]$sshResult.ErrorOutput).Trim()
            if ([string]::IsNullOrWhiteSpace($detail)) { $detail = "Exit-Code $($sshResult.ExitCode)" }
            $message = "SSH zu '$($device.SshAlias)' nicht moeglich: $detail"
        }
        else {
            $reachable = $true
            $message = "SSH zu '$($device.SshAlias)' erreichbar."
        }

        $bootId = ''
        $uptimeSeconds = $null
        $uptime = ''
        $kernel = ''
        $systemState = ''
        $temperature = ''
        $throttled = ''
        $failedUnits = ''
        $journalErrors = ''
        if ($reachable) {
            $outputText = ([string]$sshResult.Output).Replace("`r", '')
            $valuePattern = '(?m)^{0}=(.*)$'
            $match = [regex]::Match($outputText, ($valuePattern -f 'BOOT_ID'))
            if ($match.Success) { $bootId = $match.Groups[1].Value.Trim() }
            $match = [regex]::Match($outputText, ($valuePattern -f 'UPTIME_SECONDS'))
            if ($match.Success) {
                $parsedUptime = 0.0
                if ([double]::TryParse($match.Groups[1].Value.Trim(), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$parsedUptime)) {
                    $uptimeSeconds = [math]::Round($parsedUptime, 1)
                    $uptime = [TimeSpan]::FromSeconds($parsedUptime).ToString('d\.hh\:mm\:ss')
                }
            }
            $match = [regex]::Match($outputText, ($valuePattern -f 'KERNEL'))
            if ($match.Success) { $kernel = $match.Groups[1].Value.Trim() }
            $match = [regex]::Match($outputText, ($valuePattern -f 'SYSTEM_STATE'))
            if ($match.Success) { $systemState = $match.Groups[1].Value.Trim() }
            $match = [regex]::Match($outputText, ($valuePattern -f 'TEMPERATURE'))
            if ($match.Success) { $temperature = ($match.Groups[1].Value.Trim() -replace '^temp=', '') }
            $match = [regex]::Match($outputText, ($valuePattern -f 'THROTTLED'))
            if ($match.Success) { $throttled = ($match.Groups[1].Value.Trim() -replace '^throttled=', '') }
            $section = [regex]::Match($outputText, '(?s)FAILED_UNITS_BEGIN\r?\n(.*?)FAILED_UNITS_END')
            if ($section.Success) {
                $failedUnits = (($section.Groups[1].Value -split '\r?\n') | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join ' | '
            }
            $section = [regex]::Match($outputText, '(?s)JOURNAL_BEGIN\r?\n(.*?)JOURNAL_END')
            if ($section.Success) {
                $journalErrors = (($section.Groups[1].Value -split '\r?\n') | ForEach-Object { $_.Trim() } | Where-Object { $_ }) -join ' | '
            }
        }

        $results += [pscustomobject]@{
            DeviceId = $device.Id
            DisplayName = $device.DisplayName
            SshAlias = $device.SshAlias
            HostName = $device.HostName
            Reachable = $reachable
            Status = if ($reachable) { 'erreichbar' } else { 'nicht erreichbar' }
            Message = $message
            BootId = $bootId
            UptimeSeconds = $uptimeSeconds
            Uptime = $uptime
            Kernel = $kernel
            SystemState = $systemState
            Temperature = $temperature
            Throttled = $throttled
            FailedUnits = $failedUnits
            JournalErrors = $journalErrors
            ElapsedSeconds = $sshResult.ElapsedSeconds
            CheckedAt = $checkedAt
        }
    }

    return $results
}

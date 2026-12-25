function Update-RemoteLinuxSystem {
    <#
    .SYNOPSIS
        Aktualisiert die Pakete entfernter Linux-Geraete per SSH.

    .DESCRIPTION
        Fuehrt auf den in Get-RemoteLinuxDeviceDefinition hinterlegten
        Geraeten (RPi3 = SSH-Alias pi3, RPi5 = SSH-Alias docker) eine
        Systemaktualisierung per apt aus: apt-get update, Pflege der
        Linux-Header fuer den laufenden Kernel samt passendem Metapaket,
        Bereinigung alter Header-/Kbuild-Pakete nach erfolgreicher Pruefung,
        apt-get full-upgrade, autoremove und autoclean. Sind die Header fuer
        den laufenden Kernel bereits installiert und ist der build-Symlink
        vorhanden, werden sie nicht erneut installiert.

        Ein nicht erreichbares Geraet oder eine belegte Paketverwaltung
        wird mit Warnung uebersprungen; Fehler bei der Aktualisierung
        fuehren zum Scheitern des Schritts, die uebrigen Geraete werden
        weiter bearbeitet. Mit -RebootIfRequired wird bei Neustartbedarf
        ein Neustart ausgeloest und ueber die Boot-ID bestaetigt; mit
        -ForceReboot wird jedes erfolgreich aktualisierte Geraet unabhaengig
        vom Neustartbedarf neu gestartet (hoechstens ein Neustart je Geraet).

        Das sudo-Passwort wird nur ueber die Standardeingabe uebergeben und
        nie protokolliert; auf Geraeten mit NOPASSWD ist kein Passwort
        erforderlich.

    .PARAMETER DeviceId
        Zu bearbeitende Geraete-Ids (Standard: RPi3 und RPi5).

    .PARAMETER TimeoutMinutes
        Zeitlimit je Geraet in Minuten (Standard 20; 0 = kein internes Limit).

    .PARAMETER RebootIfRequired
        Loest bei erkanntem Neustartbedarf einen Neustart aus und wartet auf
        die Rueckkehr des Geraets. Ohne Angabe wird der Bedarf nur gemeldet.

    .PARAMETER ForceReboot
        Startet jedes erfolgreich aktualisierte Geraet neu, unabhaengig davon,
        ob ein neuerer Kernel oder /var/run/reboot-required einen Neustart
        verlangt, und wartet auf die Rueckkehr. Zusammen mit
        -RebootIfRequired erfolgt trotzdem nur ein Neustart je Geraet.

    .PARAMETER NoPasswordPrompt
        Fragt kein sudo-Passwort ab; ohne gueltigen Zugang wird das Geraet
        uebersprungen.

    .PARAMETER SecretsFile
        Pfad der gemeinsamen Secrets-Datei mit den DPAPI-verschluesselten
        sudo-Passwoertern. Ohne Angabe WinMaintenance.secrets neben dem
        aufrufenden Skript.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei des
        Moduls verwendet.

    .EXAMPLE
        Update-RemoteLinuxSystem -NoPasswordPrompt

    .EXAMPLE
        Update-RemoteLinuxSystem -DeviceId RPi3 -RebootIfRequired -NoPasswordPrompt

    .EXAMPLE
        Update-RemoteLinuxSystem -DeviceId RPi3,RPi5 -ForceReboot -NoPasswordPrompt
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '',
        Justification = 'SecretsFile ist der Pfad zur DPAPI-verschluesselten Secrets-Datei, kein Klartextpasswort.')]
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string[]]$DeviceId = @('RPi3', 'RPi5'),

        [ValidateRange(0, 1440)]
        [int]$TimeoutMinutes = 20,

        [switch]$RebootIfRequired,

        [switch]$ForceReboot,

        [switch]$NoPasswordPrompt,

        [string]$SecretsFile = $script:MaintenanceSecretsFile,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $stepId = 17
    $stepName = 'Remote Linux aktualisieren'

    $remoteScript = @'
#!/usr/bin/env bash
set -u
export DEBIAN_FRONTEND=noninteractive

if [ "$(id -u)" -ne 0 ]; then
  echo "Rootrechte erforderlich." >&2
  exit 90
fi

KVER="$(uname -r)"
ARCH="$(dpkg --print-architecture)"
BOOT_ID="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null || true)"
echo "Boot-ID: ${BOOT_ID}"
echo "=== Systemkontext ==="
echo "Hostname: $(hostname 2>/dev/null || true)"
if [ -r /etc/os-release ]; then
  . /etc/os-release
  echo "System: ${PRETTY_NAME:-unbekannt}"
fi
echo "Kernel: ${KVER}"
echo "Architektur: ${ARCH}"
echo "Uptime: $(uptime -p 2>/dev/null || uptime)"
if command -v vcgencmd >/dev/null 2>&1; then
  TEMP="$(vcgencmd measure_temp 2>/dev/null || true)"
  if [ -n "${TEMP}" ]; then
    echo "Temperatur: ${TEMP}"
  fi
fi
df -h /

if command -v fuser >/dev/null 2>&1; then
  if fuser /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/lib/apt/lists/lock /var/cache/apt/archives/lock >/dev/null 2>&1; then
    echo "APT_LOCKED=yes"
    exit 94
  fi
fi

echo "=== apt-get update ==="
apt-get update || exit $?

case "${KVER}" in
  *+rpt-*) META_PKG="linux-headers-${KVER#*+rpt-}" ;;
  *) META_PKG="linux-headers-${ARCH}" ;;
esac
CURRENT_HEADER="linux-headers-${KVER}"
HEADER_CURRENT_OK=no
if dpkg-query -W -f='${Status}\n' "${CURRENT_HEADER}" 2>/dev/null | grep -qx 'install ok installed' && test -f "/lib/modules/${KVER}/build/Makefile"; then
  HEADER_CURRENT_OK=yes
fi
META_INSTALLED=no
if dpkg-query -W -f='${Status}\n' "${META_PKG}" 2>/dev/null | grep -qx 'install ok installed'; then
  META_INSTALLED=yes
fi

if [ "${HEADER_CURRENT_OK}" = "yes" ]; then
  echo "Header fuer ${KVER} bereits installiert; Installation der Header uebersprungen."
fi

INSTALL_PACKAGES=()
if [ "${HEADER_CURRENT_OK}" != "yes" ]; then
  INSTALL_PACKAGES+=("${CURRENT_HEADER}")
fi
if [ "${META_INSTALLED}" != "yes" ]; then
  INSTALL_PACKAGES+=("${META_PKG}")
fi
if [ "${#INSTALL_PACKAGES[@]}" -gt 0 ]; then
  echo "=== apt-get install Header-Pakete ==="
  echo "Pakete: ${INSTALL_PACKAGES[*]}"
  apt-get install -y "${INSTALL_PACKAGES[@]}" || exit $?
else
  echo "=== Header-Pakete: Installation nicht erforderlich ==="
fi

if ! dpkg-query -W -f='${Status}\n' "${CURRENT_HEADER}" 2>/dev/null | grep -qx 'install ok installed'; then
  echo "Header-Paket ${CURRENT_HEADER} ist nicht installiert." >&2
  exit 92
fi
if ! test -f "/lib/modules/${KVER}/build/Makefile"; then
  echo "Header-Build-Verweis /lib/modules/${KVER}/build/Makefile fehlt." >&2
  exit 93
fi

CURRENT_HEADER_VERSION="$(dpkg-query -W -f='${Version}\n' "${CURRENT_HEADER}" 2>/dev/null || true)"
OLD_HEADER_PACKAGES=()
if [ -n "${CURRENT_HEADER_VERSION}" ]; then
  while IFS=$'\t' read -r PKG PKG_VERSION; do
    [ -n "${PKG}" ] || continue
    case "${PKG}" in
      linux-headers-*) SUFFIX="${PKG#linux-headers-}" ;;
      linux-kbuild-*) SUFFIX="${PKG#linux-kbuild-}" ;;
      *) continue ;;
    esac
    [[ "${SUFFIX}" =~ ^[0-9] ]] || continue
    if dpkg --compare-versions "${PKG_VERSION}" lt "${CURRENT_HEADER_VERSION}" 2>/dev/null; then
      OLD_HEADER_PACKAGES+=("${PKG}")
    fi
  done < <(dpkg-query -W -f='${Package}\t${Version}\t${Status}\n' 'linux-headers-*' 'linux-kbuild-*' 2>/dev/null | awk -F '\t' '$3 == "install ok installed" { print $1 "\t" $2 }')
fi

if [ "${#OLD_HEADER_PACKAGES[@]}" -gt 0 ]; then
  echo "=== Veraltete Header-Pakete entfernen ==="
  printf '  %s\n' "${OLD_HEADER_PACKAGES[@]}"
  apt-get purge -y "${OLD_HEADER_PACKAGES[@]}" || exit $?
else
  echo "Keine veralteten Header-Pakete gefunden."
fi

echo "=== apt-get full-upgrade ==="
apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold full-upgrade || exit $?
echo "=== apt-get autoremove ==="
apt-get -y autoremove || exit $?
echo "=== apt-get autoclean ==="
apt-get -y autoclean || exit $?

echo "=== Verbleibende Header-/Kbuild-Pakete ==="
dpkg-query -W -f='${Package} ${Version} ${Status}\n' 'linux-headers-*' 'linux-kbuild-*' 2>/dev/null | awk '$NF == "installed" { print $1, $2 }' | sort
if ! test -f "/lib/modules/${KVER}/build/Makefile"; then
  echo "Header-Build-Verweis /lib/modules/${KVER}/build/Makefile fehlt nach Abschluss." >&2
  exit 93
fi
echo "OK: Header fuer ${KVER} installiert, build-Symlink vorhanden."

echo "=== Status nach der Aktualisierung ==="
echo "Kernel: $(uname -r)"
echo "Uptime: $(uptime -p 2>/dev/null || uptime)"
if command -v vcgencmd >/dev/null 2>&1; then
  TEMP="$(vcgencmd measure_temp 2>/dev/null || true)"
  if [ -n "${TEMP}" ]; then
    echo "Temperatur: ${TEMP}"
  fi
fi
df -h /

REBOOT_REQUIRED=no
if [ -f /var/run/reboot-required ]; then
  REBOOT_REQUIRED=yes
fi
CURRENT_IMAGE_VERSION="$(dpkg-query -W -f='${Version}\n' "linux-image-${KVER}" 2>/dev/null || true)"
if [ -n "${CURRENT_IMAGE_VERSION}" ]; then
  while IFS=$'\t' read -r PKG PKG_VERSION; do
    [ -n "${PKG}" ] || continue
    case "${PKG}" in
      linux-image-*) SUFFIX="${PKG#linux-image-}" ;;
      *) continue ;;
    esac
    [[ "${SUFFIX}" =~ ^[0-9] ]] || continue
    if dpkg --compare-versions "${PKG_VERSION}" gt "${CURRENT_IMAGE_VERSION}" 2>/dev/null; then
      echo "Neuerer Kernel installiert: ${PKG} (${PKG_VERSION})"
      REBOOT_REQUIRED=yes
    fi
  done < <(dpkg-query -W -f='${Package}\t${Version}\t${Status}\n' 'linux-image-*' 2>/dev/null | awk -F '\t' '$3 == "install ok installed" { print $1 "\t" $2 }')
fi
if [ "${REBOOT_REQUIRED}" = "yes" ]; then
  echo "Neustart erforderlich: ja"
else
  echo "Neustart erforderlich: nein"
fi
exit 0
'@

    try {
        $stopwatch = Start-MaintenanceStep -StepId $stepId -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

        $definitions = @(Get-RemoteLinuxDeviceDefinition)
        $selected = @()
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

        if ($selected.Count -eq 0) {
            $noDeviceMessage = 'Keine Remote-Linux-Geraete ausgewaehlt - Schritt uebersprungen.'
            Write-MaintenanceEvent -Message $noDeviceMessage -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Warning) -Type Warning
            Write-Warning $noDeviceMessage
            Complete-MaintenanceStep -StepId $stepId -Name $stepName -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $noDeviceMessage -LogPath $LogPath
            return
        }

        if (-not $PSCmdlet.ShouldProcess(($selected.DisplayName -join ', '), 'apt-Upgrade, Linux-Header pflegen und optional neu starten')) {
            Complete-MaintenanceStep -StepId $stepId -Name $stepName -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
            return
        }

        $updatedCount = 0
        $skippedCount = 0
        $failedReasons = New-Object System.Collections.Generic.List[string]

        foreach ($device in $selected) {
            $deviceStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
            Write-MaintenanceLogSection -Name "Remote Linux: $($device.DisplayName)" -LogPath $LogPath | Out-Null

            $credential = Confirm-RemoteLinuxSudoCredential -DeviceId $device.Id -SecretsFile $SecretsFile -NoPasswordPrompt:$NoPasswordPrompt
            if (-not $credential.Success) {
                $skipReason = if ($credential.Source -eq 'Unreachable') {
                    "nicht erreichbar ($($credential.Message))"
                }
                else {
                    "kein gueltiger sudo-Zugang ($($credential.Message))"
                }
                "Remote Linux $($device.DisplayName) uebersprungen: $skipReason" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceEvent -Message "Remote Linux $($device.DisplayName) uebersprungen: $skipReason" -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Warning) -Type Warning
                $skippedCount++
                Write-MaintenanceStepOutcome -Name $device.SshAlias -Status 'uebersprungen' -Reason $skipReason -ElapsedSeconds $deviceStopwatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                $deviceStopwatch.Stop()
                continue
            }

            "sudo-Zugang: $($credential.Message)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $plainPassword = Get-RemoteLinuxSudoCredentialText -DeviceId $device.Id
            if ($null -eq $plainPassword) {
                $missingReason = 'sudo-Zugang nicht im Speicher verfuegbar'
                "Remote Linux $($device.DisplayName) uebersprungen: $missingReason" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceEvent -Message "Remote Linux $($device.DisplayName) uebersprungen: $missingReason" -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Warning) -Type Warning
                $skippedCount++
                Write-MaintenanceStepOutcome -Name $device.SshAlias -Status 'uebersprungen' -Reason $missingReason -ElapsedSeconds $deviceStopwatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                $deviceStopwatch.Stop()
                continue
            }

            try {
                $sshResult = Invoke-RemoteLinuxSshScript -SshAlias $device.SshAlias -ScriptText $remoteScript -StandardInput $plainPassword -TimeoutSeconds ([double]$TimeoutMinutes * 60)
            }
            finally {
                $plainPassword = $null
            }

            if (-not [string]::IsNullOrWhiteSpace([string]$sshResult.Output)) {
                [string]$sshResult.Output | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            if (-not [string]::IsNullOrWhiteSpace([string]$sshResult.ErrorOutput)) {
                [string]$sshResult.ErrorOutput | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }

            $classifySkippedReason = ''
            if (-not $sshResult.Started) {
                $failureText = if (-not [string]::IsNullOrWhiteSpace([string]$sshResult.ErrorOutput)) { ([string]$sshResult.ErrorOutput).Trim() } else { 'SSH-Prozess konnte nicht gestartet werden.' }
                $failedReasons.Add("$($device.DisplayName): $failureText") | Out-Null
                Write-MaintenanceLogOutput -InputObject "Fehler $($device.DisplayName): $failureText" -LogPath $LogPath | Out-Null
                Write-MaintenanceStepOutcome -Name $device.SshAlias -Status 'gescheitert' -Reason $failureText -ElapsedSeconds $deviceStopwatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                $deviceStopwatch.Stop()
                continue
            }
            elseif ($sshResult.TimedOut) {
                $failureText = "Zeitlimit von $TimeoutMinutes Minuten ueberschritten."
                $failedReasons.Add("$($device.DisplayName): $failureText") | Out-Null
                Write-MaintenanceLogOutput -InputObject "Fehler $($device.DisplayName): $failureText" -LogPath $LogPath | Out-Null
                Write-MaintenanceStepOutcome -Name $device.SshAlias -Status 'gescheitert' -Reason $failureText -ElapsedSeconds $deviceStopwatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                $deviceStopwatch.Stop()
                continue
            }
            elseif ($sshResult.ExitCode -eq 255) {
                $classifySkippedReason = 'SSH-Verbindung waehrend der Aktualisierung verloren'
            }
            elseif ($sshResult.ExitCode -eq 94) {
                $classifySkippedReason = 'Paketverwaltung (apt/dpkg) ist belegt'
            }
            elseif ($sshResult.ExitCode -eq 91) {
                $classifySkippedReason = 'sudo-Authentifizierung fehlgeschlagen'
            }
            elseif ($sshResult.ExitCode -ne 0) {
                $errorDetail = ([string]$sshResult.ErrorOutput).Trim()
                if ([string]::IsNullOrWhiteSpace($errorDetail)) { $errorDetail = "Exit-Code $($sshResult.ExitCode)" }
                $failureText = "Exit-Code $($sshResult.ExitCode): $errorDetail"
                $failedReasons.Add("$($device.DisplayName): $failureText") | Out-Null
                Write-MaintenanceLogOutput -InputObject "Fehler $($device.DisplayName): $failureText" -LogPath $LogPath | Out-Null
                Write-MaintenanceStepOutcome -Name $device.SshAlias -Status 'gescheitert' -Reason $failureText -ElapsedSeconds $deviceStopwatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                $deviceStopwatch.Stop()
                continue
            }

            if (-not [string]::IsNullOrWhiteSpace($classifySkippedReason)) {
                "Remote Linux $($device.DisplayName) uebersprungen: $classifySkippedReason" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceEvent -Message "Remote Linux $($device.DisplayName) uebersprungen: $classifySkippedReason" -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Warning) -Type Warning
                $skippedCount++
                Write-MaintenanceStepOutcome -Name $device.SshAlias -Status 'uebersprungen' -Reason $classifySkippedReason -ElapsedSeconds $deviceStopwatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                $deviceStopwatch.Stop()
                continue
            }

            $outputText = [string]$sshResult.Output
            $rebootRequired = ($outputText -match '(?m)^Neustart erforderlich:\s*ja\s*$')
            $bootIdMatch = [regex]::Match($outputText, '(?m)^Boot-ID:\s*(\S+)\s*$')
            $bootId = if ($bootIdMatch.Success) { $bootIdMatch.Groups[1].Value } else { '' }

            $forceReboot = [bool]$ForceReboot
            if ($forceReboot -or $rebootRequired) {
                $triggerReboot = $forceReboot -or ([bool]$RebootIfRequired -and $rebootRequired)
                if ($triggerReboot) {
                    if ($forceReboot) {
                        $rebootRequestMessage = 'Neustart angefordert (Option "Neustart Remote-Geraete"), unabhaengig vom Bedarf.'
                    }
                    else {
                        $rebootRequestMessage = 'Neustart angefordert (Option "Neustart bei Bedarf ausfuehren").'
                    }
                    $rebootRequestMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    Write-MaintenanceEvent -Message "Remote Linux $($device.DisplayName): $rebootRequestMessage" -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Info) -Type Information
                    $rebootPassword = Get-RemoteLinuxSudoCredentialText -DeviceId $device.Id
                    if ($null -eq $rebootPassword) {
                        $rebootWarning = 'Neustart nicht ausgeloest: sudo-Zugang nicht im Speicher verfuegbar.'
                        $rebootWarning | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        Write-MaintenanceEvent -Message "Remote Linux $($device.DisplayName): $rebootWarning" -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Warning) -Type Warning
                    }
                    else {
                        try {
                            $rebootResult = Invoke-RemoteLinuxReboot -SshAlias $device.SshAlias -StandardInput $rebootPassword -PreviousBootId $bootId -TimeoutSeconds 180
                        }
                        finally {
                            $rebootPassword = $null
                        }
                        $rebootMessage = "Neustart: $($rebootResult.Message)"
                        $rebootMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        if (-not $rebootResult.Rebooted) {
                            Write-MaintenanceEvent -Message "Remote Linux $($device.DisplayName): $($rebootResult.Message)" -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Warning) -Type Warning
                        }
                    }
                }
                else {
                    $rebootMessage = 'Neustart erforderlich (Kernel/Firmware); weder "Neustart bei Bedarf ausfuehren" noch "Neustart Remote-Geraete" ist aktiviert.'
                    $rebootMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    Write-MaintenanceEvent -Message "Remote Linux $($device.DisplayName): $rebootMessage" -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Info) -Type Information
                }
            }

            $updatedCount++
            Write-MaintenanceStepOutcome -Name $device.SshAlias -Status 'erledigt' -ElapsedSeconds $deviceStopwatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
            $deviceStopwatch.Stop()
        }

        if ($failedReasons.Count -gt 0) {
            throw ("Remote Linux Aktualisierung fehlgeschlagen: " + ($failedReasons -join '; '))
        }

        if ($updatedCount -eq 0) {
            $skipSummary = 'Kein Remote-Linux-Geraet aktualisiert (nicht erreichbar oder kein gueltiger sudo-Zugang).'
            $skipSummary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Complete-MaintenanceStep -StepId $stepId -Name $stepName -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $skipSummary -LogPath $LogPath
            return
        }

        "Remote Linux: $updatedCount aktualisiert, $skippedCount uebersprungen." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Complete-MaintenanceStep -StepId $stepId -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        $failureMessage = $_.Exception.Message
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $failureMessage -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message "Remote Linux Fehler: $failureMessage" -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Error) -Type Error
        throw
    }
}

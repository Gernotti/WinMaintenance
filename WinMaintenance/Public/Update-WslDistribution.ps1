function Update-WslDistribution {
    <#
    .SYNOPSIS
        Aktualisiert die Pakete einer WSL-Distribution (apt).

    .DESCRIPTION
        Prueft, ob WSL nutzbar ist und die Distribution apt/apt-get
        bereitstellt, und fuehrt anschliessend 'apt-get update',
        'apt-get dist-upgrade', 'apt-get autoremove' und 'apt-get autoclean'
        aus. Die Ausgabe wird in die Logdatei
        'WinMaintenance_YYYY-MM-DD_HH-mm.log' im Benutzerprofil geschrieben.

        Die Rechteerhoehung erfolgt ausschliesslich per sudo innerhalb der
        Distribution; die WSL-Sitzung selbst laeuft im Benutzerkontext. Das
        sudo-Passwort wird ueber die Standardeingabe uebergeben und nie
        protokolliert.

        Fehlt WSL, ist keine Distribution installiert oder nutzt sie kein apt,
        wird der Schritt uebersprungen. Schlaegt das Update fehl, schlaegt der
        Schritt fehl.

    .PARAMETER Distribution
        Optionaler Name der WSL-Distribution. Ohne Angabe wird die
        Standarddistribution verwendet.

    .PARAMETER SecretsFile
        Pfad der gemeinsamen Secrets-Datei mit dem DPAPI-verschluesselten
        sudo-Passwort. Ohne Angabe wird WinMaintenance.secrets neben dem
        aufrufenden Skript verwendet.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei verwendet.

    .PARAMETER TimeoutMinutes
        Maximale Laufzeit des Updates in Minuten (Standard 90).

    .PARAMETER NoPasswordPrompt
        Fragt kein sudo-Passwort ab; ohne gespeichertes Passwort wird der
        Schritt uebersprungen. Im Wartungslauf ist die Abfrage bereits vor dem
        TUI bzw. beim Aktivieren des Schritts erfolgt.

    .EXAMPLE
        Update-WslDistribution

    .EXAMPLE
        Update-WslDistribution -Distribution 'Ubuntu' -TimeoutMinutes 120
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '',
        Justification = 'SecretsFile ist der Pfad zur DPAPI-verschluesselten Secrets-Datei, kein Klartextpasswort.')]
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$Distribution,

        [string]$SecretsFile = $script:MaintenanceSecretsFile,

        [string]$LogPath = $script:MaintenanceLogFile,

        [int]$TimeoutMinutes = 90,

        [switch]$NoPasswordPrompt
    )

    try {
        $stopwatch = Start-MaintenanceStep -StepId 16 -Name 'Ubuntu-Update (WSL)'
        Write-MaintenanceLogSection -Name 'Ubuntu-Update (WSL)' -LogPath $LogPath | Out-Null

        $distributions = @(Get-WslDistribution)
        if ($distributions.Count -eq 0) {
            $message = 'WSL nicht verfuegbar oder keine Distribution installiert - Schritt uebersprungen.'
            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 16 -Kind Warning) -Type Warning
            Write-Warning $message
            Complete-MaintenanceStep -StepId 16 -Name 'Ubuntu-Update (WSL)' -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
            return
        }

        if ($Distribution) {
            $target = $distributions | Where-Object { $_.Name -eq $Distribution } | Select-Object -First 1
            if (-not $target) {
                throw "WSL-Distribution '$Distribution' wurde nicht gefunden. Verfuegbar: $(($distributions.Name) -join ', ')."
            }
        }
        else {
            $target = $distributions | Where-Object { $_.IsDefault } | Select-Object -First 1
            if (-not $target) {
                $target = $distributions[0]
            }
        }

        "Distribution: $($target.Name) (WSL $($target.Version))" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if (-not (Test-WslAptDistribution -Name $target.Name)) {
            $message = "WSL-Distribution '$($target.Name)' nutzt kein apt/apt-get - Schritt uebersprungen."
            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 16 -Kind Warning) -Type Warning
            Write-Warning $message
            Complete-MaintenanceStep -StepId 16 -Name 'Ubuntu-Update (WSL)' -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
            return
        }

        $credential = Confirm-WslSudoCredential -Distribution $target.Name -SecretsFile $SecretsFile -NoPasswordPrompt:$NoPasswordPrompt
        "sudo-Passwort: $($credential.Message)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if (-not $credential.Success) {
            $message = 'Kein gueltiges sudo-Passwort - Schritt uebersprungen.'
            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 16 -Kind Warning) -Type Warning
            Write-Warning $message
            Complete-MaintenanceStep -StepId 16 -Name 'Ubuntu-Update (WSL)' -Stopwatch $stopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
            return
        }

        if (-not $PSCmdlet.ShouldProcess($target.Name, 'apt-get update, dist-upgrade, autoremove und autoclean ausfuehren')) {
            Complete-MaintenanceStep -StepId 16 -Name 'Ubuntu-Update (WSL)' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
            return
        }

        $scriptText = @'
#!/usr/bin/env bash
export DEBIAN_FRONTEND=noninteractive

SUDO_PASSWORD=''
read -r SUDO_PASSWORD || true

if [ -z "$SUDO_PASSWORD" ]; then
    echo "Kein sudo-Passwort uebergeben." >&2
    exit 90
fi

authenticate() {
    printf '%s\n' "$SUDO_PASSWORD" | sudo -S -p '' -v
}

echo "=== Systemkontext ==="
uname -r
if [ -r /etc/os-release ]; then
    . /etc/os-release
    echo "$PRETTY_NAME"
fi
df -h /

if ! authenticate; then
    echo "sudo-Authentifizierung fehlgeschlagen." >&2
    exit 91
fi

echo "=== apt-get update ==="
authenticate && sudo -n apt-get update </dev/null || exit $?

echo "=== apt-get dist-upgrade ==="
authenticate && sudo -n apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold dist-upgrade </dev/null || exit $?

echo "=== apt-get autoremove ==="
authenticate && sudo -n apt-get -y autoremove </dev/null || exit $?

echo "=== apt-get autoclean ==="
authenticate && sudo -n apt-get -y autoclean </dev/null || exit $?

echo "=== Ubuntu-Update abgeschlossen ==="
exit 0
'@

        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($script:WslSudoPasswordCache)
        $aptProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
        Write-MaintenanceLogSection -Name 'apt-get' -LogPath $LogPath | Out-Null
        try {
            $plainPassword = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
            $result = Invoke-WslBashScript -Distribution $target.Name -ScriptText $scriptText -StandardInput $plainPassword -TimeoutMinutes $TimeoutMinutes
        }
        finally {
            $plainPassword = $null
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }

        if ($result.Output) {
            $result.Output | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        if ($result.ErrorOutput) {
            $result.ErrorOutput | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        "Ubuntu-Update Exit-Code: $($result.ExitCode)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if ($result.ExitCode -ne 0) {
            Write-MaintenanceStepOutcome -Name 'apt-get' -Status 'gescheitert' -Reason "Exit-Code $($result.ExitCode)." -ElapsedSeconds $aptProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
            throw "Ubuntu-Update in '$($target.Name)' ist mit Exit-Code $($result.ExitCode) fehlgeschlagen."
        }

        Write-MaintenanceStepOutcome -Name 'apt-get' -Status 'erledigt' -ElapsedSeconds $aptProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        Complete-MaintenanceStep -StepId 16 -Name 'Ubuntu-Update (WSL)' -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Ubuntu-Update (WSL)' -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "WSL-Update Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 16 -Kind Error) -Type Error
        throw
    }
}

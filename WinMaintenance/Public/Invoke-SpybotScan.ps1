function Invoke-SpybotScan {
    <#
    .SYNOPSIS
        Aktualisiert Spybot-Signaturen, scannt das System und bereinigt Funde.

    .DESCRIPTION
        Fuehrt die drei Schritte von Spybot - Search & Destroy 2 in einem
        Durchlauf aus:

        1. Signaturupdate ueber 'SDUpdateCmd.exe /silent /taskbarhide'
        2. System-Scan ueber 'SDScanCmd.exe /silent /taskbarhide /fixall'
           (optional '/deepscan')
        3. Bewertung des Scan-Exit-Codes und Protokollierung

        Mit '/fixall' bereinigt Spybot die Funde nach dem Scan selbst. Die
        Exit-Codes werden ausgewertet:

          0 = keine Funde
          2 = Spyware bereinigt
          4 = Usage Tracks bereinigt
          6 = Spyware und Usage Tracks bereinigt
          1 = Fehler

        Der Scan benoetigt Administratorrechte. Laeuft der Aufrufer nicht
        erhoeht, wird der gesamte Ablauf ueber 'Invoke-ElevatedCommand' in
        einem erhoehten Prozess ausgefuehrt (eine UAC-Abfrage).

        Ein fehlgeschlagenes Signaturupdate ist kein Abbruchgrund: Der Scan
        laeuft mit den vorhandenen Signaturen weiter, die Abschlusszeile
        weist das Update jedoch als fehlgeschlagen aus.

        Das Log enthaelt eine Abschlusszeile, zum Beispiel
        'Spybot: Signaturen aktualisiert, Scan: keine Funde (Exit-Code 0).'

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Tageslogdatei
        verwendet.

    .PARAMETER DeepScan
        Startet den gruendlichen Scan ('/deepscan'). Standardmaessig laeuft
        der normale Scan.

    .PARAMETER SkipSignatureUpdate
        Ueberspringt das Signaturupdate und scannt mit den vorhandenen
        Signaturen.

    .PARAMETER SignatureTimeoutMinutes
        Zeitlimit fuer das Signaturupdate in Minuten (Standard 10).

    .PARAMETER ScanTimeoutMinutes
        Zeitlimit fuer den Scan in Minuten (Standard 25, kleiner als der
        Watchdog des Schritts, damit der Abbruch sauber protokolliert wird).

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute Erhoehung im Kindprozess.

    .EXAMPLE
        Invoke-SpybotScan

    .EXAMPLE
        Invoke-SpybotScan -DeepScan

    .EXAMPLE
        Invoke-SpybotScan -WhatIf

    .NOTES
        Fehler werden mit EventID 9650 protokolliert; uebersprungene Anteile
        (kein Spybot, fehlendes Signaturupdate) mit 9651.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$DeepScan,

        [switch]$SkipSignatureUpdate,

        [double]$SignatureTimeoutMinutes = 10,

        [double]$ScanTimeoutMinutes = 25,

        [switch]$SkipElevation
    )

    $stepName = 'Spybot-Scan'

    $installation = Get-SpybotInstallation
    if ($null -eq $installation) {
        $message = 'Spybot - Search & Destroy ist nicht installiert - Schritt uebersprungen.'
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        'Spybot: nicht installiert.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID 9651 -Type Warning
        Write-Warning $message
        return
    }

    if (-not $PSCmdlet.ShouldProcess('Spybot - Search & Destroy', 'Signaturen aktualisieren, scannen und Funde bereinigen')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    if (-not $SkipElevation -and -not (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        $tempDirectory = Join-Path $env:TEMP ('WinMaintenance_Spybot_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'invoke-spybot.ps1'
        $childLog = Join-Path $tempDirectory 'child.log'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path
        $escapedManifest = $moduleManifest.Replace("'", "''")
        $escapedLogPath = $LogPath.Replace("'", "''")

        $extraArguments = ''
        if ($DeepScan) {
            $extraArguments += ' -DeepScan'
        }
        if ($SkipSignatureUpdate) {
            $extraArguments += ' -SkipSignatureUpdate'
        }

        $childText = @"
`$ErrorActionPreference = 'Stop'
Import-Module '$escapedManifest' -Force
Invoke-SpybotScan -SkipElevation$extraArguments -SignatureTimeoutMinutes $SignatureTimeoutMinutes -ScanTimeoutMinutes $ScanTimeoutMinutes -LogPath '$escapedLogPath'
"@
        [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

        try {
            $preferredPowerShell = Get-PreferredPowerShellExecutable
            if ($null -ne $preferredPowerShell) {
                $powerShellPath = $preferredPowerShell.Path
            }
            else {
                $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            }

            $exitCode = Invoke-ElevatedCommand -FilePath $powerShellPath -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $childScript) -LogFile $LogPath -WorkingDirectory $env:USERPROFILE
            if ($exitCode -ne 0) {
                $details = ''
                if (Test-Path -LiteralPath $childLog) {
                    $details = ((Get-Content -LiteralPath $childLog -Tail 20 -ErrorAction SilentlyContinue) -join [Environment]::NewLine)
                }
                throw "Spybot-Scan im erhoehten Kontext fehlgeschlagen (Exit-Code $exitCode). $details"
            }
        }
        finally {
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

        if (-not [string]::IsNullOrWhiteSpace($installation.Version)) {
            "Installiert: Spybot - Search & Destroy $($installation.Version) in $($installation.InstallDir)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            "Installiert: Spybot - Search & Destroy in $($installation.InstallDir)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        # Schritt 1: Signaturen.
        $updateText = 'Signaturupdate uebersprungen'
        if ($SkipSignatureUpdate) {
            'Signaturupdate per Schalter uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            '--- SDUpdateCmd.exe /silent /taskbarhide ---' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $updateResult = Invoke-ExternalCommandWithTimeout -FilePath $installation.UpdateCommand -ArgumentList @('/silent', '/taskbarhide') -TimeoutMinutes $SignatureTimeoutMinutes -StepName 'Spybot: Signaturupdate' -LogPath $LogPath

            if ($updateResult.Killed) {
                $updateText = 'Signaturupdate abgebrochen (Zeitlimit)'
                Write-Warning 'Spybot: Signaturupdate durch den Watchdog abgebrochen.'
                Write-MaintenanceEvent -Message 'Spybot: Signaturupdate durch den Watchdog abgebrochen.' -EventID 2003 -Type Error
            }
            elseif ($null -eq $updateResult.ExitCode -or $updateResult.ExitCode -eq 0) {
                # Ein fehlender Exit-Code entsteht nur bei Cmdlet-Aufrufen
                # (Test-Stubs); der Aufruf selbst ist dann durchgelaufen.
                $updateText = 'Signaturen aktualisiert'
            }
            else {
                $updateText = "Signaturupdate fehlgeschlagen (Exit-Code $($updateResult.ExitCode))"
                Write-MaintenanceEvent -Message "Spybot: Signaturupdate meldet Exit-Code $($updateResult.ExitCode)." -EventID 9651 -Type Warning
            }
            "$updateText." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        # Schritt 2: Scan und Bereinigung.
        $scanArguments = @('/silent', '/taskbarhide', '/fixall')
        if ($DeepScan) {
            $scanArguments += '/deepscan'
        }

        '--- SDScanCmd.exe /silent /taskbarhide /fixall ---' |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        $scanResult = Invoke-ExternalCommandWithTimeout -FilePath $installation.ScanCommand -ArgumentList $scanArguments -TimeoutMinutes $ScanTimeoutMinutes -StepName 'Spybot: Scan' -LogPath $LogPath

        if ($scanResult.Killed -or $scanResult.TimedOut) {
            throw "Spybot-Scan hat das Zeitlimit von $ScanTimeoutMinutes Minuten ueberschritten und wurde abgebrochen."
        }

        $scanExitCode = 0
        if ($null -ne $scanResult.ExitCode) {
            $scanExitCode = [int]$scanResult.ExitCode
        }
        $scanText = $null
        switch ($scanExitCode) {
            0 { $scanText = 'keine Funde' }
            2 { $scanText = 'Spyware bereinigt' }
            4 { $scanText = 'Usage Tracks bereinigt' }
            6 { $scanText = 'Spyware und Usage Tracks bereinigt' }
            default { $scanText = $null }
        }

        if ($null -eq $scanText) {
            throw "Spybot-Scan meldet Exit-Code $scanExitCode (Scan fehlgeschlagen)."
        }

        $summary = "Spybot: $updateText, Scan: $scanText (Exit-Code $scanExitCode)."
        $summary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if ($scanExitCode -ne 0) {
            Write-MaintenanceEvent -Message "Spybot-Scan: $scanText (Exit-Code $scanExitCode)." -EventID 9652 -Type Information
        }

        Complete-MaintenanceStep -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Spybot-Scan Fehler: $($_.Exception.Message)" -EventID 9650 -Type Error
        throw
    }
}

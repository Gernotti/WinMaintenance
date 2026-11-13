function Update-Spybot {
    <#
    .SYNOPSIS
        Aktualisiert Spybot-Signaturen und Programm; optional mit System-Scan
        und Bereinigung der Funde.

    .DESCRIPTION
        Fuehrt die Aktualisierung von Spybot - Search & Destroy 2 aus:

        1. Signatur- und Programmupdate ueber
           'SDUpdateCmd.exe /silent /taskbarhide'

        Das Update ist die Hauptaufgabe des Schritts. Der System-Scan ist eine
        Unteroption, weil er je nach System sehr lange dauert:

        2. Mit -Scan: System-Scan ueber
           'SDScanCmd.exe /silent /taskbarhide /fixall'
           (optional '/deepscan')

        '/fixall' entspricht dem Loesen der gefundenen Punkte: Spybot
        bereinigt die Funde nach dem Scan selbst, ohne interaktives
        Ergebnisfenster. Der Schritt protokolliert vor dem Scan, dass die
        Bereinigung aktiv ist, und bewertet anschliessend den Exit-Code:

          0 = keine Funde
          2 = Spyware bereinigt
          4 = Usage Tracks bereinigt
          6 = Spyware und Usage Tracks bereinigt
          1 = Fehler

        Abschlusszeilen im Log, zum Beispiel:

          'Spybot: Signaturen aktualisiert, kein System-Scan (Unteroption aus).'
          'Spybot: Signaturen aktualisiert, Scan: keine Funde (Exit-Code 0).'
          'Spybot: Signaturen aktualisiert, Scan: Spyware und Usage Tracks
           bereinigt (Exit-Code 6).'

        Der Schritt benoetigt Administratorrechte. Laeuft der Aufrufer nicht
        erhoeht, wird der gesamte Ablauf ueber 'Invoke-ElevatedCommand' in
        einem erhoehten Prozess ausgefuehrt (eine UAC-Abfrage).

    .PARAMETER Scan
        Fuehrt den System-Scan inklusive Bereinigung aus. Entspricht der
        TUI-Unteroption 'Vollstaendigen System-Scan durchfuehren' und ist
        standardmaessig deaktiviert.

    .PARAMETER DeepScan
        Startet den gruendlichen Scan ('/deepscan'). Nur wirksam zusammen mit
        -Scan.

    .PARAMETER SkipSignatureUpdate
        Ueberspringt das Signatur- und Programmupdate.

    .PARAMETER SignatureTimeoutMinutes
        Zeitlimit fuer das Update in Minuten (Standard 10).

    .PARAMETER ScanTimeoutMinutes
        Zeitlimit fuer den Scan in Minuten (Standard 25, kleiner als der
        Watchdog des Schritts, damit der Abbruch sauber protokolliert wird).

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Tageslogdatei
        verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute Erhoehung im Kindprozess.

    .EXAMPLE
        Update-Spybot

    .EXAMPLE
        Update-Spybot -Scan

    .EXAMPLE
        Update-Spybot -Scan -DeepScan

    .EXAMPLE
        Update-Spybot -WhatIf

    .NOTES
        Fehler werden mit EventID 9650 protokolliert; uebersprungene Anteile
        (kein Spybot, fehlendes Signaturupdate) mit 9651, Funde mit 9652.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [switch]$Scan,

        [switch]$DeepScan,

        [switch]$SkipSignatureUpdate,

        [double]$SignatureTimeoutMinutes = 10,

        [double]$ScanTimeoutMinutes = 25,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipElevation
    )

    $stepName = 'Spybot-Update'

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

    if (-not $PSCmdlet.ShouldProcess('Spybot - Search & Destroy', 'Signaturen und Programm aktualisieren, optional System-Scan mit Bereinigung')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    if (-not $SkipElevation -and -not (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        $tempDirectory = Join-Path $env:TEMP ('WinMaintenance_Spybot_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'update-spybot.ps1'
        $childLog = Join-Path $tempDirectory 'child.log'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path
        $escapedManifest = $moduleManifest.Replace("'", "''")
        $escapedLogPath = $LogPath.Replace("'", "''")

        $extraArguments = ''
        if ($Scan) {
            $extraArguments += ' -Scan'
        }
        if ($DeepScan) {
            $extraArguments += ' -DeepScan'
        }
        if ($SkipSignatureUpdate) {
            $extraArguments += ' -SkipSignatureUpdate'
        }

        $childText = @"
`$ErrorActionPreference = 'Stop'
Import-Module '$escapedManifest' -Force
Update-Spybot -SkipElevation$extraArguments -SignatureTimeoutMinutes $SignatureTimeoutMinutes -ScanTimeoutMinutes $ScanTimeoutMinutes -LogPath '$escapedLogPath'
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
                throw "Spybot-Aktualisierung im erhoehten Kontext fehlgeschlagen (Exit-Code $exitCode). $details"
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

        # Schritt 1: Signaturen und Programm.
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

        # Schritt 2: optionaler System-Scan mit Bereinigung.
        if (-not $Scan) {
            $summary = "Spybot: $updateText, kein System-Scan (Unteroption aus)."
            $summary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Complete-MaintenanceStep -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
            return
        }

        $scanArguments = @('/silent', '/taskbarhide', '/fixall')
        if ($DeepScan) {
            $scanArguments += '/deepscan'
        }

        '--- SDScanCmd.exe /silent /taskbarhide /fixall ---' |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        'Bereinigung aktiv: Spybot entfernt gefundene Punkte nach dem Scan selbst (/fixall).' |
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
        Write-MaintenanceEvent -Message "Spybot-Aktualisierung Fehler: $($_.Exception.Message)" -EventID 9650 -Type Error
        throw
    }
}

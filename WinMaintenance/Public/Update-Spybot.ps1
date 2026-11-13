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
           'SDScan.exe /scan /silent /taskbarhide /autoclose'
           (optional '/deepscan')

        3. Mit -Scan: Loesen der Funde ueber
           'SDCleaner.exe /autoclean /silent /taskbarhide /autoclose'

        Der Scan laeuft bewusst ueber das Scanmodul (SDScan.exe) und nicht
        ueber den Kommandozeilen-Scanner (SDScanCmd.exe): Nur das Scanmodul
        fuehrt den konfigurierten System-Scan durch. SDScanCmd.exe arbeitet in
        dieser Installation mit einer eigenen, stark eingeschraenkten
        Dateiliste und blieb mit '/fixall' unbeendet (gemessen: ueber 78
        Minuten ohne Ergebnis und ohne Report).

        SDScan.exe bereinigt nicht selbst; 'SDCleaner.exe /autoclean' loest
        die Funde des letzten Scans. Der Schritt protokolliert vor der
        Bereinigung, dass sie aktiv ist, und wertet danach den Report aus.

        Abschlusszeilen im Log, zum Beispiel:

          'Spybot: Signaturen aktualisiert, kein System-Scan (Unteroption aus).'
          'Spybot: Signaturen aktualisiert, Scan: 7 Funde, 7 bereinigt
           (Bereinigung ausgefuehrt, Dauer 00:15:21).'
          'Spybot: Signaturen aktualisiert, Scan: 0 Funde, 0 bereinigt
           (Bereinigung ausgefuehrt, Dauer 00:14:45).'

        Zusaetzlich werden die einzelnen Funde protokolliert. Spybot legt nach
        Scan und Bereinigung eine Bereinigungsdatei unter
        'ProgramData\Spybot - Search & Destroy\Cleaning' ab (bzw. einen
        Textbericht unter 'Logs'); daraus liest 'Get-SpybotScanReport'
        Produkt, Punkt, Art und Ergebnis und 'Write-SpybotScanReport'
        schreibt sie ins Log:

          'Funde: 7 (bereinigt 7, Fehler 0) - Quelle: Cleaning\261113-1010.xml'
          '  - 7-Zip: Folder history (Registrierungswert, bereinigt)'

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
        Zeitlimit fuer den Scan in Minuten (Standard 30). Gemessen wurden auf
        einem ueblichen System rund 15 Minuten; das Limit liegt darunter dem
        Watchdog des Schritts, damit der Abbruch sauber protokolliert wird.

    .PARAMETER CleanTimeoutMinutes
        Zeitlimit fuer die Bereinigung in Minuten (Standard 5).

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

        [double]$ScanTimeoutMinutes = 30,

        [double]$CleanTimeoutMinutes = 5,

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
Update-Spybot -SkipElevation$extraArguments -SignatureTimeoutMinutes $SignatureTimeoutMinutes -ScanTimeoutMinutes $ScanTimeoutMinutes -CleanTimeoutMinutes $CleanTimeoutMinutes -LogPath '$escapedLogPath'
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

        $scanCommandPath = [string]$installation.ScanCommand
        if ([string]::IsNullOrWhiteSpace($scanCommandPath) -or
            $null -eq (Get-Command -Name $scanCommandPath -ErrorAction SilentlyContinue)) {
            'SDScan.exe nicht gefunden - System-Scan uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message 'Spybot: SDScan.exe nicht gefunden, System-Scan uebersprungen.' -EventID 9651 -Type Warning
            $summary = "Spybot: $updateText, Scan uebersprungen (SDScan.exe fehlt)."
            $summary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Complete-MaintenanceStep -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
            return
        }

        # Der System-Scan laeuft ueber das Scanmodul (SDScan.exe), weil nur
        # dieses den konfigurierten System-Scan durchfuehrt. Der
        # Kommandozeilen-Scanner (SDScanCmd.exe) arbeitet mit einer eigenen
        # Dateiliste, ist in dieser Installation auf einen Bruchteil des
        # Umfangs beschraenkt und blieb mit '/fixall' unbeendet.
        $scanArguments = @('/scan', '/silent', '/taskbarhide', '/autoclose')
        if ($DeepScan) {
            $scanArguments += '/deepscan'
        }

        '--- SDScan.exe /scan /silent /taskbarhide /autoclose ---' |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $scanStarted = Get-Date
        $scanResult = Invoke-ExternalCommandWithTimeout -FilePath $installation.ScanCommand -ArgumentList $scanArguments -TimeoutMinutes $ScanTimeoutMinutes -StepName 'Spybot: Scan' -LogPath $LogPath

        if ($scanResult.Killed -or $scanResult.TimedOut) {
            throw "Spybot-Scan hat das Zeitlimit von $ScanTimeoutMinutes Minuten ueberschritten und wurde abgebrochen."
        }

        $scanExitCode = 0
        if ($null -ne $scanResult.ExitCode) {
            $scanExitCode = [int]$scanResult.ExitCode
        }
        if ($scanExitCode -ne 0) {
            throw "Spybot-Scan meldet Exit-Code $scanExitCode (Scan fehlgeschlagen)."
        }

        $scanDuration = [timespan]::FromSeconds(0)
        if ($null -ne $scanResult.ElapsedSeconds) {
            $scanDuration = [timespan]::FromSeconds([double]$scanResult.ElapsedSeconds)
        }
        ('System-Scan abgeschlossen (Dauer {0:hh\:mm\:ss}).' -f $scanDuration) |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        # Schritt 3: Funde loesen. Das Scanmodul bereinigt nicht selbst;
        # SDCleaner.exe uebernimmt die Funde des letzten Scans ('/autoclean').
        $cleaningText = 'Bereinigung uebersprungen'
        $cleanerCommandPath = [string]$installation.CleanerCommand
        if ([string]::IsNullOrWhiteSpace($cleanerCommandPath) -or
            $null -eq (Get-Command -Name $cleanerCommandPath -ErrorAction SilentlyContinue)) {
            $cleaningText = 'Bereinigung uebersprungen (SDCleaner.exe fehlt)'
            'SDCleaner.exe nicht gefunden - Funde bleiben bestehen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message 'Spybot: SDCleaner.exe nicht gefunden, Funde nicht geloest.' -EventID 9651 -Type Warning
        }
        else {
            '--- SDCleaner.exe /autoclean /silent /taskbarhide /autoclose ---' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            'Bereinigung aktiv: Spybot loest die Funde des Scans (/autoclean).' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            $cleanResult = Invoke-ExternalCommandWithTimeout -FilePath $installation.CleanerCommand -ArgumentList @('/autoclean', '/silent', '/taskbarhide', '/autoclose') -TimeoutMinutes $CleanTimeoutMinutes -StepName 'Spybot: Bereinigung' -LogPath $LogPath

            if ($cleanResult.Killed -or $cleanResult.TimedOut) {
                $cleaningText = 'Bereinigung abgebrochen (Zeitlimit)'
                Write-Warning 'Spybot: Bereinigung durch den Watchdog abgebrochen.'
                Write-MaintenanceEvent -Message "Spybot: Bereinigung nach $CleanTimeoutMinutes Minuten abgebrochen." -EventID 9651 -Type Warning
            }
            elseif ($null -eq $cleanResult.ExitCode -or $cleanResult.ExitCode -eq 0) {
                $cleaningText = 'Bereinigung ausgefuehrt'
            }
            else {
                $cleaningText = "Bereinigung fehlgeschlagen (Exit-Code $($cleanResult.ExitCode))"
                Write-MaintenanceEvent -Message "Spybot: Bereinigung meldet Exit-Code $($cleanResult.ExitCode)." -EventID 9651 -Type Warning
            }
        }

        # Funde einzeln ins Log: Spybot schreibt nach Scan und Bereinigung
        # eine Bereinigungsdatei bzw. einen Textbericht in sein Datenverzeichnis.
        $report = $null
        try {
            $report = Get-SpybotScanReport -Since $scanStarted -LogPath $LogPath
        }
        catch {
            "Spybot-Report nicht auswertbar: $($_.Exception.Message)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if ($null -ne $report) {
            Write-SpybotScanReport -Report $report -LogPath $LogPath
        }
        else {
            'Kein Spybot-Report gefunden - Anzahl der Funde nicht ermittelbar.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if ($null -ne $report) {
            $scanText = '{0} Funde, {1} bereinigt' -f $report.Found, $report.Cleaned
            if ($report.Errors -gt 0) { $scanText += ", $($report.Errors) Loesefehler" }
        }
        else {
            $scanText = 'Funde nicht ermittelbar'
        }

        $summary = "Spybot: $updateText, Scan: $scanText ($cleaningText, Dauer $('{0:hh\:mm\:ss}' -f $scanDuration))."
        $summary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if ($null -ne $report -and $report.Found -gt 0) {
            Write-MaintenanceEvent -Message "Spybot-Scan: $($report.Found) Funde, $($report.Cleaned) bereinigt." -EventID 9652 -Type Information
        }

        Complete-MaintenanceStep -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Spybot-Aktualisierung Fehler: $($_.Exception.Message)" -EventID 9650 -Type Error
        throw
    }
}

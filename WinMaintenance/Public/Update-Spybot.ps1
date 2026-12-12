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

        2. Mit -Scan: System-Scan und Bereinigung in einem Aufruf:
           'SDScan.exe /scan /autoclean /silent /taskbarhide /autoclose'
           (optional '/deepscan')

        '/autoclean' lautet in der Schalterliste von SDScan.exe "initiates
        automatic removal of results after scan": Der Scanner loest die Funde
        selbst und legt danach die Bereinigungsdatei unter
        'ProgramData\...\Cleaning' ab. Das ist der Aufruf, der auf dem
        Referenzsystem nachweislich bereinigt hat.

        SDCleaner.exe kennt keinen Dateiparameter. Seine Schalterliste nennt
        nur 'autoclean' ("cleans problems from last scan"), 'autoclose',
        'SDFiles' und 'forcereclean'. Ein Aufruf mit der Auftragsdatei von
        SDScanCmd.exe endete mehrfach nach rund zwei Sekunden mit Exit-Code 0,
        ohne einen Fund zu loesen; 'SDCleaner.exe /autoclean' allein blieb
        ebenso wirkungslos (0,7 Sekunden, keine Datei). SDScanCmd.exe und die
        Auftragsdatei werden deshalb nicht mehr verwendet.

        Abschlusszeilen im Log, zum Beispiel:

          'Spybot: Signaturen aktualisiert, kein System-Scan (Unteroption aus).'
          'Spybot: Signaturen aktualisiert, Scan: 7 Funde, 7 bereinigt
           (Bereinigung ausgefuehrt, Dauer 00:15:21).'
          'Spybot: Signaturen aktualisiert, Scan: 0 Funde, 0 bereinigt
           (keine Funde zu loesen, Dauer 00:14:45).'

        Die Bereinigung wird nicht am Exit-Code festgemacht - SDScan.exe
        meldet auch dann 0, wenn nichts geloest wurde. Beleg ist allein eine
        neue Bereinigungsdatei aus diesem Lauf; fehlt sie bei vorhandenen
        Funden, steht im Log 'Bereinigung ohne Wirkung' und es wird eine
        Warnung des Schritts 19 geschrieben.

        Zusaetzlich werden die einzelnen Funde protokolliert. Spybot legt nach
        Scan und Bereinigung eine Bereinigungsdatei unter
        'ProgramData\Spybot - Search & Destroy\Cleaning' ab (bzw. einen
        Textbericht unter 'Logs'); daraus liest 'Get-SpybotScanReport'
        Produkt, Punkt, Art und Ergebnis und 'Write-SpybotScanReport'
        schreibt sie ins Log:

          'Funde: 7 (bereinigt 7, Fehler 0) - Quelle: Cleaning\261113-1010.xml'
          '  - 7-Zip: Folder history (Registrierungswert, bereinigt)'

        Das Signatur-/Programmupdate laeuft ueber den Spybot-Dienst und
        funktioniert auch ohne Administratorrechte. Nur der optionale
        System-Scan mit Bereinigung (-Scan) benoetigt erhoehte Rechte; laeuft
        der Aufrufer dann nicht erhoeht, wird der Ablauf ueber
        'Invoke-ElevatedCommand' in einem erhoehten Prozess ausgefuehrt (eine
        UAC-Abfrage).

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

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei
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
        Fehler werden mit der Fehler-EventID des Schritts 19 protokolliert; uebersprungene Anteile
        (kein Spybot, fehlendes Signaturupdate) als Warnung, Funde als Info.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [switch]$Scan,

        [switch]$DeepScan,

        [switch]$SkipSignatureUpdate,

        [double]$SignatureTimeoutMinutes = 10,

        [double]$ScanTimeoutMinutes = 30,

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
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 20 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    if (-not $PSCmdlet.ShouldProcess('Spybot - Search & Destroy', 'Signaturen und Programm aktualisieren, optional System-Scan mit Bereinigung')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    # Nur der System-Scan mit Bereinigung braucht erhoehte Rechte; das
    # Signatur-/Programmupdate laeuft ueber den Spybot-Dienst und funktioniert
    # auch im Benutzerkontext.
    if ($Scan -and -not $SkipElevation -and -not (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        $tempDirectory = Join-Path $env:TEMP ('WinMaintenance_Spybot_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'update-spybot.ps1'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path

        $childParameters = @{
            SkipElevation = $true
            SignatureTimeoutMinutes = $SignatureTimeoutMinutes
            ScanTimeoutMinutes = $ScanTimeoutMinutes
            LogPath = $LogPath
        }
        if ($Scan) {
            $childParameters.Scan = $true
        }
        if ($DeepScan) {
            $childParameters.DeepScan = $true
        }
        if ($SkipSignatureUpdate) {
            $childParameters.SkipSignatureUpdate = $true
        }

        $childText = Get-MaintenanceChildScriptText -ManifestPath $moduleManifest -CommandName 'Update-Spybot' -Parameters $childParameters -LogPath $LogPath
        [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

        try {
            $logOffsetBefore = 0
            if (Test-Path -LiteralPath $LogPath) {
                $logOffsetBefore = [IO.File]::ReadAllText($LogPath).Length
            }

            $preferredPowerShell = Get-PreferredPowerShellExecutable
            if ($null -ne $preferredPowerShell) {
                $powerShellPath = $preferredPowerShell.Path
            }
            else {
                $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
            }

            $exitCode = Invoke-ElevatedCommand -FilePath $powerShellPath -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $childScript) -LogFile $LogPath -WorkingDirectory $env:USERPROFILE
            if ($exitCode -ne 0) {
                $appendedText = (Read-SteamLogDelta -Path $LogPath -Offset $logOffsetBefore).Text
                throw (New-MaintenanceContextFailureException -FunctionName 'Spybot-Aktualisierung' -ExitCode $exitCode -Text $appendedText)
            }
        }
        finally {
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    $scanProgressWatch = $null
    try {
        $stopwatch = Start-MaintenanceStep -StepId 20 -Name $stepName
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
        $signatureProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
        Write-MaintenanceLogSection -Name 'Spybot: Signaturupdate' -LogPath $LogPath | Out-Null
        if ($SkipSignatureUpdate) {
            'Signaturupdate per Schalter uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name 'Spybot: Signaturupdate' -Status 'uebersprungen' -Reason 'Per Schalter uebersprungen.' -ElapsedSeconds $signatureProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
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
                Write-MaintenanceEvent -Message "Spybot: Signaturupdate meldet Exit-Code $($updateResult.ExitCode)." -EventID (Get-MaintenanceStepEventId -StepId 20 -Kind Warning) -Type Warning
            }
            "$updateText." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $signatureStatus = 'erledigt'
            if ($updateText -like '*abgebrochen*') { $signatureStatus = 'abgebrochen' }
            elseif ($updateText -like '*fehlgeschlagen*') { $signatureStatus = 'gescheitert' }
            if ($signatureStatus -eq 'erledigt') {
                Write-MaintenanceStepOutcome -Name 'Spybot: Signaturupdate' -Status $signatureStatus -ElapsedSeconds $signatureProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
            }
            else {
                Write-MaintenanceStepOutcome -Name 'Spybot: Signaturupdate' -Status $signatureStatus -Reason $updateText -ElapsedSeconds $signatureProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
            }
        }

        if ($Scan -and (Test-MaintenanceAbortRequested)) {
            $summary = "Spybot: $updateText, System-Scan wegen Benutzerabbruch uebersprungen."
            $summary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name 'Spybot: Scan' -Status 'uebersprungen' -Reason 'Benutzerabbruch.' -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Benutzerabbruch: System-Scan uebersprungen.' -LogPath $LogPath
            return
        }

        # Schritt 2: optionaler System-Scan mit Bereinigung.
        if (-not $Scan) {
            $summary = "Spybot: $updateText, kein System-Scan (Unteroption aus)."
            $summary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name 'Spybot: Scan' -Status 'uebersprungen' -Reason 'Unteroption aus.' -LogPath $LogPath | Out-Null
            Complete-MaintenanceStep -StepId 20 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
            return
        }

        $scanCommandPath = [string]$installation.ScanCommand
        if ([string]::IsNullOrWhiteSpace($scanCommandPath) -or
            $null -eq (Get-Command -Name $scanCommandPath -ErrorAction SilentlyContinue)) {
            'SDScan.exe nicht gefunden - System-Scan uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message 'Spybot: SDScan.exe nicht gefunden, System-Scan uebersprungen.' -EventID (Get-MaintenanceStepEventId -StepId 20 -Kind Warning) -Type Warning
            $summary = "Spybot: $updateText, Scan uebersprungen (SDScan.exe fehlt)."
            $summary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name 'Spybot: Scan' -Status 'uebersprungen' -Reason 'SDScan.exe nicht gefunden.' -LogPath $LogPath | Out-Null
            Complete-MaintenanceStep -StepId 20 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
            return
        }

        # Der vollstaendige System-Scan laeuft ueber das Scanmodul
        # (SDScan.exe). '/autoclean' laesst es die Funde nach dem Scan selbst
        # loesen; nur dieser Aufruf hat auf dem Referenzsystem bereinigt.
        $scanArguments = @('/scan')
        if ($DeepScan) {
            $scanArguments += '/deepscan'
        }
        $scanArguments += @('/autoclean', '/silent', '/taskbarhide', '/autoclose')

        '--- SDScan.exe {0} ---' -f ($scanArguments -join ' ') |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $scanStarted = Get-Date
        $scanProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
        Write-MaintenanceLogSection -Name 'Spybot: Scan' -LogPath $LogPath | Out-Null
        # Eigene (versteckte) Konsole: Mit umgeleiteter Standardausgabe blieb
        # 'SDScan.exe /scan /autoclean' ohne jedes Ergebnis haengen (gemessen
        # ueber 30 Minuten, keine Datei). Mit eigenem Fenster lief derselbe
        # Aufruf in 15 Minuten durch und bereinigte.
        $scanResult = Invoke-ExternalCommandWithTimeout -FilePath $installation.ScanCommand -ArgumentList $scanArguments -TimeoutMinutes $ScanTimeoutMinutes -StepName 'Spybot: Scan' -LogPath $LogPath -DirectOutput

        if ($scanResult.Killed -or $scanResult.TimedOut) {
            throw (New-MaintenanceFailureException -Message "Spybot-Scan hat das Zeitlimit von $ScanTimeoutMinutes Minuten ueberschritten und wurde abgebrochen." -Part @('Signaturupdate', 'Scan') -FailedPart @('Scan'))
        }

        $scanExitCode = 0
        if ($null -ne $scanResult.ExitCode) {
            $scanExitCode = [int]$scanResult.ExitCode
        }

        $scanDuration = [timespan]::FromSeconds(0)
        if ($null -ne $scanResult.ElapsedSeconds) {
            $scanDuration = [timespan]::FromSeconds([double]$scanResult.ElapsedSeconds)
        }
        ('System-Scan abgeschlossen (Dauer {0:hh\:mm\:ss}).' -f $scanDuration) |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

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

        # Wirkungskontrolle: SDScan.exe meldet auch dann Exit-Code 0, wenn
        # nichts geloest wurde - und auf dieser Version stuertzt es nach der
        # Bereinigung in 'BrowsAlyzer3Lib.dll' ab (0xc0000005, Delphi-Dialog
        # 'Runtime error 203'), ohne dass die Bereinigung verloren geht. Beleg
        # fuer eine Bereinigung ist allein die neue Bereinigungsdatei aus
        # diesem Lauf (Reportart 'cleaning').
        $cleaningProven = ($null -ne $report -and $report.Kind -eq 'cleaning')

        if ($scanExitCode -notin @(0, 2, 4, 6)) {
            if ($cleaningProven) {
                "SDScan.exe meldet Exit-Code $scanExitCode, die Bereinigung ist aber belegt (Bereinigungsdatei vorhanden)." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceEvent -Message "Spybot: SDScan.exe meldet Exit-Code $scanExitCode nach belegter Bereinigung." -EventID (Get-MaintenanceStepEventId -StepId 20 -Kind Warning) -Type Warning
            }
            else {
                throw (New-MaintenanceFailureException -Message "Spybot-Scan meldet Exit-Code $scanExitCode (Scan fehlgeschlagen)." -Part @('Signaturupdate', 'Scan') -FailedPart @('Scan'))
            }
        }

        $cleaningText = 'Bereinigung ohne Wirkung'
        if ($null -eq $report) {
            $cleaningText = 'Bereinigung nicht nachweisbar'
        }
        elseif ($cleaningProven) {
            $cleaningText = 'Bereinigung ausgefuehrt'
        }
        elseif ($report.Found -eq 0) {
            $cleaningText = 'keine Funde zu loesen'
        }
        else {
            'Bereinigung ohne Wirkung: keine neue Bereinigungsdatei unter Cleaning.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message "Spybot: $($report.Found) Funde, aber keine Bereinigung nachgewiesen." -EventID (Get-MaintenanceStepEventId -StepId 20 -Kind Warning) -Type Warning
        }

        $summary = "Spybot: $updateText, Scan: $scanText ($cleaningText, Dauer $('{0:hh\:mm\:ss}' -f $scanDuration))."
        $summary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'Spybot: Scan' -Status 'erledigt' -ElapsedSeconds $scanProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null

        if ($null -ne $report -and $report.Found -gt 0) {
            Write-MaintenanceEvent -Message "Spybot-Scan: $($report.Found) Funde, $($report.Cleaned) bereinigt." -EventID (Get-MaintenanceStepEventId -StepId 20 -Kind Info) -Type Information
        }

        Complete-MaintenanceStep -StepId 20 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        if ($null -ne $scanProgressWatch) {
            Write-MaintenanceStepOutcome -Name 'Spybot: Scan' -Status 'gescheitert' -Reason $_.Exception.Message -ElapsedSeconds $scanProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        }
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Spybot-Aktualisierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 20 -Kind Error) -Type Error
        throw
    }
}

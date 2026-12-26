function Update-GameLauncher {
    <#
    .SYNOPSIS
        Aktualisiert die Spiel-Launcher und ihre installierten Spiele.

    .DESCRIPTION
        Fasst den Wartungsschritt 'Spiele aktualisieren' zusammen. Die
        Anbieter laufen in dieser Reihenfolge:

          1. Steam (Client und ausstehende Spiel-Downloads)
          2. Ubisoft Connect (Launcher und Spiele)
          3. Epic Games Launcher (Launcher, Engines und Apps)
          4. Knossos.NET (Launcher, Kampagnen und FSO-Engine)
          5. Meta Horizon Link (Client, Kern und Spielebibliothek)
          6. SideQuest (offizielles GitHub-Release)
          7. Rai Pal (Programm und Spielescan)

        Die Reihenfolge ist bewusst gewaehlt: Rai Pal scannt zuletzt und sieht
        damit die von Steam, Ubisoft, Epic und Meta Horizon Link
        aktualisierten Staende. Jeder Anbieter wird einzeln behandelt; ein
        Fehler bei einem Anbieter verhindert die uebrigen nicht. Am Ende
        schlaegt der Schritt fehl, wenn mindestens ein Anbieter einen Fehler
        gemeldet hat.

        Der Exit-Code des Kindprozesses ist eine Anbieter-Bitmaske:
        1 = Steam, 2 = Ubisoft Connect, 4 = Epic Games Launcher,
        8 = Knossos.NET, 16 = Meta Horizon Link, 32 = Rai Pal, 64 = SideQuest.
        Mehrere Fehler werden bitorientiert zusammengefasst (z. B. 5 = Steam
        und Epic). Das Gesamtskript zeigt die Meldung in der Konsole.

        Laufende Launcher oder Spiele werden nicht beendet; der jeweilige
        Anbieter gilt dann als uebersprungen.

        Im erhoehten Wartungslauf wechselt der Schritt in den Benutzerkontext.
        Ein verfuegbares Rai-Pal-Update installiert vorher der erhoehte
        Elternprozess, damit das Setup unter 'Program Files' ohne
        UAC-Abfrage auskommt. Im eingeschraenkten Benutzermodus
        ('-RestrictedMode') wird ein Rai-Pal-Programm-Update, das
        Administratorrechte verlangt, ohne Download mit Warnung
        uebersprungen; Datenabfrage und Spielescan laufen weiter.

    .PARAMETER TimeoutMinutes
        Gesamtzeit des Schritts in Minuten (Standard 29). Daraus werden die
        Zeitanteile der Anbieter abgeleitet. Der Wert 0 bedeutet: keine
        Vorgabe, es gilt der Standard von 29 Minuten. Bei einem direkten
        Aufruf ohne Zeitvorgabe wird das Budget an reale Steam-Restdownloads
        angepasst.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei
        verwendet.

    .PARAMETER SkipContextSwitch
        Intern: verhindert einen erneuten Wechsel in den Benutzerkontext.

    .PARAMETER SuppressElevationPrompt
        Intern: reicht an Rai Pal weiter, dass keine UAC-Abfrage erscheinen
        darf. Der erhoehte Elternprozess installiert das Rai-Pal-Update
        vorab; im Benutzerkontext noetige Erhoehungen gelten dann als
        Fehler statt als Rueckfrage.

    .PARAMETER RestrictedMode
        Intern: eingeschraenkter Benutzermodus ohne UAC. Ein Rai-Pal-Update,
        das Administratorrechte verlangt, wird ohne Download und Installation
        mit Warnung uebersprungen; Datenabfrage und Spielescan laufen weiter.

    .EXAMPLE
        Update-GameLauncher

    .EXAMPLE
        Update-GameLauncher -TimeoutMinutes 60 -Verbose
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [int]$TimeoutMinutes = 29,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipContextSwitch,

        [switch]$SuppressElevationPrompt,

        [switch]$RestrictedMode,

        [switch]$SkipSteam,

        [switch]$SkipUbisoft,

        [switch]$SkipEpic,

        [switch]$SkipKnossos,

        [switch]$SkipMetaHorizon,

        [switch]$SkipSideQuest,

        [switch]$SkipRaiPal
    )

    $stepName = 'Spiele aktualisieren'
    $effectiveTimeout = if ($TimeoutMinutes -gt 0) { $TimeoutMinutes } else { 29 }
    if (-not $PSBoundParameters.ContainsKey('TimeoutMinutes') -or $TimeoutMinutes -le 0) {
        $adaptiveBudget = Get-GameLauncherAdaptiveTimeout -TimeoutMinutes $effectiveTimeout
        $effectiveTimeout = [int]$adaptiveBudget.EffectiveTimeoutMinutes
    }
    $plan = Get-GameLauncherTimeoutPlan -TimeoutMinutes $effectiveTimeout

    if (-not $PSCmdlet.ShouldProcess('Spiel-Launcher', 'aktualisieren (Steam, Ubisoft, Epic, Knossos.NET, Meta Horizon Link, SideQuest, Rai Pal)')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        Write-MaintenanceEvent -Message 'Spiele aktualisieren abgebrochen (ShouldProcess/WhatIf).' -EventID (Get-MaintenanceStepEventId -StepId 8 -Kind Skipped) -Type Warning
        return
    }

    if (-not $SkipContextSwitch -and (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        # Spiel-Launcher gehoeren in den Benutzerkontext. Ein erhoeht
        # gestarteter Epic- oder Ubisoft-Client wuerde Dateien als
        # Administrator anlegen und Spiele spaeter erhoeht starten.
        #
        # Rai Pal liegt im Referenzsystem unter 'Program Files'. Damit im
        # Benutzerkontext keine UAC-Abfrage erscheint, installiert der
        # erhoehte Elternprozess ein verfuegbares Update hier vorab.
        $raiPalInstallation = Get-RaiPalInstallation
        $raiPalUnderProgramFiles = $false
        if ($null -ne $raiPalInstallation) {
            $raiPalUnderProgramFiles = Test-IsUnderProgramFilesRoot -Path $raiPalInstallation.InstallPath
        }
        if ($raiPalUnderProgramFiles -and -not $SkipRaiPal) {
            Write-MaintenanceLogSection -Name 'Rai Pal (Update vorab)' -LogPath $LogPath | Out-Null
            $raiPalRunning = @(Get-Process -Name 'Rai-Pal', 'RaiPal' -ErrorAction SilentlyContinue)
            if ($raiPalRunning.Count -gt 0) {
                'Rai Pal: laeuft bereits, Update vorab entfaellt.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            else {
                try {
                    $preinstall = Update-RaiPalInstallation -Installation $raiPalInstallation -LogPath $LogPath
                    switch ($preinstall.Status) {
                        'aktuell' {
                            'Rai Pal: bereits aktuell, keine Installation noetig.' |
                                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        }
                        'aktualisiert' {
                            "Rai Pal: auf $($preinstall.Version) aktualisiert (erhoeht, ohne UAC-Abfrage)." |
                                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        }
                        'offline' {
                            'Rai Pal: Release-Abfrage nicht moeglich (offline), Update vorab entfaellt.' |
                                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        }
                        default {
                            "Rai Pal: Update vorab: $($preinstall.Status) - $($preinstall.Message)" |
                                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        }
                    }
                }
                catch {
                    Write-MaintenanceEvent -Message "Rai-Pal-Update vorab fehlgeschlagen: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 8 -Kind Error) -Type Error
                    Write-Warning "Rai-Pal-Update vorab fehlgeschlagen: $($_.Exception.Message)"
                }
            }
        }

        $tempDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_Games_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'update-games.ps1'
        $childLog = Join-Path $tempDirectory 'child.log'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path

        $childParameters = @{
            SkipContextSwitch = $true
            SuppressElevationPrompt = $true
            TimeoutMinutes = $effectiveTimeout
            LogPath = $LogPath
        }
        if ($SkipSteam) { $childParameters.SkipSteam = $true }
        if ($SkipUbisoft) { $childParameters.SkipUbisoft = $true }
        if ($SkipEpic) { $childParameters.SkipEpic = $true }
        if ($SkipKnossos) { $childParameters.SkipKnossos = $true }
        if ($SkipMetaHorizon) { $childParameters.SkipMetaHorizon = $true }
        if ($SkipSideQuest) { $childParameters.SkipSideQuest = $true }
        if ($SkipRaiPal) { $childParameters.SkipRaiPal = $true }

        $childText = Get-MaintenanceChildScriptText -ManifestPath $moduleManifest -CommandName 'Update-GameLauncher' -Parameters $childParameters -LogPath $LogPath
        [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

        try {
            $exitCode = Invoke-UnelevatedScript -ScriptPath $childScript -LogFile $childLog -TimeoutMinutes $effectiveTimeout
            if ($exitCode -ne 0) {
                throw (New-MaintenanceContextFailureException -FunctionName 'Spiele-Aktualisierung' -ExitCode $exitCode -ChildLog $childLog)
            }
        }
        finally {
            if (Test-Path -LiteralPath $childLog) {
                Save-MaintenanceDiagnosticCapture -SourcePath $childLog -Label 'spiele-kind'
            }
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    $stopwatch = Start-MaintenanceStep -StepId 8 -Name $stepName
    Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

    $failures = @()

    try {
        "Reihenfolge: Steam, Ubisoft Connect, Epic Games Launcher, Knossos.NET, Meta Horizon Link, SideQuest, Rai Pal." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Zeitanteile: Steam $($plan.Steam) min, Ubisoft/Epic/Knossos/Meta Horizon/SideQuest/Rai Pal je $($plan.Auxiliary) min, Reserve $($plan.Reserved) min." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if (Test-MaintenanceAbortRequested) {
            'Spiele: restliche Anbieter wegen Benutzerabbruch uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Benutzerabbruch: restliche Anbieter uebersprungen.' -LogPath $LogPath
            return
        }

        if (-not $SkipSteam) {
            try {
                Update-SteamClient -TimeoutMinutes $plan.Steam -LogPath $LogPath
                'Steam: abgearbeitet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            catch {
                $failures += 'Steam'
                "Steam fehlgeschlagen: $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }
        else {
            'Steam: abgewaehlt (Detaileinstellungen).' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if (Test-MaintenanceAbortRequested) {
            'Spiele: restliche Anbieter wegen Benutzerabbruch uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Benutzerabbruch: restliche Anbieter uebersprungen.' -LogPath $LogPath
            return
        }

        if (-not $SkipUbisoft) {
            try {
                Invoke-UbisoftConnectUpdate -TimeoutMinutes $plan.Auxiliary -LogPath $LogPath
                'Ubisoft Connect: abgearbeitet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            catch {
                $failures += 'Ubisoft Connect'
                "Ubisoft Connect fehlgeschlagen: $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }
        else {
            'Ubisoft Connect: abgewaehlt (Detaileinstellungen).' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if (Test-MaintenanceAbortRequested) {
            'Spiele: restliche Anbieter wegen Benutzerabbruch uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Benutzerabbruch: restliche Anbieter uebersprungen.' -LogPath $LogPath
            return
        }

        if (-not $SkipEpic) {
            try {
                Invoke-EpicGamesLauncherUpdate -TimeoutMinutes $plan.Auxiliary -LogPath $LogPath
                'Epic Games Launcher: abgearbeitet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            catch {
                $failures += 'Epic Games Launcher'
                "Epic Games Launcher fehlgeschlagen: $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }
        else {
            'Epic Games Launcher: abgewaehlt (Detaileinstellungen).' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if (Test-MaintenanceAbortRequested) {
            'Spiele: restliche Anbieter wegen Benutzerabbruch uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Benutzerabbruch: restliche Anbieter uebersprungen.' -LogPath $LogPath
            return
        }

        if (-not $SkipKnossos) {
            try {
                Invoke-KnossosUpdate -TimeoutMinutes $plan.Auxiliary -LogPath $LogPath
                'Knossos.NET: abgearbeitet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            catch {
                $failures += 'Knossos.NET'
                "Knossos.NET fehlgeschlagen: $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }
        else {
            'Knossos.NET: abgewaehlt (Detaileinstellungen).' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if (Test-MaintenanceAbortRequested) {
            'Spiele: restliche Anbieter wegen Benutzerabbruch uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Benutzerabbruch: restliche Anbieter uebersprungen.' -LogPath $LogPath
            return
        }

        if (-not $SkipMetaHorizon) {
            try {
                Invoke-MetaHorizonUpdate -TimeoutMinutes $plan.Auxiliary -LogPath $LogPath
                'Meta Horizon Link: abgearbeitet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            catch {
                $failures += 'Meta Horizon Link'
                "Meta Horizon Link fehlgeschlagen: $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }
        else {
            'Meta Horizon Link: abgewaehlt (Detaileinstellungen).' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if (Test-MaintenanceAbortRequested) {
            'Spiele: restliche Anbieter wegen Benutzerabbruch uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Benutzerabbruch: restliche Anbieter uebersprungen.' -LogPath $LogPath
            return
        }

        if (Test-MaintenanceAbortRequested) {
            'Spiele: restliche Anbieter wegen Benutzerabbruch uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Benutzerabbruch: restliche Anbieter uebersprungen.' -LogPath $LogPath
            return
        }

        if (-not $SkipSideQuest) {
            try {
                $sideQuestResult = Update-SideQuest -LogPath $LogPath
                "SideQuest: $($sideQuestResult.Status) - $($sideQuestResult.Reason)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            catch {
                $failures += 'SideQuest'
                "SideQuest fehlgeschlagen: $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }
        else {
            'SideQuest: abgewaehlt (Detaileinstellungen).' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if (-not $SkipRaiPal) {
            try {
                Invoke-RaiPalUpdate -TimeoutMinutes $plan.Auxiliary -SuppressElevationPrompt:($SuppressElevationPrompt -or $RestrictedMode) -RestrictedMode:$RestrictedMode -LogPath $LogPath
                'Rai Pal: abgearbeitet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            catch {
                $failures += 'Rai Pal'
                "Rai Pal fehlgeschlagen: $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }
        else {
            'Rai Pal: abgewaehlt (Detaileinstellungen).' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        "Spiele: Steam, Ubisoft Connect, Epic Games Launcher, Knossos.NET, Meta Horizon Link, SideQuest und Rai Pal abgearbeitet; $($failures.Count) fehlgeschlagen." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if ($failures.Count -gt 0) {
            # Teil-Codes: 1 Steam, 2 Ubisoft Connect, 4 Epic, 8 Knossos.NET,
            # 16 Meta Horizon Link, 32 Rai Pal, 64 SideQuest.
            throw (New-MaintenanceFailureException -Message "Spiele-Aktualisierung fuer folgende Anbieter fehlgeschlagen: $($failures -join ', ')" -Part @('Steam', 'Ubisoft Connect', 'Epic Games Launcher', 'Knossos.NET', 'Meta Horizon Link', 'Rai Pal', 'SideQuest') -FailedPart $failures)
        }

        Complete-MaintenanceStep -StepId 8 -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Spiele-Aktualisierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 8 -Kind Error) -Type Error
        throw
    }
}

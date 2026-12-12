function Update-StoreApplication {
    <#
    .SYNOPSIS
        Prueft und aktualisiert Microsoft-Store-Anwendungen mit der Store-CLI.

    .DESCRIPTION
        Nutzt die mit neueren Microsoft-Store-Versionen gelieferte store.exe
        im Benutzerkontext. Vor der Suche wird der Store-Scan-Task
        ScanForUpdatesAsUser best-effort gestartet, damit die CLI nicht auf
        einem veralteten Cache arbeitet. 'store updates' sucht ohne Namensfilter
        nach Updates, 'store updates --apply' installiert gefundene Updates.
        Zusaetzlich wird fuer aeltere CLI-Versionen eine 'y'-Zeile geschrieben;
        danach wird stdin geschlossen. Die aktuelle CLI fragt im
        nicht-interaktiven Betrieb nicht nach, sondern meldet
        'Failed to read input in non-interactive mode.'; diese Rueckfragezeilen
        werden aus dem Log entfernt (siehe Remove-StoreCliInteractivePrompt).
        Das Installationslimit betraegt 120 Sekunden
        plus 180 Sekunden je installierbarem Update (maximal 1000).
        Nach 'store updates --apply' wartet die Nachkontrolle bis zu
        CompletionTimeoutSeconds auf den Abschluss der asynchronen
        Appx-Installation; erst danach wird das Ergebnis bewertet. Ein
        Store-Neustart (0xC000013A) wird bis zu dreimal wiederholt.

        Die Kopfzeile "Updates available (N found)" zaehlt auch externe
        Anwendungen (z. B. winget-Apps), die die Store-CLI erkennbar nicht
        selbst installiert ("External application updates ... must be
        updated manually"). Installiert wird nur der Store-managed-Anteil
        aus dem Installationshinweis; verbleibende externe Updates werden
        mit Warnung des Schritts 20 gemeldet und muessen manuell aktualisiert werden.

        Anders als die winget-msstore-Quelle umfasst die Store-CLI auch
        paketierte Store-Apps. Fehlt sie, wird mit Warnung des Schritts 20 uebersprungen;
        es gibt keinen stillen Rueckfall auf die eingeschraenkte winget-Suche.
        Eine abschliessende Suche und Appx-Versionsvergleiche unterscheiden
        'keine Updates', nachgewiesene Aktualisierungen und unbestaetigte
        Ergebnisse. Angebote der Nachkontrolle, deren Version gleich oder
        aelter als die installierte ist, gelten als veralteter Cache der
        Store-CLI (Warnung des Schritts 20 statt Fehler). Nichtnull-Exit-Codes sind
        Fehler (Fehler-EventID des Schritts 20).

    .PARAMETER LogPath
        Optionaler vollstaendiger Pfad der Logdatei. Ohne Angabe wird die
        Logdatei des Moduls verwendet.

    .EXAMPLE
        Update-StoreApplication

    .EXAMPLE
        Update-StoreApplication -LogPath "$env:USERPROFILE\WinMaintenance_2026-11-09.log"
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogPath = $script:MaintenanceLogFile,

        # Optionale Datei fuer das dynamische aeussere Watchdog-Budget.
        # Der Kindprozess schreibt dort genau einmal die Anzahl gefundener Updates.
        [string]$WatchdogStatusPath = '',

        # Wartezeit fuer asynchrone Appx-Installationen nach --apply.
        [ValidateRange(0, 1800)]
        [int]$CompletionTimeoutSeconds = 300,

        [ValidateRange(0, 60)]
        [int]$PollIntervalSeconds = 15,

        # Obergrenze fuer Nachkontrollen (0 = nur durch die Wartezeit begrenzt).
        [ValidateRange(0, 100)]
        [int]$MaxCompletionChecks = 0
    )

    $storeProgressName = 'Store-Suche'
    $storeProgressWatch = $null
    $storeProgressFinish = {
        param([string]$Status, [string]$Reason = '')
        if ($null -eq $storeProgressWatch) { return }
        if ([string]::IsNullOrWhiteSpace($Reason)) {
            Write-MaintenanceStepOutcome -Name $storeProgressName -Status $Status -ElapsedSeconds $storeProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        }
        else {
            Write-MaintenanceStepOutcome -Name $storeProgressName -Status $Status -Reason $Reason -ElapsedSeconds $storeProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
        }
    }

    try {
        $currentPart = 'Store-Suche'
        $stopwatch = Start-MaintenanceStep -StepId 21 -Name 'Microsoft Store Updates'
        Write-MaintenanceLogSection -Name 'Microsoft Store Updates' -LogPath $LogPath | Out-Null

        if (-not $PSCmdlet.ShouldProcess('Microsoft Store', 'Alle vom Store angebotenen App-Updates pruefen und installieren')) {
            Complete-MaintenanceStep -StepId 21 -Name 'Microsoft Store Updates' -Stopwatch $stopwatch -LogPath $LogPath -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
            return
        }

        $storeCommand = Get-Command -Name 'store.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $storeCommand) {
            $reason = 'Store-CLI (store.exe) nicht verfuegbar. Store-App manuell aktualisieren/pruefen; winget deckt nicht alle Store-Apps ab.'
            Write-MaintenanceEvent -Message $reason -EventID (Get-MaintenanceStepEventId -StepId 21 -Kind Warning) -Type Warning
            Write-Warning $reason
            Complete-MaintenanceStep -StepId 21 -Name 'Microsoft Store Updates' -Stopwatch $stopwatch -LogPath $LogPath -Status 'uebersprungen' -Reason $reason
            return
        }

        $storePath = if ($storeCommand.CommandType -eq 'Application') { $storeCommand.Source } else { $storeCommand.Name }

        $storeProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
        Write-MaintenanceLogSection -Name 'Store-Suche' -LogPath $LogPath | Out-Null

        # Versionen des aktuellen Benutzers, nicht die anderer Windows-Konten.
        $before = @{}
        foreach ($package in @(Get-AppxPackage -ErrorAction Stop)) {
            $before[$package.PackageFamilyName] = [version]$package.Version
        }
        "Backend: Store-CLI ($($storePath)); Appx-Paketfamilien vor Suche: $($before.Count)." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        # Textauswertung ist bewusst konservativ: Unbekannte/anders lokalisierte
        # Antworten werden nie als Nachweis 'alle Apps aktuell' gewertet.
        $noUpdatesPattern = '(?im)^\s*(?:No updates (?:were )?found[.!]?|Keine (?:Updates|Aktualisierungen)(?: gefunden| verfuegbar| verfügbar)[.!]?)\s*$'
        $ansiPattern = "$([char]27)\[[0-?]*[ -/]*[@-~]"
        # Die Store-CLI fragt nach dem Auflisten interaktiv nach einer
        # Installation. Ohne Konsole kann sie das nicht und meldet das auf
        # stdout; die Rueckfragezeilen werden aus dem Log entfernt und einmal
        # durch einen Hinweis ersetzt.
        $interactiveNoticeMessage = 'Hinweis: Die Store-CLI kann im nicht-interaktiven Betrieb nicht nach einer Installation fragen; die Liste ist vollstaendig (Exit-Code 0).'
        $interactiveNoticeLogged = $false
        # Best-Effort: Store-Katalog vor der Abfrage aktualisieren (Scan-Task
        # starten und Cache-Wartezeit abwarten, siehe Invoke-StoreScanTask).
        Invoke-StoreScanTask -LogPath $LogPath

        '--- store updates (Suche ohne Filter) ---' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        $scan = Invoke-StoreCliCommand -FilePath $storePath -ArgumentList @('updates') -TimeoutSeconds 60
        (Remove-StoreCliInteractivePrompt -Output $scan.Output) | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        if ($scan.Output -match 'Failed to read input in non-interactive mode') {
            $interactiveNoticeMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $interactiveNoticeLogged = $true
        }
        "Store-Suche Exit-Code: $($scan.ExitCode)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        if ($scan.ExitCode -ne 0) {
            throw "Store-Update-Suche fehlgeschlagen (Exit-Code $($scan.ExitCode))."
        }
        if (($scan.Output -replace $ansiPattern, '') -match $noUpdatesPattern) {
            # Keine Updates ist ein erfolgreicher Abschluss - wie bei Windows
            # Update - und kein Ueberspringen: Der Schritt hat geprueft und
            # nichts zu installieren gefunden.
            $reason = 'Store-CLI meldet keine verfuegbaren Updates. 0 Aktualisierungen durchgefuehrt.'
            $reason | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            & $storeProgressFinish 'erledigt'
            $storeProgressWatch = $null
            Complete-MaintenanceStep -StepId 21 -Name 'Microsoft Store Updates' -Stopwatch $stopwatch -LogPath $LogPath
            return
        }
        if ([string]::IsNullOrWhiteSpace($scan.Output)) {
            throw 'Store-Update-Suche lieferte keine auswertbare Antwort.'
        }

        # Die Anzahl wird ausschliesslich aus der Suchausgabe gelesen. Tabellenzeilen
        # oder allgemeine Texte sind kein Nachweis fuer zu installierende Updates.
        $pendingUpdates = Get-StoreUpdateCount -Output $scan.Output
        "Store-Updates: gesamt $($pendingUpdates.TotalCount); ueber die CLI installierbar (Store-managed): $($pendingUpdates.InstallableCount)." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if ($pendingUpdates.InstallableCount -lt 1) {
            # "External application updates": installiert die Store-CLI erkennbar nicht.
            $reason = ('Store-CLI meldet {0} Updates, aber keinen installierbaren Store-Anteil. Externe Anwendungen muessen manuell aktualisiert werden.' -f $pendingUpdates.TotalCount)
            Write-MaintenanceEvent -Message $reason -EventID (Get-MaintenanceStepEventId -StepId 21 -Kind Warning) -Type Warning
            Write-Warning $reason
            & $storeProgressFinish 'uebersprungen' -Reason $reason
            $storeProgressWatch = $null
            Complete-MaintenanceStep -StepId 21 -Name 'Microsoft Store Updates' -Stopwatch $stopwatch -LogPath $LogPath -Status 'uebersprungen' -Reason $reason
            return
        }

        $installationTimeoutSeconds = 120 + (180 * $pendingUpdates.InstallableCount)
        $outerWatchdogBudgetSeconds = 240 + (180 * $pendingUpdates.InstallableCount)
        "Installierbare Store-Updates: $($pendingUpdates.InstallableCount). Installationslimit: $installationTimeoutSeconds Sekunden; aeusseres Watchdog-Budget: $outerWatchdogBudgetSeconds Sekunden." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if (-not [string]::IsNullOrWhiteSpace($WatchdogStatusPath)) {
            $statusDirectory = Split-Path -Parent $WatchdogStatusPath
            if (-not [string]::IsNullOrWhiteSpace($statusDirectory) -and -not (Test-Path -LiteralPath $statusDirectory)) {
                New-Item -ItemType Directory -Path $statusDirectory -Force | Out-Null
            }
            # Genau einmal schreiben; nachfolgende Aufrufe ueberschreiben den Wert nicht.
            if (-not (Test-Path -LiteralPath $WatchdogStatusPath)) {
                [IO.File]::WriteAllText($WatchdogStatusPath, [string]$pendingUpdates.InstallableCount, (New-Object Text.UTF8Encoding($false)))
            }
        }

        if (Test-MaintenanceAbortRequested) {
            'Store: Installation wegen Benutzerabbruch uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            & $storeProgressFinish 'uebersprungen' -Reason 'Benutzerabbruch.'
            $storeProgressWatch = $null
            Write-MaintenanceStepOutcome -Name 'Microsoft Store Updates' -Status 'abgebrochen' -Reason 'Benutzerabbruch: Store-Installation uebersprungen.' -LogPath $LogPath
            return
        }

        $currentPart = 'Store-Installation'
        & $storeProgressFinish 'erledigt'
        $storeProgressWatch = $null
        $storeProgressName = 'Store-Installation'
        $storeProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
        Write-MaintenanceLogSection -Name 'Store-Installation' -LogPath $LogPath | Out-Null
        '--- store updates --apply (Installation) ---' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        $install = Invoke-StoreCliCommand -FilePath $storePath -ArgumentList @('updates', '--apply') -Apply -TimeoutSeconds $installationTimeoutSeconds
        $install.Output | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Store-Installation Exit-Code: $($install.ExitCode)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        if ($install.ExitCode -ne 0) {
            throw "Store-Update-Installation fehlgeschlagen (Exit-Code $($install.ExitCode))."
        }

        if (Test-MaintenanceAbortRequested) {
            'Store: Nachkontrolle wegen Benutzerabbruch uebersprungen.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            & $storeProgressFinish 'uebersprungen' -Reason 'Benutzerabbruch.'
            $storeProgressWatch = $null
            Write-MaintenanceStepOutcome -Name 'Microsoft Store Updates' -Status 'abgebrochen' -Reason 'Benutzerabbruch: Store-Nachkontrolle uebersprungen.' -LogPath $LogPath
            return
        }

        $currentPart = 'Store-Nachkontrolle'
        & $storeProgressFinish 'erledigt'
        $storeProgressWatch = $null
        $storeProgressName = 'Store-Nachkontrolle'
        $storeProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
        Write-MaintenanceLogSection -Name 'Store-Nachkontrolle' -LogPath $LogPath | Out-Null
        '--- store updates (Nachkontrolle) ---' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        $statusControlCExit = -1073741510   # 0xC000013A: Abbruch durch Konsolen-/Store-Neustart

        # Die Appx-Installation laeuft nach '--apply' asynchron weiter. Die
        # Nachkontrolle pollt deshalb, bis die Liste leer ist, nur veraltete
        # Angebote enthaelt oder die Wartezeit abgelaufen ist.
        $testNoStoreWait = ($env:WINMAINTENANCE_TEST_NO_STORE_WAIT -eq '1')
        $effectivePollSeconds = if ($testNoStoreWait) { 0 } else { $PollIntervalSeconds }
        $effectiveCompletionSeconds = if ($testNoStoreWait -and -not $PSBoundParameters.ContainsKey('CompletionTimeoutSeconds')) {
            0
        }
        else {
            $CompletionTimeoutSeconds
        }
        $restartWaitSeconds = if ($testNoStoreWait) { 0 } else { 10 }

        "Store-Nachkontrolle: warte bis zu $effectiveCompletionSeconds Sekunden auf den Abschluss der asynchronen Installation." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $verify = $null
        $restartAttempts = 0
        $completionChecks = 0
        $completionDeadline = (Get-Date).AddSeconds($effectiveCompletionSeconds)

        while ($true) {
            if ($effectivePollSeconds -gt 0) {
                Start-Sleep -Seconds $effectivePollSeconds
            }
            $completionChecks++

            $verify = Invoke-StoreCliCommand -FilePath $storePath -ArgumentList @('updates') -TimeoutSeconds 30
            (Remove-StoreCliInteractivePrompt -Output $verify.Output) | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            if (-not $interactiveNoticeLogged -and $verify.Output -match 'Failed to read input in non-interactive mode') {
                $interactiveNoticeMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $interactiveNoticeLogged = $true
            }
            "Store-Nachkontrolle Exit-Code: $($verify.ExitCode)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

            if ($verify.ExitCode -eq 0) {
                if (Test-StoreUpdatesComplete -Output $verify.Output) {
                    break
                }
            }
            elseif ($verify.ExitCode -eq $statusControlCExit -and $restartAttempts -lt 2) {
                # Aktualisiert sich der Microsoft Store selbst, beendet der
                # Store-Neustart die CLI mit 0xC000013A. Nach kurzer Wartezeit
                # ist die Nachkontrolle wieder ausfuehrbar.
                $restartAttempts++
                "Store-Nachkontrolle wurde beim Store-Neustart beendet (0xC000013A); neuer Versuch nach 10 Sekunden ($restartAttempts/3)." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                if ($restartWaitSeconds -gt 0) {
                    Start-Sleep -Seconds $restartWaitSeconds
                }
                continue
            }
            else {
                break
            }

            if ($MaxCompletionChecks -gt 0 -and $completionChecks -ge $MaxCompletionChecks) {
                break
            }
            if ((Get-Date) -ge $completionDeadline) {
                break
            }
        }

        if ($verify.ExitCode -ne 0) {
            throw "Store-Update-Nachkontrolle fehlgeschlagen (Exit-Code $($verify.ExitCode))."
        }

        $updatedCount = 0
        foreach ($package in @(Get-AppxPackage -ErrorAction Stop)) {
            if ($before.ContainsKey($package.PackageFamilyName) -and [version]$package.Version -gt $before[$package.PackageFamilyName]) {
                $updatedCount++
                "Versionsanstieg beobachtet: $($package.Name) $($before[$package.PackageFamilyName]) -> $($package.Version)." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }
        "Store: $updatedCount Appx-Paketfamilien mit nachgewiesenem Versionsanstieg." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        # Nachkontrolle auswerten: "keine Updates", weiterhin installierbare
        # Store-Updates oder nur noch externe Anwendungen (installiert die
        # CLI nicht). Andere Antworten bleiben Fehler.
        $verifyText = $verify.Output -replace $ansiPattern, ''
        $verifyNoUpdates = $verifyText -match $noUpdatesPattern
        $verifyExternalRemaining = 0
        if (-not $verifyNoUpdates) {
            $verifyInstallableCount = -1
            $verifyKnownAnswer = $false
            try {
                $verifyUpdates = Get-StoreUpdateCount -Output $verify.Output
                $verifyInstallableCount = $verifyUpdates.InstallableCount
                $verifyExternalRemaining = $verifyUpdates.TotalCount - $verifyUpdates.InstallableCount
                $verifyKnownAnswer = $true
            } catch {
                # Bewusst weiterhin ausgefuehrt: unten meldet die Pruefung eine
                # unbekannte Nachkontrollantwort einheitlich als Fehler.
                Write-Verbose ('Store-Nachkontrolle nicht auswertbar: ' + $_.Exception.Message)
            }
            if ($verifyText -match '(?im)^[ \t]*Store-managed updates? available' -or $verifyInstallableCount -ge 1) {
                # Stale-Cache der Store-CLI: Angebote, deren Version gleich oder
                # aelter als die installierte ist, koennen nicht installiert
                # werden und sind kein Fehler (Live-Fall 2026-11-11: PowerShell
                # 7.6.9.0 angeboten, aber 7.7.0.0 installiert). Nur echte oder
                # nicht zuordnenbare Angebote bleiben ein Fehler.
                $staleOfferCount = 0
                $genuineOfferCount = 0
                $verifyOffers = @(Get-StoreManagedUpdateOffer -Output $verify.Output)
                if ($verifyOffers.Count -ge 1) {
                    $installedPackages = @()
                    try {
                        $installedPackages = @(Get-AppxPackage -ErrorAction Stop)
                    } catch {
                        Write-Verbose ('Installierte Pakete fuer die Angebotspruefung nicht lesbar: ' + $_.Exception.Message)
                    }
                    foreach ($offer in $verifyOffers) {
                        if ($installedPackages.Count -ge 1 -and
                            (Test-StoreUpdateOfferStale -Name $offer.Name -Version $offer.Version -InstalledPackage $installedPackages)) {
                            $staleOfferCount++
                        } else {
                            $genuineOfferCount++
                        }
                    }
                }
                if ($verifyOffers.Count -ge 1 -and $genuineOfferCount -eq 0) {
                    $staleReason = ('Store-Nachkontrolle listet {0} veraltete(s) Angebot(e): angebotene Version ist gleich oder aelter als die installierte (Stale-Cache der Store-CLI). Kein Fehler.' -f $staleOfferCount)
                    $staleReason | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    Write-MaintenanceEvent -Message $staleReason -EventID (Get-MaintenanceStepEventId -StepId 21 -Kind Warning) -Type Warning
                    Write-Warning $staleReason
                } else {
                    throw 'Store-Nachkontrolle meldet weiterhin installierbare Store-Updates. Vollstaendiger Abschluss nicht bestaetigt; Store manuell pruefen.'
                }
            }
            if (-not $verifyKnownAnswer) {
                throw 'Store-Nachkontrolle nicht auswertbar. Vollstaendiger Abschluss nicht bestaetigt; Store manuell pruefen.'
            }
        }
        if ($verifyText -match '(?im)^[ \t]*External application updates? available') {
            # Die Aufzaelung externer Anwendungen allein ist ein Nachweis genug.
            $verifyExternalRemaining = [Math]::Max($verifyExternalRemaining, 1)
        }

        if ($updatedCount -eq 0) {
            # Win32-Apps oder asynchron installierte Pakete sind im Appx-Vergleich
            # nicht sicher nachweisbar. Deshalb keinen Aktualisierungserfolg erfinden.
            $reason = 'Store-Befehle erfolgreich, aber kein Appx-Versionsanstieg nachgewiesen. Installation/Win32-Apps gegebenenfalls manuell pruefen.'
            if ($verifyExternalRemaining -ge 1) {
                $reason = "$reason Externe Anwendungen muessen manuell aktualisiert werden."
            }
            Write-MaintenanceEvent -Message $reason -EventID (Get-MaintenanceStepEventId -StepId 21 -Kind Warning) -Type Warning
            Write-Warning $reason
            # Die Store-Befehle sind gelaufen; nur der Appx-Versionsanstieg
            # fehlt. Das ist kein uebersprungener, sondern ein abgeschlossener
            # Schritt mit Warnung (EventID 12005).
            $reason | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            & $storeProgressFinish 'erledigt'
            $storeProgressWatch = $null
            Complete-MaintenanceStep -StepId 21 -Name 'Microsoft Store Updates' -Stopwatch $stopwatch -LogPath $LogPath
            return
        }

        if ($verifyExternalRemaining -ge 1) {
            $reason = ('Store-Updates installiert; {0} externe Anwendung(en) verbleiben (installiert die Store-CLI nicht). Externe Anwendungen manuell aktualisieren.' -f $verifyExternalRemaining)
            $reason | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message $reason -EventID (Get-MaintenanceStepEventId -StepId 21 -Kind Warning) -Type Warning
            Write-Warning $reason
        }

        & $storeProgressFinish 'erledigt'
        $storeProgressWatch = $null
        Complete-MaintenanceStep -StepId 21 -Name 'Microsoft Store Updates' -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        $failureMessage = $_.Exception.Message
        $failure = $null
        if (-not [string]::IsNullOrWhiteSpace($currentPart)) {
            $failure = New-MaintenanceFailureException -Message $failureMessage -Part @('Store-Suche', 'Store-Installation', 'Store-Nachkontrolle') -FailedPart @($currentPart)
            $failureMessage = $failure.Message
        }
        & $storeProgressFinish 'gescheitert' -Reason $failureMessage
        $storeProgressWatch = $null
        Write-MaintenanceStepOutcome -Name 'Microsoft Store Updates' -Status 'gescheitert' -Reason $failureMessage -LogPath $LogPath
        Write-MaintenanceEvent -Message "Microsoft Store Update Fehler: $failureMessage" -EventID (Get-MaintenanceStepEventId -StepId 21 -Kind Error) -Type Error
        if ($null -ne $failure) {
            throw $failure
        }
        throw
    }
}

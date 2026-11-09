function Update-StoreApplication {
    <#
    .SYNOPSIS
        Prueft und aktualisiert Microsoft-Store-Anwendungen mit der Store-CLI.

    .DESCRIPTION
        Nutzt die mit neueren Microsoft-Store-Versionen gelieferte store.exe
        im Benutzerkontext. 'store updates' sucht ohne Namensfilter nach
        Updates, 'store updates --apply' installiert gefundene Updates.
        Die Installationsbestaetigung wird mit 'y' beantwortet, anschliessend
        wird stdin geschlossen. Das Installationslimit betraegt 120 Sekunden
        plus 180 Sekunden je explizit gefundenem Update (maximal 1000).

        Anders als die winget-msstore-Quelle umfasst die Store-CLI auch
        paketierte Store-Apps. Fehlt sie, wird mit Warnung 9911 uebersprungen;
        es gibt keinen stillen Rueckfall auf die eingeschraenkte winget-Suche.
        Eine abschliessende Suche und Appx-Versionsvergleiche unterscheiden
        'keine Updates', nachgewiesene Aktualisierungen und unbestaetigte
        Ergebnisse. Nichtnull-Exit-Codes sind Fehler (EventID 9910).

    .PARAMETER LogPath
        Optionaler vollstaendiger Pfad der Logdatei. Ohne Angabe wird die
        Tageslogdatei des Moduls verwendet.

    .EXAMPLE
        Update-StoreApplication

    .EXAMPLE
        Update-StoreApplication -LogPath 'C:\Users\Michael\WinMaintenance_2026-11-09.log'
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogPath = $script:MaintenanceLogFile,

        # Optionale Datei fuer das dynamische aeussere Watchdog-Budget.
        # Der Kindprozess schreibt dort genau einmal die Anzahl gefundener Updates.
        [string]$WatchdogStatusPath = ''
    )

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Microsoft Store Updates'
        Write-MaintenanceLogSection -Name 'Microsoft Store Updates' -LogPath $LogPath | Out-Null

        if (-not $PSCmdlet.ShouldProcess('Microsoft Store', 'Alle vom Store angebotenen App-Updates pruefen und installieren')) {
            Complete-MaintenanceStep -Name 'Microsoft Store Updates' -Stopwatch $stopwatch -LogPath $LogPath -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
            return
        }

        $storeCommand = Get-Command -Name 'store.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $storeCommand) {
            $reason = 'Store-CLI (store.exe) nicht verfuegbar. Store-App manuell aktualisieren/pruefen; winget deckt nicht alle Store-Apps ab.'
            Write-MaintenanceEvent -Message $reason -EventID 9911 -Type Warning
            Write-Warning $reason
            Complete-MaintenanceStep -Name 'Microsoft Store Updates' -Stopwatch $stopwatch -LogPath $LogPath -Status 'uebersprungen' -Reason $reason
            return
        }

        $storePath = if ($storeCommand.CommandType -eq 'Application') { $storeCommand.Source } else { $storeCommand.Name }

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
        '--- store updates (Suche ohne Filter) ---' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        $scan = Invoke-StoreCliCommand -FilePath $storePath -ArgumentList @('updates') -TimeoutSeconds 60
        $scan.Output | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Store-Suche Exit-Code: $($scan.ExitCode)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        if ($scan.ExitCode -ne 0) {
            throw "Store-Update-Suche fehlgeschlagen (Exit-Code $($scan.ExitCode))."
        }
        if (($scan.Output -replace $ansiPattern, '') -match $noUpdatesPattern) {
            $reason = 'Store-CLI meldet keine verfuegbaren Updates. 0 Aktualisierungen durchgefuehrt.'
            Complete-MaintenanceStep -Name 'Microsoft Store Updates' -Stopwatch $stopwatch -LogPath $LogPath -Status 'uebersprungen' -Reason $reason
            return
        }
        if ([string]::IsNullOrWhiteSpace($scan.Output)) {
            throw 'Store-Update-Suche lieferte keine auswertbare Antwort.'
        }

        # Die Anzahl wird ausschliesslich aus der Suchausgabe gelesen. Tabellenzeilen
        # oder allgemeine Texte sind kein Nachweis fuer zu installierende Updates.
        $pendingUpdateCount = Get-StoreUpdateCount -Output $scan.Output
        $installationTimeoutSeconds = 120 + (180 * $pendingUpdateCount)
        $outerWatchdogBudgetSeconds = 240 + (180 * $pendingUpdateCount)
        "Gefundene Store-Updates: $pendingUpdateCount. Installationslimit: $installationTimeoutSeconds Sekunden; aeusseres Watchdog-Budget: $outerWatchdogBudgetSeconds Sekunden." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if (-not [string]::IsNullOrWhiteSpace($WatchdogStatusPath)) {
            $statusDirectory = Split-Path -Parent $WatchdogStatusPath
            if (-not [string]::IsNullOrWhiteSpace($statusDirectory) -and -not (Test-Path -LiteralPath $statusDirectory)) {
                New-Item -ItemType Directory -Path $statusDirectory -Force | Out-Null
            }
            # Genau einmal schreiben; nachfolgende Aufrufe ueberschreiben den Wert nicht.
            if (-not (Test-Path -LiteralPath $WatchdogStatusPath)) {
                [IO.File]::WriteAllText($WatchdogStatusPath, [string]$pendingUpdateCount, (New-Object Text.UTF8Encoding($false)))
            }
        }

        '--- store updates --apply (Installation) ---' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        $install = Invoke-StoreCliCommand -FilePath $storePath -ArgumentList @('updates', '--apply') -Apply -TimeoutSeconds $installationTimeoutSeconds
        $install.Output | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Store-Installation Exit-Code: $($install.ExitCode)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        if ($install.ExitCode -ne 0) {
            throw "Store-Update-Installation fehlgeschlagen (Exit-Code $($install.ExitCode))."
        }

        '--- store updates (Nachkontrolle) ---' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        $verify = Invoke-StoreCliCommand -FilePath $storePath -ArgumentList @('updates') -TimeoutSeconds 30
        $verify.Output | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Store-Nachkontrolle Exit-Code: $($verify.ExitCode)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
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

        if (($verify.Output -replace $ansiPattern, '') -notmatch $noUpdatesPattern) {
            throw 'Store-Nachkontrolle meldet weiterhin Updates oder eine unbekannte Antwort. Vollstaendiger Abschluss nicht bestaetigt; Store manuell pruefen.'
        }
        if ($updatedCount -eq 0) {
            # Win32-Apps oder asynchron installierte Pakete sind im Appx-Vergleich
            # nicht sicher nachweisbar. Deshalb keinen Aktualisierungserfolg erfinden.
            $reason = 'Store-Befehle erfolgreich, aber kein Appx-Versionsanstieg nachgewiesen. Installation/Win32-Apps gegebenenfalls manuell pruefen.'
            Write-MaintenanceEvent -Message $reason -EventID 9911 -Type Warning
            Write-Warning $reason
            Complete-MaintenanceStep -Name 'Microsoft Store Updates' -Stopwatch $stopwatch -LogPath $LogPath -Status 'uebersprungen' -Reason $reason
            return
        }

        Complete-MaintenanceStep -Name 'Microsoft Store Updates' -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Microsoft Store Updates' -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Microsoft Store Update Fehler: $($_.Exception.Message)" -EventID 9910 -Type Error
        throw
    }
}

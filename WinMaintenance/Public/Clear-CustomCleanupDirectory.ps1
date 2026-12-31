function Clear-CustomCleanupDirectory {
    <#
    .SYNOPSIS
        Entfernt benutzerdefinierte Verzeichnisse samt Inhalt oder nur falls leer.

    .DESCRIPTION
        Loescht die in der Konfiguration hinterlegten Verzeichnisse. Fuer
        Eintraege in -Path werden Inhalt und Verzeichnis selbst entfernt,
        unabhaengig davon, ob sie leer oder nicht leer sind. Eintraege in
        -EmptyOnlyPath werden nur dann entfernt, wenn das Verzeichnis leer
        ist oder ausschliesslich Verzeichnisverwaltungsdateien (z. B.
        desktop.ini, Thumbs.db, .DS_Store) enthaelt; sonst bleiben sie
        unveraendert und werden als nicht leer gezaehlt.

        Eintraege, die in den letzten zehn Minuten geaendert wurden, bleiben
        erhalten. Gesperrte Dateien und Verzeichnisse, Verknuepfungen sowie
        nicht vorhandene oder unzulaessige Pfade werden uebersprungen und im
        Protokoll gezaehlt. Die Funktion schliesst keine Datei-Handles und
        folgt keinen Verknuepfungen.

        Die Ausgabe wird in die Logdatei 'WinMaintenance_YYYY-MM-DD_HH-mm.log'
        im Benutzerprofil geschrieben. Ungueltige Pfade und unerwartete
        Zugriffsfehler erzeugen eine Warnung des Schritts 11, brechen die
        Bereinigung aber nicht ab.

    .PARAMETER Path
        Liste der Verzeichnisse, die samt Inhalt und Verzeichnis entfernt
        werden. Umgebungsvariablen wie %USERPROFILE% sind erlaubt.

    .PARAMETER EmptyOnlyPath
        Liste der Verzeichnisse, die nur entfernt werden, wenn sie leer sind
        oder nur Verzeichnisverwaltungsdateien enthalten. Umgebungsvariablen
        sind erlaubt.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei verwendet.

    .EXAMPLE
        Clear-CustomCleanupDirectory -Path '%USERPROFILE%\Documents\temp\'

    .EXAMPLE
        Clear-CustomCleanupDirectory -EmptyOnlyPath '%USERPROFILE%\Downloads\Leer\'

    .OUTPUTS
        PSCustomObject mit der Bilanz der Bereinigung.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyCollection()]
        [string[]]$Path = @(),

        [AllowEmptyCollection()]
        [string[]]$EmptyOnlyPath = @(),

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $result = [pscustomobject]@{
        RemovedFiles = 0
        RemovedDirectories = 0
        SkippedRecent = 0
        SkippedInUse = 0
        SkippedLinks = 0
        SkippedNotEmpty = 0
        Missing = 0
        Invalid = 0
        Failed = 0
        FreedBytes = [long]0
        FreedMegabytes = 0.0
    }

    $workItems = @()
    foreach ($entryPath in @($Path)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$entryPath)) {
            $workItems += [pscustomobject]@{
                Path = [string]$entryPath
                EmptyOnly = $false
            }
        }
    }
    foreach ($entryPath in @($EmptyOnlyPath)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$entryPath)) {
            $workItems += [pscustomobject]@{
                Path = [string]$entryPath
                EmptyOnly = $true
            }
        }
    }

    if ($workItems.Count -eq 0) {
        Write-MaintenanceLogSection -Name 'Benutzerdefinierte Verzeichnisse' -LogPath $LogPath | Out-Null
        'Keine benutzerdefinierten Verzeichnisse eingetragen - nichts zu tun.' |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        return $result
    }

    if (-not $PSCmdlet.ShouldProcess((@($workItems | ForEach-Object { $_.Path }) -join ', '), 'benutzerdefinierte Verzeichnisse bereinigen')) {
        Write-MaintenanceLogSection -Name 'Benutzerdefinierte Verzeichnisse' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'Benutzerdefinierte Verzeichnisse' -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath | Out-Null
        return $result
    }

    $recentCutoff = (Get-Date).AddMinutes(-10)
    $warnings = @()
    $seenPaths = @{}
    $stopwatch = Start-MaintenanceStep -StepId 11 -Name 'Benutzerdefinierte Verzeichnisse'

    try {
        Write-MaintenanceLogSection -Name 'Benutzerdefinierte Verzeichnisse' -LogPath $LogPath | Out-Null
        "10-Minuten-Regel: Eintraege ab $($recentCutoff.ToString('yyyy-MM-dd HH:mm:ss')) bleiben erhalten." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        foreach ($workItem in $workItems) {
            if (Test-MaintenanceAbortRequested) {
                'Benutzerdefinierte Verzeichnisse: restliche Ziele wegen Benutzerabbruch uebersprungen.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                break
            }

            $rawPath = [string]$workItem.Path
            $modeLabel = if ($workItem.EmptyOnly) { 'nur falls leer' } else { 'samt Inhalt' }
            $check = Test-CustomCleanupPath -Path $rawPath -LogPath $LogPath
            if (-not $check.Valid) {
                $result.Invalid++
                $warning = "Benutzerdefiniertes Verzeichnis '$rawPath' ungueltig: $($check.Reason)."
                $warning | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $warnings += $warning
                continue
            }

            if ($seenPaths.ContainsKey($check.Path)) {
                "Benutzerdefiniertes Verzeichnis '$($check.Path)' doppelt eingetragen - einmal verarbeitet." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }
            $seenPaths[$check.Path] = $true

            $item = Get-Item -LiteralPath $check.Path -Force -ErrorAction SilentlyContinue
            if ($null -eq $item) {
                $result.Missing++
                "--- Benutzerdefiniertes Verzeichnis ($modeLabel, $rawPath): $($check.Path) ---" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                'nicht vorhanden - uebersprungen.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }
            if ($item -isnot [IO.DirectoryInfo]) {
                $result.Invalid++
                $warning = "Benutzerdefiniertes Verzeichnis '$rawPath' ist kein Verzeichnis."
                $warning | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $warnings += $warning
                continue
            }

            "--- Benutzerdefiniertes Verzeichnis ($modeLabel, $rawPath): $($check.Path) ---" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $rootStats = Remove-CustomCleanupTree -Path $check.Path -RecentCutoff $recentCutoff -EmptyOnly:$workItem.EmptyOnly
            $result.RemovedFiles += $rootStats.RemovedFiles
            $result.RemovedDirectories += $rootStats.RemovedDirectories
            $result.SkippedRecent += $rootStats.SkippedRecent
            $result.SkippedInUse += $rootStats.SkippedInUse
            $result.SkippedLinks += $rootStats.SkippedLinks
            $result.SkippedNotEmpty += $rootStats.SkippedNotEmpty
            $result.Failed += $rootStats.Failed
            $result.FreedBytes += $rootStats.FreedBytes

            $rootMegabytes = [Math]::Round($rootStats.FreedBytes / 1MB, 1)
            $notEmptyText = if ($workItem.EmptyOnly) { ", $($rootStats.SkippedNotEmpty) nicht leer (nur falls leer)" } else { '' }
            "$($rootStats.RemovedFiles) Dateien und $($rootStats.RemovedDirectories) Verzeichnisse geloescht, $($rootStats.SkippedRecent) zu jung, $($rootStats.SkippedInUse) in Benutzung, $($rootStats.SkippedLinks) Verknuepfung(en)$notEmptyText, $($rootStats.Failed) nicht lesbar, $rootMegabytes MB freigegeben." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        $result.FreedMegabytes = [Math]::Round($result.FreedBytes / 1MB, 1)
        "Benutzerdefinierte Verzeichnisse: $($result.RemovedFiles) Dateien und $($result.RemovedDirectories) Verzeichnisse geloescht, $($result.SkippedRecent) zu jung, $($result.SkippedInUse) in Benutzung, $($result.SkippedLinks) Verknuepfung(en), $($result.SkippedNotEmpty) nicht leer (nur falls leer), $($result.Missing) nicht vorhanden, $($result.Invalid) ungueltig, $($result.Failed) nicht lesbar, $($result.FreedMegabytes) MB freigegeben." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if ($warnings.Count -gt 0 -or $result.Failed -gt 0) {
            $warningMessage = "Benutzerdefinierte Verzeichnisse: $($result.Invalid) ungueltige Eintraege, $($result.Failed) nicht lesbare Eintraege."
            if ($warnings.Count -gt 0) {
                $warningMessage += ' ' + ($warnings -join ' ')
            }
            Write-MaintenanceEvent -Message $warningMessage -EventID (Get-MaintenanceStepEventId -StepId 11 -Kind Warning) -Type Warning
        }

        Complete-MaintenanceStep -StepId 11 -Name 'Benutzerdefinierte Verzeichnisse' -Stopwatch $stopwatch -LogPath $LogPath
        return $result
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Benutzerdefinierte Verzeichnisse' -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message "Benutzerdefinierte Verzeichnisse Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 11 -Kind Error) -Type Error
        throw
    }
}

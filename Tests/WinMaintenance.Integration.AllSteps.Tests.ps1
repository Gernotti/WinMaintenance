# Szenario des Integrationstests fuer Scripts\WinMaintenance.ps1 (Pester 6).
# Alle im Sandkasten verfuegbaren Wartungsschritte laufen einmal erfolgreich
# durch (WSL ist dort nicht verfuegbar und wird vor dem Lauf deaktiviert).
# Gemeinsamer Wrapper: WinMaintenance.Integration.Helper.ps1. Eigene Datei
# je Szenario, damit Tools\Invoke-TestsParallel.ps1 die Faelle parallel ausfuehren kann.

BeforeAll {
    . (Join-Path $PSScriptRoot 'WinMaintenance.Integration.Helper.ps1')
}

Describe 'Gesamtskript Scripts\WinMaintenance.ps1 (Integration)' {

    It 'fuehrt die verfuegbaren Wartungsschritte nacheinander erfolgreich aus' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile

            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath *> $stdoutFile

            $rows = @(Get-Content -LiteralPath $eventLogFile -ErrorAction SilentlyContinue)
            $ids = @($rows | ForEach-Object { (($_ -split '\|')[0]) })
            $types = @($rows | ForEach-Object { (($_ -split '\|')[1]) })

            $startIds = Get-StepEventIdSet -Offset 0
            $completeIds = @(Get-StepEventIdSet -Offset 1) + @(Get-StepEventIdSet -Offset 2)
            (($ids | Where-Object { $_ -eq '1001' }) | Measure-Object).Count   | Should -Be 1
            (($ids | Where-Object { $startIds -contains $_ }) | Measure-Object).Count   | Should -Be 27
            # Abschluss (1) oder uebersprungen/abgebrochen (2)
            # 27 gestartet (inkl. Linux-Systeme und AV- und Spyware-Definitionen);
            # SFC 2, WSL und Testkontext Remote Linux zusaetzlich als uebersprungen.
            (($ids | Where-Object { $completeIds -contains $_ }) | Measure-Object).Count   | Should -Be 31
            (($ids | Where-Object { $_ -eq '1999' }) | Measure-Object).Count   | Should -Be 1
            (($types | Where-Object { $_ -eq 'Error' }) | Measure-Object).Count | Should -Be 0

            $summaryRow = $rows | Where-Object { (($_ -split '\|')[0]) -eq '1999' } | Select-Object -First 1
            $summaryMsg = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($summaryRow -split '\|')[2]))
            $summaryMsg | Should -Match '^Vollwartung ohne Fehler abgeschlossen in '

            # Reihenfolge der Wartungsschritte (Start-EventIDs) absichern.
            $startIds = Get-StepEventIdSet -Offset 0
            $startRows = @($rows | Where-Object { $startIds -contains (($_ -split '\|')[0]) })
            $startedSteps = @($startRows | ForEach-Object { ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String((($_ -split '\|')[2])))) -replace ' gestartet\.$', '' })
            $expectedOrder = @(
                'SFC ScanNow',
                'DISM RestoreHealth',
                'Chocolatey Upgrade',
                'Zusatzprogramme aktualisieren',
                'Bloatware deinstallieren',
                'Java-Updates',
                'MiKTeX/LaTeX Update',
                'Spiele aktualisieren',
                'Conda Update (Python)',
                'CLI-Tools aktualisieren',
                'JDownloader',
                'BleachBit winapp2.ini',
                'OCCT',
                'Datentraegerbereinigung',
                'Benutzerdefinierte Verzeichnisse',
                'Entwickler-Caches leeren',
                'DISM WinSxS-Bereinigung',
                'Linux-Systeme aktualisieren',
                'VirtualBox-Update',
                'Defragmentierung',
                'Retrim: C: (SSD)',
                'AV- und Spyware-Definitionen',
                'Defender Update + Schnellscan',
                'Defender Update: Signaturupdate',
                'Spybot-Update',
                'Windows Update',
                'Store-Aktualisierung'
            )
            ($startedSteps -join '|') | Should -Be ($expectedOrder -join '|')

            $logFiles = @(Get-ChildItem -LiteralPath $sandboxPath -Filter 'WinMaintenance_*.log' -File)
            $logFiles.Count | Should -Be 1
            $logBytes = [IO.File]::ReadAllBytes($logFiles[0].FullName)
            ($logBytes[0] -eq 0xEF -and $logBytes[1] -eq 0xBB -and $logBytes[2] -eq 0xBF) | Should -Be $true
            $logContent = Get-Content -LiteralPath $logFiles[0].FullName -Raw
            foreach ($section in @(
                    'SFC ScanNow',
                    'DISM RestoreHealth',
                    'DISM WinSxS-Bereinigung',
                    'Datentraegerbereinigung',
                    'Temporaere Verzeichnisse leeren',
                    'Retrim: C: (SSD)',
                    'Chocolatey Upgrade',
                    'Bloatware deinstallieren',
                    'MiKTeX/LaTeX Update',
                    'Java-Updates',
                    'Linux-Systeme aktualisieren',
                    'VirtualBox-Update',
                    'CLI-Tools aktualisieren',
                    'Conda Update (Python)',
                    'Conda Environment: TestEnv',
                    'Benutzerdefinierte Verzeichnisse',
                    'Entwickler-Caches leeren',
                    'AV- und Spyware-Definitionen',
                    'Defender Update: Signaturupdate',
                    'Defender Update: Schnellscan',
                    'Windows Update',
                    'Spybot-Update',
                    'ArtCraft-Apps aktualisieren',
                    'Spiele aktualisieren',
                    'Store-Aktualisierung',
                    'Zusammenfassung',
                    'Vollwartung ohne Fehler abgeschlossen')) {
                $logContent | Should -Match ([regex]::Escape($section))
            }

            $logContent | Should -Match 'Temporaere Verzeichnisse: 5 Dateien und 0 Verzeichnisse geloescht'
            $logContent | Should -Match 'Bloatware: 0 von 4 unerwuenschten Programmen installiert, 0 deinstalliert\.'
            $logContent | Should -Match 'MiKTeX/LaTeX: 3 von 3 Befehlen erfolgreich, 0 fehlgeschlagen, 0 uebersprungen, 0 Netzwerkwarnungen\.'
            $logContent | Should -Match 'Java: \d+ aktualisiert, \d+ uebersprungen( \(bereits aktuell\))?(, \d+ ohne Update, \d+ wiederhergestellt)?, \d+ fehlgeschlagen\.'
            $logContent | Should -Match '=== Bloatware deinstallieren erledigt nach \d{2}:\d{2}:\d{2}\.\d \|'
            $logContent | Should -Match '=== Datentraegerbereinigung erledigt nach \d{2}:\d{2}:\d{2}\.\d \|'
            $logContent | Should -Match '=== SFC ScanNow erledigt nach \d{2}:\d{2}:\d{2}\.\d \|'
            $logContent | Should -Match '=== Linux-Systeme aktualisieren erledigt nach \d{2}:\d{2}:\d{2}\.\d \|'
            $logContent | Should -Match '=== AV- und Spyware-Definitionen erledigt nach \d{2}:\d{2}:\d{2}\.\d \|'
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'temp-root\user-temp\user.tmp')) | Should -Be $false
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'temp-root\windows-temp\win.tmp')) | Should -Be $false
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'temp-root\system-temp\sys.tmp')) | Should -Be $false
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'temp-root\service-temp\service.tmp')) | Should -Be $false
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'temp-root\update-download\update.tmp')) | Should -Be $false
            (Test-Path -LiteralPath (Join-Path $runDir 'Scripts\temp_WinMaintenance')) | Should -Be $false

            $stdout = Get-Content -LiteralPath $stdoutFile -Raw
            $stdout | Should -Match 'SFC ScanNow in [\d.,]+ Sekunden abgeschlossen, Exit-Code = 0'
            $stdout | Should -Match 'Microsoft Store Updates in [\d.,]+ Sekunden abgeschlossen, Exit-Code = 0'
            $stdout | Should -Match 'Zusammenfassung in [\d.,]+ Sekunden abgeschlossen, Exit-Code = 0'

            # Regression: Die Gesamtzeit endet erst nach dem Store-Schritt und
            # muss daher mindestens die Summe der Schrittzeiten abdecken.
            # Die Schrittzeiten sind auf eine Nachkommastelle gerundet; die
            # Toleranz deckt diesen Rundungsfehler ab.
            $stepSeconds = 0.0
            foreach ($stepMatch in [regex]::Matches($stdout, '(?m)^(?<name>.+?) in (?<sec>[\d.,]+) Sekunden abgeschlossen')) {
                if ($stepMatch.Groups['name'].Value -notmatch 'Zusammenfassung') {
                    $rawSeconds = $stepMatch.Groups['sec'].Value.Replace(',', '.')
                    $stepSeconds += [double]::Parse($rawSeconds, [Globalization.CultureInfo]::InvariantCulture)
                }
            }
            $totalMatch = [regex]::Match($stdout, 'Vollwartung ohne Fehler abgeschlossen in (?<total>\d{2}:\d{2}:\d{2}(?:\.\d+)?)')
            $totalMatch.Success | Should -Be $true
            $totalSeconds = [TimeSpan]::Parse($totalMatch.Groups['total'].Value, [Globalization.CultureInfo]::InvariantCulture).TotalSeconds
            ($totalSeconds -ge ($stepSeconds - 1.0)) | Should -Be $true
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

}

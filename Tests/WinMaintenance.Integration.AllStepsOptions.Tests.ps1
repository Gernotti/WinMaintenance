# Szenario des Integrationstests fuer Scripts\WinMaintenance.ps1 mit -AllSteps (Pester 6).
# -AllSteps muss alle Wartungsschritte mit den Standardwerten der
# Detaileinstellungen ausfuehren; nur die optionalen Zusatz-Unteroptionen
# (z. B. Spybot-System-Scan, Update-Cache) bleiben wie bisher aus.
# Gemeinsamer Wrapper: WinMaintenance.Integration.Helper.ps1.

BeforeAll {
    . (Join-Path $PSScriptRoot 'WinMaintenance.Integration.Helper.ps1')
}

Describe 'Gesamtskript Scripts\WinMaintenance.ps1 -AllSteps (Integration)' {

    It 'fuehrt alle Wartungsschritte mit Standard-Detaileinstellungen aus' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_allsteps_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile -ScriptArguments @('-AllSteps')

            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath *> $stdoutFile

            $rows = @(Get-Content -LiteralPath $eventLogFile -ErrorAction SilentlyContinue)
            $types = @($rows | ForEach-Object { (($_ -split '\|')[1]) })
            $startIds = Get-StepEventIdSet -Offset 0
            $startRows = @($rows | Where-Object { $startIds -contains (($_ -split '\|')[0]) })
            $startedSteps = @($startRows | ForEach-Object { ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String((($_ -split '\|')[2])))) -replace ' gestartet\.$', '' })

            foreach ($expected in @(
                    'SFC ScanNow',
                    'DISM RestoreHealth',
                    'Bloatware deinstallieren',
                    'MiKTeX/LaTeX Update',
                    'Java-Updates',
                    'Spiele aktualisieren',
                    'CLI-Tools aktualisieren',
                    'Datentraegerbereinigung',
                    'Entwickler-Caches leeren',
                    'Linux-Systeme aktualisieren',
                    'AV- und Spyware-Definitionen',
                    'Defender Update + Schnellscan',
                    'Defender Update: Signaturupdate',
                    'Spybot-Update',
                    'Windows Update',
                    'Store-Aktualisierung')) {
                ($startedSteps -contains $expected) | Should -Be $true
            }

            # Optionale Zusatz-Unteroptionen bleiben ohne -IncludeAllOptions aus.
            ($startedSteps -contains 'Spybot: Scan') | Should -Be $false
            ($startedSteps -contains 'Defender Update: Schnellscan') | Should -Be $false
            ($startedSteps -contains 'Benutzerdefinierte Verzeichnisse') | Should -Be $false
            ($startedSteps -contains 'Benutzereigene Skripte') | Should -Be $false

            $logFiles = @(Get-ChildItem -LiteralPath $sandboxPath -Filter 'WinMaintenance_*.log' -File)
            $logFiles.Count | Should -Be 1
            $logContent = Get-Content -LiteralPath $logFiles[0].FullName -Raw
            $logContent | Should -Match '=== Spybot: Signaturupdate \|'
            $logContent | Should -Not -Match '=== Spybot: Scan \|'
            $logContent | Should -Not -Match '=== Update-Cache \|'
            $logContent | Should -Match 'Spybot: Signaturen aktualisiert, kein System-Scan'

            ($types | Where-Object { $_ -eq 'Error' }) | Measure-Object | ForEach-Object { $_.Count } | Should -Be 0
            $summaryRow = $rows | Where-Object { (($_ -split '\|')[0]) -eq '1999' } | Select-Object -First 1
            $summaryMsg = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($summaryRow -split '\|')[2]))
            $summaryMsg | Should -Match '^Vollwartung ohne Fehler abgeschlossen in '
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

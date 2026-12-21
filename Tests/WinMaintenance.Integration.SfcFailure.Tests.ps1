# Szenario des Integrationstests fuer Scripts\WinMaintenance.ps1 (Pester 6).
# SFC ScanNow schlaegt fehl. Da DISM keine Reparatur meldet, entfaellt der
# zweite SFC-Durchlauf; der Fehler bleibt als Exit-Code 1 stehen.
# Gemeinsamer Wrapper: WinMaintenance.Integration.Helper.ps1. Eigene Datei
# je Szenario, damit Tools\Invoke-TestsParallel.ps1 die Faelle parallel ausfuehren kann.

BeforeAll {
    . (Join-Path $PSScriptRoot 'WinMaintenance.Integration.Helper.ps1')
}

Describe 'Gesamtskript Scripts\WinMaintenance.ps1 (Integration)' {

    It 'setzt bei SFC-Fehlern die Fehler-EventID 10106 und den Exit-Code 1' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile

            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -FailSfc *> $stdoutFile

            $rows = @(Get-Content -LiteralPath $eventLogFile -ErrorAction SilentlyContinue)
            $ids = @($rows | ForEach-Object { (($_ -split '\|')[0]) })
            $types = @($rows | ForEach-Object { (($_ -split '\|')[1]) })

            $startIds = Get-StepEventIdSet -Offset 0
            $completeIds = @(Get-StepEventIdSet -Offset 1) + @(Get-StepEventIdSet -Offset 2)
            # Alle 24 Schrittstarts (WSL und Remote Linux sind im Sandkasten nicht verfuegbar).
            # SFC ScanNow scheitert; sein Abschluss entfaellt. Der zweite
            # Durchlauf startet nicht, weil SFC und DISM keine Reparatur
            # gemeldet haben.
            (($ids | Where-Object { $_ -eq '1001' }) | Measure-Object).Count   | Should -Be 1
            (($ids | Where-Object { $startIds -contains $_ }) | Measure-Object).Count   | Should -Be 24
            (($ids | Where-Object { $completeIds -contains $_ }) | Measure-Object).Count   | Should -Be 26
            (($ids | Where-Object { $_ -eq '1999' }) | Measure-Object).Count   | Should -Be 1
            (($ids | Where-Object { $_ -eq '10106' }) | Measure-Object).Count   | Should -Be 1
            (($ids | Where-Object { $_ -eq '10306' }) | Measure-Object).Count   | Should -Be 0
            (($types | Where-Object { $_ -eq 'Error' }) | Measure-Object).Count | Should -Be 1

            $summaryRow = $rows | Where-Object { (($_ -split '\|')[0]) -eq '1999' } | Select-Object -First 1
            $summaryMsg = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($summaryRow -split '\|')[2]))
            $summaryMsg | Should -Match '^Vollwartung mit Fehlercode 1 abgeschlossen in '

            $stdout = Get-Content -LiteralPath $stdoutFile -Raw
            $stdout | Should -Match 'SFC ScanNow in [\d.,]+ Sekunden abgeschlossen, Exit-Code = 1'
            $stdout | Should -Not -Match 'SFC \(zweiter Durchlauf\) in [\d.,]+ Sekunden abgeschlossen'
            $stdout | Should -Match 'Microsoft Store Updates in [\d.,]+ Sekunden abgeschlossen, Exit-Code = 0'
            $stdout | Should -Match 'Zusammenfassung in [\d.,]+ Sekunden abgeschlossen, Exit-Code = 1'
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

}

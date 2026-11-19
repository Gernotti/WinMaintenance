# Szenario des Integrationstests fuer Scripts\WinMaintenance.ps1 (Pester 6).
# Ein Store-CLI-Fehler wird zu Schritt- und Gesamt-Exit-Code 20.
# Gemeinsamer Wrapper: WinMaintenance.Integration.Helper.ps1. Eigene Datei
# je Szenario, damit Tools\Invoke-TestsParallel.ps1 die Faelle parallel ausfuehren kann.

BeforeAll {
    . (Join-Path $PSScriptRoot 'WinMaintenance.Integration.Helper.ps1')
}

Describe 'Gesamtskript Scripts\WinMaintenance.ps1 (Integration)' {

    It 'uebernimmt einen Store-CLI-Fehler als Schritt- und Gesamt-Exit-Code 20' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -FailStore *> $stdoutFile
            $LASTEXITCODE | Should -Be 20

            $rows = @(Get-Content -LiteralPath $eventLogFile)
            @($rows | Where-Object { ($_ -split '\|')[0] -eq '12006' }).Count | Should -Be 1
            $summaryRow = $rows | Where-Object { ($_ -split '\|')[0] -eq '1999' } | Select-Object -First 1
            $summaryMsg = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($summaryRow -split '\|')[2]))
            $summaryMsg | Should -Match '^Vollwartung mit Fehlercode 20 abgeschlossen'

            $logFile = Get-ChildItem -LiteralPath $sandboxPath -Filter 'WinMaintenance_*.log' | Select-Object -First 1
            $logText = Get-Content -LiteralPath $logFile.FullName -Raw
            $logText | Should -Match 'Store-Update-Suche fehlgeschlagen \(Exit-Code 5\)'
            $logText | Should -Match '=== Microsoft Store Updates gescheitert'
            $logText | Should -Not -Match '=== Microsoft Store Updates erledigt'
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

}

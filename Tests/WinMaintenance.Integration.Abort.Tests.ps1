# Szenario: Benutzerabbruch ueber die Abbruchstufe (simuliertes Signal).
# Der Testhaken WINMAINTENANCE_TEST_ABORT_STAGE ersetzt die Tastatureingabe,
# weil [Console]::ReadKey im automatisierten Lauf nicht bedienbar ist.
# Gemeinsamer Wrapper: WinMaintenance.Integration.Helper.ps1.

BeforeAll {
    . (Join-Path $PSScriptRoot 'WinMaintenance.Integration.Helper.ps1')
}

Describe 'Gesamtskript Scripts\WinMaintenance.ps1 (Abbruch)' {

    It 'ueberspringt bei gesetzter Abbruchstufe die Schritte und endet mit 97' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_abort_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        $previousStage = $env:WINMAINTENANCE_TEST_ABORT_STAGE
        $env:WINMAINTENANCE_TEST_ABORT_STAGE = '1'

        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile

            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath *> $stdoutFile

            $stdout = Get-Content -LiteralPath $stdoutFile -Raw
            $stdout | Should -Match "Abbruch Stufe 1 \(1 x 'c'\)"
            $stdout | Should -Match 'Benutzerabbruch: Exit-Code 97\.'
            $stdout | Should -Match 'Vollwartung mit Fehlercode 97 abgeschlossen'

            $logFiles = @(Get-ChildItem -LiteralPath $sandboxPath -Filter 'WinMaintenance_*.log' -File)
            $logFiles.Count | Should -Be 1
            $logContent = Get-Content -LiteralPath $logFiles[0].FullName -Raw
            $logContent | Should -Match 'Vollwartung mit Fehlercode 97 abgeschlossen'
            $logContent | Should -Match 'wegen Benutzerabbruch uebersprungen'
            $logContent | Should -Not -Match '=== SFC erledigt'
        }
        finally {
            $env:WINMAINTENANCE_TEST_ABORT_STAGE = $previousStage
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

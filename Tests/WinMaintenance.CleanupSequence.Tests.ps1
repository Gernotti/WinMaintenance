# Pester-Tests fuer Reihenfolge und gemeinsames Watchdog-Budget von Schritt 1.
# Nur statische Pruefung: keine echte Bereinigung oder Registry-Aenderung.
# Assertion-Syntax fuer Pester 6.

BeforeAll {

    $repoRoot = Split-Path -Parent $PSScriptRoot
    $script:scriptPath = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
}

Describe 'Bereinigungsblock der Vollwartung' {
    BeforeAll {
        $scriptContent = Get-Content -LiteralPath $scriptPath -Raw -Encoding UTF8

        $script:cleanupBlock = [regex]::Match($scriptContent, '(?s)Invoke-MaintenanceStep -DisplayName ''Datentraegerbereinigung''[^\r\n]+-Action \{(?<Action>.*?)\r?\n\s*\}')
    }

    It 'verwendet ein eigenes Watchdog-Budget und Exit-Code 14' {
        $cleanupBlock.Success | Should -Be $true
        $cleanupBlock.Value | Should -Match '-StepExitCode 14\s+-WatchdogMinutes \$script:stepTimeout\[''DiskCleanup''\]\s+-ImmediateKillOnTimeout(?:\s+-SubStepNames\s+\$diskCleanupSubSteps)?\s+-Action'
    }

    It 'beendet bei Zeitueberschreitung sofort, weil cleanmgr kein Fenster hat' {
        $cleanupBlock.Success | Should -Be $true
        $cleanupBlock.Value.Contains('-ImmediateKillOnTimeout') | Should -Be $true
    }

    It 'leert Temp-Verzeichnisse vor dem Start von cleanmgr' {
        $cleanupBlock.Success | Should -Be $true
        $cleanupBlock.Groups['Action'].Value | Should -Match '(?s)\r?\n\s*Clear-TempDirectory(?:\s+-SkipStepLog)?\s*\r?\n\s*Invoke-DiskCleanup\s*$'
    }
}

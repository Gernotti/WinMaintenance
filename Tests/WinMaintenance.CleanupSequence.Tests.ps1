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

    It 'verwendet ein eigenes Watchdog-Budget und Exit-Code 11' {
        $cleanupBlock.Success | Should -Be $true
        $cleanupBlock.Value | Should -Match '-StepExitCode 11\s+-WatchdogMinutes \$script:stepTimeout\[''DiskCleanup''\]\s+-ImmediateKillOnTimeout(?:\s+-SubStepNames\s+\$diskCleanupSubSteps)?\s+-Action'
    }

    It 'beendet bei Zeitueberschreitung sofort, weil cleanmgr kein Fenster hat' {
        $cleanupBlock.Success | Should -Be $true
        $cleanupBlock.Value.Contains('-ImmediateKillOnTimeout') | Should -Be $true
    }

    It 'leert Temp-Verzeichnisse vor dem Start von cleanmgr' {
        $cleanupBlock.Success | Should -Be $true
        $action = $cleanupBlock.Groups['Action'].Value
        $action | Should -Match 'if \(\$script:cleanupTempDirectories\) \{ Clear-TempDirectory -SkipStepLog \}'
        $action | Should -Match 'Invoke-DiskCleanup @diskCleanupArguments'
        $action.IndexOf('Clear-TempDirectory') | Should -BeLessThan $action.IndexOf('Invoke-DiskCleanup')
        $action | Should -Match 'if \(\$script:cleanupRecycleBin -or \$script:cleanupCleanMgr\)'
    }

    It 'bildet die DiskCleanup-Argumente im Kindprozess aus den Skriptschaltern' {
        # Die Aktion laeuft bei aktivem Watchdog in einem Kindprozess; lokale
        # Variablen des Hauptskripts sind dort leer. Splat-Hashtable deshalb
        # innerhalb der Aktion aufbauen, nicht davor (Lauf 01.01.2027 23:37).
        $cleanupBlock.Success | Should -Be $true
        $action = $cleanupBlock.Groups['Action'].Value
        $action | Should -Match '\$diskCleanupArguments = @\{\}'
        $action | Should -Match 'if \(-not \$script:cleanupRecycleBin\) \{ \$diskCleanupArguments\.SkipRecycleBin = \$true \}'
        $action | Should -Match 'if \(-not \$script:cleanupCleanMgr\) \{ \$diskCleanupArguments\.SkipCleanMgr = \$true \}'
        $action.IndexOf('$diskCleanupArguments = @{}') | Should -BeLessThan $action.IndexOf('Invoke-DiskCleanup @diskCleanupArguments')
    }
}

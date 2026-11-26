# Pester-Tests fuer die gestufte Abbruchlogik (Taste c / Esc / Strg+C).
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    . (Join-Path $repoRoot 'TUI\TUI.Abort.ps1')

    function global:New-AbortKey {
        param([string]$Name, [switch]$Control)
        $character = [char]0
        switch ($Name) {
            'C' { $character = [char]67 }
            'S' { $character = [char]83 }
            'R' { $character = [char]82 }
            'T' { $character = [char]84 }
            'X' { $character = [char]88 }
            'Escape' { $character = [char]27 }
        }
        return New-Object System.ConsoleKeyInfo($character, $Name, $false, $false, $Control.IsPresent)
    }
}

Describe 'TUI: Gestufter Abbruch' {

    It 'startet bei Stufe 0' {
        $state = New-TuiAbortState
        $state.stage | Should -Be 0
        (Test-TuiAbortStopAfterStep -State $state) | Should -Be $false
    }

    It 'erhoeht die Stufe bei jedem c innerhalb des Fensters' {
        $state = New-TuiAbortState
        $t0 = [datetime]'2026-11-20T12:00:00'

        (Update-TuiAbortState -State $state -Key (New-AbortKey 'C') -Now $t0) | Should -Be 1
        (Update-TuiAbortState -State $state -Key (New-AbortKey 'C') -Now $t0.AddSeconds(1)) | Should -Be 2
        (Update-TuiAbortState -State $state -Key (New-AbortKey 'C') -Now $t0.AddSeconds(1.5)) | Should -Be 3
        (Update-TuiAbortState -State $state -Key (New-AbortKey 'C') -Now $t0.AddSeconds(1.8)) | Should -Be 4
        (Update-TuiAbortState -State $state -Key (New-AbortKey 'C') -Now $t0.AddSeconds(2)) | Should -Be 4
    }

    It 'beginnt nach Ablauf des Fensters wieder bei Stufe 1' {
        $state = New-TuiAbortState
        $t0 = [datetime]'2026-11-20T12:00:00'

        (Update-TuiAbortState -State $state -Key (New-AbortKey 'C') -Now $t0) | Should -Be 1
        (Update-TuiAbortState -State $state -Key (New-AbortKey 'C') -Now $t0.AddSeconds(3)) | Should -Be 1
    }

    It 'setzt Strg+C sofort auf Stufe 4' {
        $state = New-TuiAbortState
        (Update-TuiAbortState -State $state -Key (New-AbortKey 'C' -Control) -Now ([datetime]'2026-11-20T12:00:00')) | Should -Be 4
        (Test-TuiAbortHardStop -State $state) | Should -Be $true
    }

    It 'nimmt einen Abbruch mit Escape zurueck' {
        foreach ($stage in 1, 2, 3) {
            $state = New-TuiAbortState
            $state.stage = $stage
            (Update-TuiAbortState -State $state -Key (New-AbortKey 'Escape') -Now ([datetime]'2026-11-20T12:00:00')) | Should -Be 0
            $state.stage | Should -Be 0
        }
    }

    It 'laesst Stufe 4 mit Escape bestehen' {
        $state = New-TuiAbortState
        $state.stage = 4
        (Update-TuiAbortState -State $state -Key (New-AbortKey 'Escape')) | Should -Be 4
    }

    It 'startet nach zurueckgenommenem Abbruch wieder bei Stufe 1' {
        $state = New-TuiAbortState
        $t0 = [datetime]'2026-11-20T12:00:00'

        (Update-TuiAbortState -State $state -Key (New-AbortKey 'Escape') -Now $t0) | Should -Be 0
        (Update-TuiAbortState -State $state -Key (New-AbortKey 'C') -Now $t0.AddSeconds(1)) | Should -Be 1
        (Update-TuiAbortState -State $state -Key (New-AbortKey 'C') -Now $t0.AddSeconds(1.5)) | Should -Be 2
    }

    It 'ignoriert andere Tasten' {
        $state = New-TuiAbortState
        (Update-TuiAbortState -State $state -Key (New-AbortKey 'X') -Now ([datetime]'2026-11-20T12:00:00')) | Should -Be 0
        $state.stage | Should -Be 0
    }

    It 'schaltet den Shutdown mit s ein und wieder aus' {
        $key = New-AbortKey 'S'
        (Update-TuiPowerActionState -Action 'None' -Key $key) | Should -Be 'Shutdown'
        (Update-TuiPowerActionState -Action 'Shutdown' -Key $key) | Should -Be 'None'
    }

    It 'schaltet den Neustart mit r ein und wieder aus' {
        $key = New-AbortKey 'R'
        (Update-TuiPowerActionState -Action 'None' -Key $key) | Should -Be 'Reboot'
        (Update-TuiPowerActionState -Action 'Reboot' -Key $key) | Should -Be 'None'
    }

    It 'laesst Shutdown und Neustart nicht gleichzeitig zu' {
        (Update-TuiPowerActionState -Action 'Reboot' -Key (New-AbortKey 'S')) | Should -Be 'Shutdown'
        (Update-TuiPowerActionState -Action 'Shutdown' -Key (New-AbortKey 'R')) | Should -Be 'Reboot'
    }

    It 'laesst die Aktion bei anderen Tasten unveraendert' {
        (Update-TuiPowerActionState -Action 'Shutdown' -Key (New-AbortKey 'X')) | Should -Be 'Shutdown'
        (Update-TuiPowerActionState -Action 'Reboot' -Key (New-AbortKey 'X')) | Should -Be 'Reboot'
        (Update-TuiPowerActionState -Action 'None' -Key (New-AbortKey 'X')) | Should -Be 'None'
    }

    It 'schaltet den Watchdog mit t aus und wieder ein' {
        $key = New-AbortKey 'T'
        (Update-TuiWatchdogState -Disabled $false -Key $key) | Should -Be $true
        (Update-TuiWatchdogState -Disabled $true -Key $key) | Should -Be $false
    }

    It 'laesst den Watchdog-Zustand bei anderen Tasten unveraendert' {
        (Update-TuiWatchdogState -Disabled $false -Key (New-AbortKey 'X')) | Should -Be $false
        (Update-TuiWatchdogState -Disabled $true -Key (New-AbortKey 'X')) | Should -Be $true
    }

    It 'liefert die Klartextmeldungen der Stufen' {
        (Get-TuiAbortMessage -Stage 1) | Should -Match "Stufe 1 \(1 x 'c'\)"
        (Get-TuiAbortMessage -Stage 2) | Should -Match "Stufe 2 \(2 x 'c'\)"
        (Get-TuiAbortMessage -Stage 3) | Should -Match "Stufe 3 \(3 x 'c'\)"
        (Get-TuiAbortMessage -Stage 4) | Should -Match "Stufe 4 \(4 x 'c'"
        (Get-TuiAbortMessage -Stage 0) | Should -BeNullOrEmpty
    }

    It 'unterscheidet Stopp nach dem Schritt, sanften und harten Abbruch' {
        $state = New-TuiAbortState
        $state.stage = 1
        (Test-TuiAbortStopAfterStep -State $state) | Should -Be $true
        (Test-TuiAbortSoftStop -State $state) | Should -Be $false
        (Test-TuiAbortHardStop -State $state) | Should -Be $false

        $state.stage = 3
        (Test-TuiAbortSoftStop -State $state) | Should -Be $true
        (Test-TuiAbortHardStop -State $state) | Should -Be $false

        $state.stage = 4
        (Test-TuiAbortSoftStop -State $state) | Should -Be $false
        (Test-TuiAbortHardStop -State $state) | Should -Be $true
    }
}

Describe 'Wartungsskript: Aktion nach Wartungsende' {

    It 'verdrahtet Shutdown und Neustart mit EventID 2007' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains('Update-TuiPowerActionState') | Should -Be $true
        $scriptText.Contains('Invoke-MaintenancePowerAction -Action $Action') | Should -Be $true
        $scriptText.Contains('EventID 2007') | Should -Be $true
    }

    It 'splattet die shutdown-Option nicht (0.36.7 uebergab / und s statt /s)' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains("@('/s')") | Should -Be $false
        $scriptText.Contains("@('/r')") | Should -Be $false
        $scriptText.Contains('@shutdownArgs') | Should -Be $false
    }

    It 'schreibt die Abschlussaktion vor dem Diagnose-Paket ins Log' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $powerIndex = $scriptText.IndexOf('Format-MaintenancePowerActionLogLine')
        $diagnosticIndex = $scriptText.IndexOf('Complete-MaintenanceDiagnosticArchive')

        $powerIndex | Should -BeGreaterThan 0
        $diagnosticIndex | Should -BeGreaterThan 0
        $powerIndex | Should -BeLessThan $diagnosticIndex
    }

    It 'nimmt einen Abbruch mit Esc zurueck (EventID 2009)' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains('Abbruch zurueckgenommen') | Should -Be $true
        $scriptText.Contains('EventID 2009') | Should -Be $true
        $scriptText.Contains('$abortWithdrawn') | Should -Be $true
    }

    It 'verdrahtet die Taste t mit dem Watchdog-Modus (EventID 2013)' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains('Update-TuiWatchdogState') | Should -Be $true
        $scriptText.Contains('-EventID 2013') | Should -Be $true
        $scriptText.Contains('WINMAINTENANCE_WATCHDOG_SIGNAL') | Should -Be $true
    }
}

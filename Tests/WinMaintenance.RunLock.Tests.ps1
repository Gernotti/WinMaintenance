# Pester-Tests fuer die Erkennung paralleler WinMaintenance-Laeufe.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

BeforeAll {
    $script:repoRoot = Split-Path -Parent $PSScriptRoot
}

Describe 'Lauf-Sperre (paralleler Lauf)' {

    InModuleScope WinMaintenance {

        It 'meldet ohne Sperrdatei keinen aktiven Lauf' {
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_lock_' + [guid]::NewGuid().ToString('N') + '.json')
            try {
                (Get-MaintenanceActiveRun -LockPath $path) | Should -Be $null
            }
            finally {
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erwirbt die Sperre, erkennt den aktiven Lauf und gibt sie wieder frei' {
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_lock_' + [guid]::NewGuid().ToString('N') + '.json')
            $lock = $null
            try {
                $startedAt = (Get-Date).AddMinutes(-5)
                $lock = Enter-MaintenanceRunLock -LockPath $path -Mode 'Vollwartung' -StartedAt $startedAt
                $lock.Acquired | Should -Be $true
                ($null -ne $lock.Stream) | Should -Be $true

                $active = Get-MaintenanceActiveRun -LockPath $path
                $null -ne $active | Should -Be $true
                $active.Message | Should -Match '^Die vor \d+ Minuten gestartete Vollwartung ist noch aktiv\.$'
                $active.ProcessId | Should -Be $PID
                $active.Mode | Should -Be 'Vollwartung'

                Exit-MaintenanceRunLock -Lock $lock
                $lock = $null
                (Get-MaintenanceActiveRun -LockPath $path) | Should -Be $null
                (Test-Path -LiteralPath $path) | Should -Be $false
            }
            finally {
                if ($null -ne $lock) { Exit-MaintenanceRunLock -Lock $lock }
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }
        }

        It 'weist einen zweiten Erwerb ab und nennt den aktiven Lauf' {
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_lock_' + [guid]::NewGuid().ToString('N') + '.json')
            $first = $null
            $second = $null
            try {
                $first = Enter-MaintenanceRunLock -LockPath $path -StartedAt (Get-Date).AddMinutes(-2)
                $first.Acquired | Should -Be $true

                $second = Enter-MaintenanceRunLock -LockPath $path
                $second.Acquired | Should -Be $false
                $null -eq $second.Stream | Should -Be $true
                $null -ne $second.ActiveRun | Should -Be $true
                $second.ActiveRun.Message | Should -Match 'Vollwartung ist noch aktiv'

                # Freigeben eines nicht erworbenen Lock-Objekts darf die aktive
                # Sperrdatei des ersten Prozesses nicht entfernen.
                Exit-MaintenanceRunLock -Lock $second
                $second = $null
                (Test-Path -LiteralPath $path) | Should -Be $true
                ($null -ne (Get-MaintenanceActiveRun -LockPath $path)) | Should -Be $true

                Exit-MaintenanceRunLock -Lock $first
                $first = $null
                (Test-Path -LiteralPath $path) | Should -Be $false

                $again = Enter-MaintenanceRunLock -LockPath $path
                $again.Acquired | Should -Be $true
                Exit-MaintenanceRunLock -Lock $again
                (Test-Path -LiteralPath $path) | Should -Be $false
            }
            finally {
                if ($null -ne $first) { Exit-MaintenanceRunLock -Lock $first }
                if ($null -ne $second) { Exit-MaintenanceRunLock -Lock $second }
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }
        }

        It 'behandelt eine liegengebliebene Datei ohne offenes Handle nicht als aktiv' {
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_lock_' + [guid]::NewGuid().ToString('N') + '.json')
            try {
                [IO.File]::WriteAllText($path, '{"pid":123,"startedAt":"2026-01-01T00:00:00.0000000","mode":"Vollwartung"}')
                (Get-MaintenanceActiveRun -LockPath $path) | Should -Be $null

                $lock = Enter-MaintenanceRunLock -LockPath $path
                $lock.Acquired | Should -Be $true
                Exit-MaintenanceRunLock -Lock $lock
                (Test-Path -LiteralPath $path) | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Hauptskript und TUI: aktiver Parallellauf' {

    It 'prueft die Sperre vor UAC, WSL und Temp-Verzeichnis und blockiert mit Exit-Code 95' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $check = $scriptText.IndexOf('$activeRun = & $maintenanceModule { Get-MaintenanceActiveRun }')
        $uac = $scriptText.IndexOf('Administratorrechte erforderlich - starte das Skript erhoeht neu (UAC)')
        $wsl = $scriptText.IndexOf('$wslCredential = Confirm-WslSudoCredential')
        $tempInit = $scriptText.IndexOf('Initialize-MaintenanceTempRoot -ScriptDirectory $ScriptDirectory')

        $check | Should -BeGreaterThan -1
        $check | Should -BeLessThan $uac
        $check | Should -BeLessThan $wsl
        $check | Should -BeLessThan $tempInit
        $scriptText.Contains("exit 95") | Should -Be $true
        $scriptText.Contains("'-ActiveRun'") | Should -Be $true
        $scriptText.Contains("'-ActiveRunMessage'") | Should -Be $true
    }

    It 'erwirbt die Lauf-Sperre frueh vor Vorabpruefungen, TUI, Temp-Verzeichnis und Signalen' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $check = $scriptText.IndexOf('$activeRun = & $maintenanceModule { Get-MaintenanceActiveRun }')
        $lock = $scriptText.IndexOf('Enter-MaintenanceRunLock -Mode $Mode')
        $preflight = $scriptText.IndexOf('$invocationText = & $maintenanceModule {')
        $tui = $scriptText.IndexOf('Wartung abgebrochen (TUI).')
        $tuiLaunch = $scriptText.IndexOf('& $powerShellPath @tuiArgList')
        $tempInit = $scriptText.IndexOf('Initialize-MaintenanceTempRoot -ScriptDirectory $ScriptDirectory')
        $signal = $scriptText.IndexOf('WinMaintenance_Abort_')

        $check | Should -BeGreaterThan -1
        $lock | Should -BeGreaterThan -1
        $lock | Should -BeGreaterThan $check
        $lock | Should -BeLessThan $preflight
        $lock | Should -BeLessThan $tui
        $lock | Should -BeLessThan $tuiLaunch
        $preflight | Should -BeLessThan $tui
        $tempInit | Should -BeGreaterThan $lock
        $tempInit | Should -BeGreaterThan $tui
        $signal | Should -BeGreaterThan $tempInit
        ([regex]::Matches($scriptText, 'Enter-MaintenanceRunLock -Mode \$Mode')).Count | Should -Be 1
        $scriptText.Contains('Exit-MaintenanceRunLock -Lock $Lock') | Should -Be $true
    }

    It 'startet die TUI bei aktivem Lauf ohne Countdown und mit gesperrtem Enter' {
        $tuiText = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw
        $stateText = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.State.ps1') -Raw

        $tuiText.Contains('[switch]$ActiveRun') | Should -Be $true
        $tuiText.Contains('[string]$ActiveRunMessage') | Should -Be $true
        $tuiText.Contains('$countdownActive = -not $ActiveRun') | Should -Be $true
        $tuiText.Contains("'start-blocked'") | Should -Be $true
        $tuiText.Contains('Start nicht moeglich:') | Should -Be $true
        $stateText.Contains("if ([bool]`$State.startBlocked) { return 'start-blocked' }") | Should -Be $true
    }
}

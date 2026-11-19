# Pester-Tests fuer die Fortschrittsanzeige (zwei Balken).
# Geschrieben fuer Pester 6 (kein BeforeEach innerhalb von InModuleScope).
#
# 'Write-Progress' wird gemockt; es wird nichts angezeigt.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {
    $script:repoRoot = Split-Path -Parent $PSScriptRoot

}

Describe 'Write-MaintenanceProgress (zwei Balken)' {

    InModuleScope WinMaintenance {

        It 'tut nichts, solange kein Fortschrittszustand gesetzt ist' {
            Mock Write-Progress { }
            $script:ProgressState = $null

            Write-MaintenanceProgress -StepName 'Test' -ExpectedSeconds 60 -StepIndex 1

            Should -Invoke Write-Progress -Times 0 -Exactly
        }

        It 'tut nichts, wenn die Anzeige deaktiviert ist' {
            Mock Write-Progress { }
            $script:ProgressState = [pscustomobject]@{
                Enabled = $false
                TotalExpectedSeconds = 600
                CompletedSeconds = 0
                CurrentExpectedSeconds = 0
                StepStart = $null
                StepPercent = -1
                StepName = ''
                StepIndex = 0
                StepCount = 3
            }

            Write-MaintenanceProgress -StepName 'Test' -ExpectedSeconds 60 -StepIndex 1

            Should -Invoke Write-Progress -Times 0 -Exactly
            $script:ProgressState = $null
        }

        It 'zeigt Gesamt- und Schrittbalken mit gemeldetem Prozentwert' {
            Mock Write-Progress { }
            $script:ProgressState = [pscustomobject]@{
                Enabled = $true
                TotalExpectedSeconds = 600
                CompletedSeconds = 0
                CurrentExpectedSeconds = 0
                StepStart = $null
                StepPercent = -1
                StepName = ''
                StepIndex = 0
                StepCount = 3
            }

            Write-MaintenanceProgress -StepName 'SFC' -ExpectedSeconds 300 -StepIndex 1
            Write-MaintenanceProgress -StepPercent 42

            Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter { $Id -eq 1 -and $PercentComplete -eq 21 }
            Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter { $Id -eq 2 -and $PercentComplete -eq 42 }
            $script:ProgressState = $null
        }

        It 'behaelt den hoechsten gemeldeten Prozentwert' {
            Mock Write-Progress { }
            $script:ProgressState = [pscustomobject]@{
                Enabled = $true
                TotalExpectedSeconds = 600
                CompletedSeconds = 0
                CurrentExpectedSeconds = 0
                StepStart = $null
                StepPercent = -1
                StepName = ''
                StepIndex = 0
                StepCount = 3
            }

            Write-MaintenanceProgress -StepName 'SFC' -ExpectedSeconds 300 -StepIndex 1
            Write-MaintenanceProgress -StepPercent 40
            Write-MaintenanceProgress -StepPercent 20

            Should -Invoke Write-Progress -Times 0 -Exactly -ParameterFilter { $Id -eq 2 -and $PercentComplete -eq 20 }
            $script:ProgressState = $null
        }

        It 'schliesst den Schrittbalken ab und zaehlt die erwartete Dauer' {
            Mock Write-Progress { }
            $script:ProgressState = [pscustomobject]@{
                Enabled = $true
                TotalExpectedSeconds = 600
                CompletedSeconds = 0
                CurrentExpectedSeconds = 0
                StepStart = $null
                StepPercent = -1
                StepName = ''
                StepIndex = 0
                StepCount = 3
            }

            Write-MaintenanceProgress -StepName 'SFC' -ExpectedSeconds 300 -StepIndex 1
            Write-MaintenanceProgress -CompleteStep

            $script:ProgressState.CompletedSeconds | Should -Be 300
            Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter { $Id -eq 2 -and $Completed -eq $true }
            $script:ProgressState = $null
        }
    }
}

Describe 'Fortschrittszaehlung des Gesamtskripts' {

    BeforeAll {
        $script:skript = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw
    }

    It 'zaehlt und gewichtet nur die in der TUI aktiven Schritte' {
        # Frueher: 'Schritt 1/18', auch wenn nur ein Schritt ausgewaehlt war.
        $skript.Contains('$activeStepNames = @()') | Should -Be $true
        $skript.Contains('} $progressEnabled $totalExpectedSeconds $activeStepNames.Count') | Should -Be $true
        $skript.Contains('$stepExpectedMinutes.Count') | Should -Be $false
        $skript | Should -Match '(?s)\$totalExpectedSeconds = 0\s+foreach \(\$activeStepName in \$activeStepNames\)'
    }

    It 'fuehrt den Store-Schritt nur bei aktiver TUI-Auswahl aus' {
        $skript.Contains('$storeEnabled = [bool]$script:stepEnabled[''Store'']') | Should -Be $true
        $skript | Should -Match '(?s)if \(\$storeEnabled\) \{\s+Write-Host "`n>>> Starte: Microsoft Store Updates'
        $skript.Contains('Microsoft Store Updates uebersprungen (TUI).') | Should -Be $true
    }
}

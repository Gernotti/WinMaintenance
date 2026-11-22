# Pester-Tests fuer die Programme, die Paket-Installer nach einem Upgrade
# selbst starten (derzeit Ollama).
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Anlass: Der Vollauf am 22.11.2026 aktualisierte Ollama ueber Chocolatey.
# Das Setup startete Tray-App und Server; beide blieben danach im Vordergrund.
# Der Schritt beendet solche Programme, sofern sie nicht schon vorher liefen.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

Describe 'Installer-gestartete Anwendungen: Definition' {

    InModuleScope WinMaintenance {

        It 'nennt Ollama mit Tray-App und Server' {
            $applications = @(Get-InstallerStartedApplication)
            $ollama = @($applications | Where-Object { $_.Name -eq 'Ollama' })

            $ollama.Count | Should -Be 1
            ($ollama[0].ProcessName -contains 'ollama app') | Should -Be $true
            ($ollama[0].ProcessName -contains 'ollama') | Should -Be $true
        }

        It 'hat fuer jeden Eintrag einen Anzeigenamen und Prozessnamen' {
            foreach ($application in (Get-InstallerStartedApplication)) {
                [string]::IsNullOrWhiteSpace($application.Name) | Should -Be $false
                @($application.ProcessName).Count | Should -BeGreaterThan 0
            }
        }
    }
}

Describe 'Installer-gestartete Anwendungen: Bereinigung' {

    InModuleScope WinMaintenance {

        It 'beendet ein vom Installer gestartetes Programm' {
            Mock Write-MaintenanceLogOutput { }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 1 } }

            Stop-InstallerStartedApplication -StartedAfter (Get-Date).AddMinutes(-1) -LogPath 'C:\fake\step.log'

            Should -Invoke Stop-StartedProcess -Times 1 -Exactly -ParameterFilter {
                ($ProcessName -contains 'ollama app') -and ($ProcessName -contains 'ollama')
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -ParameterFilter {
                $InputObject -match 'Ollama: vom Installer gestartet und wieder beendet'
            }
        }

        It 'laesst ein Programm unangetastet, das schon vorher lief' {
            Mock Write-MaintenanceLogOutput { }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 0 } }

            Stop-InstallerStartedApplication -StartedAfter (Get-Date).AddMinutes(-1) `
                -RunningBefore @('ollama app') -LogPath 'C:\fake\step.log'

            Should -Invoke Stop-StartedProcess -Times 0 -Exactly
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -ParameterFilter {
                $InputObject -match 'Ollama: lief bereits vor dem Update - nicht beendet'
            }
        }

        It 'meldet nichts, wenn das Programm gar nicht laeuft' {
            Mock Write-MaintenanceLogOutput { }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 0 } }

            Stop-InstallerStartedApplication -StartedAfter (Get-Date).AddMinutes(-1) -LogPath 'C:\fake\step.log'

            Should -Invoke Write-MaintenanceLogOutput -Times 0 -Exactly
        }

        It 'wirft nicht, wenn das Programm nicht beendbar ist' {
            Mock Write-MaintenanceLogOutput { }
            Mock Stop-StartedProcess { throw 'Zugriff verweigert' }

            { Stop-InstallerStartedApplication -StartedAfter (Get-Date).AddMinutes(-1) -LogPath 'C:\fake\step.log' } |
                Should -Not -Throw
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -ParameterFilter {
                $InputObject -match 'Ollama: nach dem Update nicht beendbar'
            }
        }
    }
}

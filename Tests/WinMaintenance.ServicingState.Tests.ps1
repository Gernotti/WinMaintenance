# Pester-Tests fuer Get-ServicingState (Vorab-Test des Windows-Servicing).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Der Test liest keine echte CBS-Registrierung und keine echten Prozesse:
# Get-Process, Get-Service, Test-Path, Get-ChildItem und Get-ItemProperty
# werden im Modulkontext ersetzt. Geprueft wird die Bewertung der Signale,
# nicht die Windows-Implementierung.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

Describe 'Get-ServicingState (Vorab-Test)' {

    InModuleScope WinMaintenance {

        BeforeEach {
            Mock Get-Process { }
            Mock Get-Service { [pscustomobject]@{ Status = 'Stopped' } }
            Mock Test-Path { $false }
            Mock Get-ChildItem { @() }
            Mock Get-ItemProperty { [pscustomobject]@{ HangDetect = 0 } }
        }

        It 'meldet inaktiv bei ruhigem Servicing-Stack' {
            $state = Get-ServicingState

            $state.Active | Should -BeFalse
            @($state.Reasons).Count | Should -Be 0
            @($state.Details).Count | Should -Be 0
        }

        It 'erkennt einen laufenden TiWorker als aktives Servicing' {
            Mock Get-Process {
                [pscustomobject]@{ Id = 4711; StartTime = [datetime]'2026-12-10 07:30:00' }
            } -ParameterFilter { $Name -eq 'TiWorker' }

            $state = Get-ServicingState

            $state.Active | Should -BeTrue
            ($state.Reasons -join ' ') | Should -Match 'TiWorker\.exe'
            ($state.Details -join ' ') | Should -Match 'PID 4711'
        }

        It 'erkennt wartende CBS-Pakete' {
            Mock Test-Path { $true } -ParameterFilter {
                $LiteralPath -like '*\Component Based Servicing\PackagesPending'
            }

            $state = Get-ServicingState

            $state.Active | Should -BeTrue
            ($state.Reasons -join ' ') | Should -Match 'PackagesPending'
        }

        It 'erkennt eine nicht abgeschlossene CBS-Sitzung' {
            Mock Get-ChildItem {
                [pscustomobject]@{
                    PSPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\SessionsPending\Test'
                    PSChildName = 'Test'
                }
            } -ParameterFilter { $LiteralPath -like '*\SessionsPending' }
            Mock Get-ItemProperty {
                [pscustomobject]@{ Complete = 0 }
            } -ParameterFilter { $LiteralPath -like '*\SessionsPending\*' }

            $state = Get-ServicingState

            $state.Active | Should -BeTrue
            ($state.Reasons -join ' ') | Should -Match 'CBS-Sitzung nicht abgeschlossen'
            ($state.Details -join ' ') | Should -Match 'Offene CBS-Sitzung: Test'
        }

        It 'ignoriert abgeschlossene CBS-Sitzungen' {
            Mock Get-ChildItem {
                [pscustomobject]@{
                    PSPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\SessionsPending\Alt'
                    PSChildName = 'Alt'
                }
            } -ParameterFilter { $LiteralPath -like '*\SessionsPending' }
            Mock Get-ItemProperty {
                [pscustomobject]@{ Complete = 1 }
            } -ParameterFilter { $LiteralPath -like '*\SessionsPending\*' }

            $state = Get-ServicingState

            $state.Active | Should -BeFalse
        }

        It 'erkennt einen haengenden Windows-Update-Dienst' {
            Mock Get-Service {
                [pscustomobject]@{ Status = 'StopPending' }
            } -ParameterFilter { $Name -eq 'wuauserv' }

            $state = Get-ServicingState

            $state.Active | Should -BeTrue
            ($state.Reasons -join ' ') | Should -Match 'wuauserv'
        }

        It 'erkennt den von CBS gemeldeten Haenger' {
            Mock Get-ItemProperty {
                [pscustomobject]@{ HangDetect = 1 }
            } -ParameterFilter { $LiteralPath -like '*\Component Based Servicing' }

            $state = Get-ServicingState

            $state.Active | Should -BeTrue
            ($state.Reasons -join ' ') | Should -Match 'HangDetect'
        }
    }
}

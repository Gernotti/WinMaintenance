# Pester-Tests fuer Get-ServicingState (Vorab-Test des Windows-Servicing).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Seit 0.49.0 verlangt eine Sperre einen Aktivitaetsbeleg: Prozess-Praesenz
# allein genuegt nicht. Geprueft werden Logschwellen, Prozessalter und die
# Trennung zwischen Sperre und Warnung. Die Tests ersetzen Get-CimInstance,
# Get-Service, Test-Path, Get-ChildItem, Get-Item und Get-ItemProperty im
# Modulkontext; sie lesen weder echte Prozesse noch echte Registrierung.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

Describe 'Get-ServicingState (Vorab-Test)' {

    InModuleScope WinMaintenance {

        BeforeEach {
            # Vorfilter: Standardmaessig liegt ein Kandidat vor, damit die
            # bestehenden Tests die CIM-Antwort weiterhin pruefen koennen.
            Mock Get-Process { @([pscustomobject]@{ Name = 'TiWorker' }) }
            Mock Get-CimInstance { @() } -ParameterFilter { $ClassName -eq 'Win32_Process' }
            Mock Get-Service { [pscustomobject]@{ Status = 'Stopped' } }
            Mock Test-Path { $false }
            Mock Get-ChildItem { @() }
            Mock Get-ItemProperty { [pscustomobject]@{ HangDetect = 0 } }
            Mock Get-Item { throw [System.IO.FileNotFoundException]::new('nicht vorhanden') }
        }

        It 'meldet inaktiv bei ruhigem Servicing-Stack' {
            $state = Get-ServicingState

            $state.Active | Should -BeFalse
            @($state.Reasons).Count | Should -Be 0
            @($state.Warnings).Count | Should -Be 0
            @($state.Processes).Count | Should -Be 0
        }

        It 'ueberspringt die CIM-Abfrage, wenn kein Servicing-Prozess laeuft' {
            Mock Get-Process { @() }
            Mock Get-CimInstance { throw 'CIM darf ohne Kandidaten nicht laufen' } -ParameterFilter { $ClassName -eq 'Win32_Process' }

            $state = Get-ServicingState

            $state.Active | Should -BeFalse
            Should -Invoke Get-Process -Times 1 -Exactly -Scope It
            Should -Invoke Get-CimInstance -Times 0 -Exactly -Scope It -ParameterFilter { $ClassName -eq 'Win32_Process' }
        }

        It 'erkennt TiWorker mit frischem CBS-Protokoll als Sperre' {
            Mock Get-CimInstance {
                [pscustomobject]@{ Name = 'TiWorker.exe'; ProcessId = 4711; ParentProcessId = 1; CreationDate = (Get-Date).AddMinutes(-5) }
            } -ParameterFilter { $ClassName -eq 'Win32_Process' }
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like '*\Logs\CBS\CBS.log' }
            Mock Get-Item { [pscustomobject]@{ LastWriteTime = (Get-Date).AddMinutes(-2) } } -ParameterFilter { $LiteralPath -like '*\Logs\CBS\CBS.log' }

            $state = Get-ServicingState

            $state.Active | Should -BeTrue
            ($state.Reasons -join ' ') | Should -Match 'TiWorker\.exe'
            $state.Processes[0].Blocking | Should -BeTrue
            $state.Processes[0].AgeMinutes | Should -BeGreaterThan 0
        }

        It 'wertet TiWorker mit altem CBS-Protokoll nur als Warnung' {
            Mock Get-CimInstance {
                [pscustomobject]@{ Name = 'TiWorker.exe'; ProcessId = 4711; ParentProcessId = 1; CreationDate = (Get-Date).AddMinutes(-120) }
            } -ParameterFilter { $ClassName -eq 'Win32_Process' }
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like '*\Logs\CBS\CBS.log' }
            Mock Get-Item { [pscustomobject]@{ LastWriteTime = (Get-Date).AddMinutes(-90) } } -ParameterFilter { $LiteralPath -like '*\Logs\CBS\CBS.log' }

            $state = Get-ServicingState

            $state.Active | Should -BeFalse
            $state.Processes[0].Blocking | Should -BeFalse
            ($state.Warnings -join ' ') | Should -Match 'ausserhalb 15 min'
        }

        It 'erkennt DismHost mit frischem DISM-Protokoll als Sperre' {
            Mock Get-CimInstance {
                [pscustomobject]@{ Name = 'DismHost.exe'; ProcessId = 9456; ParentProcessId = 6692; CreationDate = (Get-Date).AddMinutes(-3) }
            } -ParameterFilter { $ClassName -eq 'Win32_Process' }
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like '*\Logs\DISM\dism.log' }
            Mock Get-Item { [pscustomobject]@{ LastWriteTime = (Get-Date).AddMinutes(-1) } } -ParameterFilter { $LiteralPath -like '*\Logs\DISM\dism.log' }

            $state = Get-ServicingState

            $state.Active | Should -BeTrue
            ($state.Reasons -join ' ') | Should -Match 'DismHost\.exe'
            $state.Processes[0].Blocking | Should -BeTrue
        }

        It 'meldet einen verwaisten DismHost ohne DISM-Aktivitaet als Warnung' {
            Mock Get-CimInstance {
                [pscustomobject]@{ Name = 'DismHost.exe'; ProcessId = 9456; ParentProcessId = 6692; CreationDate = (Get-Date).AddMinutes(-105) }
            } -ParameterFilter { $ClassName -eq 'Win32_Process' }
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like '*\Logs\DISM\dism.log' }
            Mock Get-Item { [pscustomobject]@{ LastWriteTime = (Get-Date).AddMinutes(-100) } } -ParameterFilter { $LiteralPath -like '*\Logs\DISM\dism.log' }

            $state = Get-ServicingState

            $state.Active | Should -BeFalse
            $state.Processes[0].Blocking | Should -BeFalse
            ($state.Warnings -join ' ') | Should -Match 'DismHost\.exe'
            ($state.Warnings -join ' ') | Should -Match 'ausserhalb 15 min'
        }

        It 'sperrt konservativ, wenn das DISM-Protokoll nicht lesbar ist' {
            Mock Get-CimInstance {
                [pscustomobject]@{ Name = 'DismHost.exe'; ProcessId = 9456; ParentProcessId = 6692; CreationDate = (Get-Date).AddMinutes(-5) }
            } -ParameterFilter { $ClassName -eq 'Win32_Process' }
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like '*\Logs\DISM\dism.log' }
            Mock Get-Item { throw 'Zugriff verweigert' } -ParameterFilter { $LiteralPath -like '*\Logs\DISM\dism.log' }

            $state = Get-ServicingState

            $state.Active | Should -BeTrue
            ($state.Reasons -join ' ') | Should -Match 'nicht lesbar'
        }

        It 'wertet die Update-Orchestrierung nur als Warnung' {
            Mock Get-CimInstance {
                [pscustomobject]@{ Name = 'MoUsoCoreWorker.exe'; ProcessId = 20244; ParentProcessId = 19856; CreationDate = (Get-Date).AddMinutes(-2) }
            } -ParameterFilter { $ClassName -eq 'Win32_Process' }

            $state = Get-ServicingState

            $state.Active | Should -BeFalse
            $state.Processes[0].Blocking | Should -BeFalse
            ($state.Warnings -join ' ') | Should -Match 'MoUsoCoreWorker\.exe'
        }

        It 'erkennt wartende CBS-Pakete' {
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like '*\Component Based Servicing\PackagesPending' }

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

        It 'respektiert das Aktivitaetsfenster' {
            Mock Get-CimInstance {
                [pscustomobject]@{ Name = 'DismHost.exe'; ProcessId = 9456; ParentProcessId = 6692; CreationDate = (Get-Date).AddMinutes(-40) }
            } -ParameterFilter { $ClassName -eq 'Win32_Process' }
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like '*\Logs\DISM\dism.log' }
            Mock Get-Item { [pscustomobject]@{ LastWriteTime = (Get-Date).AddMinutes(-20) } } -ParameterFilter { $LiteralPath -like '*\Logs\DISM\dism.log' }

            (Get-ServicingState -ActivityWindowMinutes 15).Active | Should -BeFalse
            (Get-ServicingState -ActivityWindowMinutes 30).Active | Should -BeTrue
        }
    }
}

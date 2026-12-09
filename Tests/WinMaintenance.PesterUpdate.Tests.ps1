# Pester-Tests fuer die projektweit gepinnte Pester-Version
# (Get-RequiredPesterVersion, Update-PesterModule).
# Gallery, Installation und Pruefprozess sind gemockt; es wird nichts aus der
# PowerShell Gallery installiert.
#
# Die erwarteten Versionen 6.3.0 (Pin) und 6.4.0 (hoehere 6.x-Testversion)
# bilden den aktuellen Manifestwert ab. Bei einem Versionswechsel im Manifest
# werden sie bewusst mit angepasst; Test-Runner, Tools und CLI-Aktualisierung
# lesen den neuen Wert dagegen automatisch.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
    Import-Module PowerShellGet -ErrorAction Stop
}

Describe 'Get-RequiredPesterVersion' {

    InModuleScope WinMaintenance {

        It 'liest die gepinnte Version aus dem Modulmanifest' {
            $version = Get-RequiredPesterVersion

            $version | Should -Be ([version]'6.3.0')
            ($version -is [version]) | Should -Be $true
        }
    }
}

Describe 'Update-PesterModule (gepinnte Version)' {

    InModuleScope WinMaintenance {

        BeforeAll {
            function Get-TestPesterModule {
                param([string]$Version)
                [pscustomobject]@{ Name = 'Pester'; Version = [version]$Version }
            }

            # Sicherheitsnetz: Kein Test darf eine echte Pester-Version
            # deinstallieren. Einzelne Tests ueberschreiben den Mock gezielt.
            Mock Uninstall-Module { }
        }

        It 'meldet nicht installiert, wenn nur Pester 3.4 vorhanden ist' {
            Mock Get-Module { @(Get-TestPesterModule '3.4.0') }
            Mock Find-Module { throw 'Gallery darf ohne Pester 6 nicht abgefragt werden' }
            Mock Install-Module { }

            $result = Update-PesterModule

            $result.Status | Should -Be 'nicht installiert'
            $result.Reason | Should -Match 'Install-Module Pester -RequiredVersion 6\.3\.0 -Scope CurrentUser'
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
        }

        It 'erkennt die gepinnte Version unter mehreren installierten Versionen' {
            Mock Get-Module { @((Get-TestPesterModule '6.2.0'), (Get-TestPesterModule '6.3.0'), (Get-TestPesterModule '3.4.0')) }
            Mock Find-Module { throw 'Gallery darf bei installierter Projektversion nicht abgefragt werden' }
            Mock Install-Module { }

            $result = Update-PesterModule

            $result.Status | Should -Be 'bereits aktuell'
            $result.Installed | Should -Be ([version]'6.3.0')
            $result.Required | Should -Be ([version]'6.3.0')
            Should -Invoke Find-Module -Times 0 -Exactly -Scope It
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
        }

        It 'installiert keine neuere 6.x-Version, wenn die Projektversion vorhanden ist' {
            Mock Get-Module { @(Get-TestPesterModule '6.3.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.4.0' } }
            Mock Install-Module { }

            $result = Update-PesterModule

            $result.Status | Should -Be 'bereits aktuell'
            $result.Installed | Should -Be ([version]'6.3.0')
            $result.Available | Should -Be ([version]'6.3.0')
            Should -Invoke Find-Module -Times 0 -Exactly -Scope It
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
        }

        It 'installiert die gepinnte Version, wenn nur eine aeltere 6.x-Version vorhanden ist' {
            Mock Get-Module { @(Get-TestPesterModule '6.2.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.3.0' } }
            Mock Install-Module { }
            Mock Test-PesterModuleLoad { $true }

            $result = Update-PesterModule

            $result.Status | Should -Be 'aktualisiert'
            $result.Installed | Should -Be ([version]'6.2.0')
            $result.Required | Should -Be ([version]'6.3.0')
            Should -Invoke Find-Module -Times 1 -Exactly -Scope It -ParameterFilter {
                $Name -eq 'Pester' -and $RequiredVersion -eq '6.3.0'
            }
            Should -Invoke Install-Module -Times 1 -Exactly -Scope It -ParameterFilter {
                $RequiredVersion -eq '6.3.0' -and $Scope -eq 'CurrentUser'
            }
            Should -Invoke Test-PesterModuleLoad -Times 1 -Exactly -Scope It -ParameterFilter {
                $Version -eq [version]'6.3.0'
            }
        }

        It 'stellt die gepinnte Version auch neben einer neueren 6.x-Version her und entfernt die neuere' {
            Mock Get-Module { @(Get-TestPesterModule '6.4.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.3.0' } }
            Mock Install-Module { }
            Mock Test-PesterModuleLoad { $true }

            $result = Update-PesterModule

            $result.Status | Should -Be 'aktualisiert'
            $result.Reason | Should -Match 'Hoehere Pester-Version.*entfernt.*6\.4\.0'
            Should -Invoke Install-Module -Times 1 -Exactly -Scope It -ParameterFilter {
                $RequiredVersion -eq '6.3.0'
            }
            Should -Invoke Uninstall-Module -Times 1 -Exactly -Scope It -ParameterFilter {
                $RequiredVersion -eq '6.4.0'
            }
        }

        It 'entfernt eine hoehere 6.x-Version, wenn die gepinnte Version bereits installiert ist' {
            Mock Get-Module { @((Get-TestPesterModule '6.3.0'), (Get-TestPesterModule '6.4.0')) }
            Mock Find-Module { throw 'Gallery darf bei installierter Projektversion nicht abgefragt werden' }
            Mock Install-Module { }

            $result = Update-PesterModule

            $result.Status | Should -Be 'bereits aktuell'
            $result.Reason | Should -Match 'Hoehere Pester-Version.*entfernt.*6\.4\.0'
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
            Should -Invoke Uninstall-Module -Times 1 -Exactly -Scope It -ParameterFilter {
                $RequiredVersion -eq '6.4.0'
            }
        }

        It 'meldet einen Fehler beim Entfernen der hoeheren Version, ohne zu werfen' {
            Mock Get-Module { @((Get-TestPesterModule '6.3.0'), (Get-TestPesterModule '6.4.0')) }
            Mock Uninstall-Module { throw 'Modul ist gesperrt' }

            $result = Update-PesterModule

            $result.Status | Should -Be 'bereits aktuell'
            $result.Reason | Should -Match 'Entfernen hoeherer Pester-Versionen fehlgeschlagen'
        }

        It 'entfernt bei -WhatIf keine hoehere Version' {
            Mock Get-Module { @((Get-TestPesterModule '6.3.0'), (Get-TestPesterModule '6.4.0')) }

            $result = Update-PesterModule -WhatIf

            $result.Status | Should -Be 'bereits aktuell'
            Should -Invoke Uninstall-Module -Times 0 -Exactly -Scope It
        }

        It 'meldet fehlgeschlagen, wenn die Gallery eine andere Version liefert' {
            Mock Get-Module { @(Get-TestPesterModule '6.2.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.4.0' } }
            Mock Install-Module { }

            $result = Update-PesterModule

            $result.Status | Should -Be 'fehlgeschlagen'
            $result.Reason | Should -Match 'statt der gepinnten Version 6\.3\.0'
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
        }

        It 'meldet fehlgeschlagen, wenn die Gallery nicht erreichbar ist' {
            Mock Get-Module { @(Get-TestPesterModule '6.2.0') }
            Mock Find-Module { throw 'Netzwerk nicht erreichbar' }
            Mock Install-Module { }

            $result = Update-PesterModule

            $result.Status | Should -Be 'fehlgeschlagen'
            $result.Reason | Should -Match 'PowerShell Gallery'
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
        }

        It 'meldet fehlgeschlagen, wenn die Installation scheitert' {
            Mock Get-Module { @(Get-TestPesterModule '6.2.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.3.0' } }
            Mock Install-Module { throw 'Installation abgelehnt' }
            Mock Test-PesterModuleLoad { $true }

            $result = Update-PesterModule

            $result.Status | Should -Be 'fehlgeschlagen'
            $result.Reason | Should -Match 'Installation von Pester 6\.3\.0 fehlgeschlagen'
            Should -Invoke Test-PesterModuleLoad -Times 0 -Exactly -Scope It
        }

        It 'entfernt die gepinnte Version wieder, wenn die Pruefung scheitert' {
            Mock Get-Module { @(Get-TestPesterModule '6.2.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.3.0' } }
            Mock Install-Module { }
            Mock Test-PesterModuleLoad { $false }
            Mock Uninstall-Module { }

            $result = Update-PesterModule

            $result.Status | Should -Be 'zurueckgerollt'
            $result.Reason | Should -Match 'Pester 6\.2\.0 bleibt aktiv'
            Should -Invoke Uninstall-Module -Times 1 -Exactly -Scope It -ParameterFilter {
                $Name -eq 'Pester' -and $RequiredVersion -eq '6.3.0'
            }
        }

        It 'installiert im WhatIf-Lauf nichts' {
            Mock Get-Module { @(Get-TestPesterModule '6.2.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.3.0' } }
            Mock Install-Module { }

            $result = Update-PesterModule -WhatIf

            $result.Status | Should -Be 'uebersprungen'
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
        }

        It 'ueberspringt die Aktualisierung im Integrationstest' {
            $previous = $env:WINMAINTENANCE_TEST_NO_PESTER_UPDATE
            try {
                $env:WINMAINTENANCE_TEST_NO_PESTER_UPDATE = '1'
                Mock Find-Module { throw 'darf im Integrationstest nicht laufen' }

                $result = Update-PesterModule

                $result.Status | Should -Be 'uebersprungen'
                Should -Invoke Find-Module -Times 0 -Exactly -Scope It
            }
            finally {
                $env:WINMAINTENANCE_TEST_NO_PESTER_UPDATE = $previous
            }
        }
    }
}

Describe 'Remove-HigherPesterVersion' {

    InModuleScope WinMaintenance {

        It 'entfernt nur 6.x-Versionen oberhalb der gepinnten Version' {
            Mock Uninstall-Module { }
            $modules = @(
                [pscustomobject]@{ Name = 'Pester'; Version = [version]'6.2.0' }
                [pscustomobject]@{ Name = 'Pester'; Version = [version]'6.3.0' }
                [pscustomobject]@{ Name = 'Pester'; Version = [version]'6.4.0' }
                [pscustomobject]@{ Name = 'Pester'; Version = [version]'7.0.0' }
            )

            $result = Remove-HigherPesterVersion -Module $modules -RequiredVersion ([version]'6.3.0')

            $result.Removed.Count | Should -Be 1
            $result.Removed[0] | Should -Be ([version]'6.4.0')
            $result.Failed.Count | Should -Be 0
            Should -Invoke Uninstall-Module -Times 1 -Exactly -Scope It -ParameterFilter {
                $Name -eq 'Pester' -and $RequiredVersion -eq '6.4.0'
            }
        }

        It 'meldet einen Fehler beim Entfernen, ohne zu werfen' {
            Mock Uninstall-Module { throw 'Modul ist gesperrt' }
            $modules = @(
                [pscustomobject]@{ Name = 'Pester'; Version = [version]'6.3.0' }
                [pscustomobject]@{ Name = 'Pester'; Version = [version]'6.4.0' }
            )

            $result = Remove-HigherPesterVersion -Module $modules -RequiredVersion ([version]'6.3.0')

            $result.Removed.Count | Should -Be 0
            $result.Failed.Count | Should -Be 1
            $result.Failed[0].Version | Should -Be ([version]'6.4.0')
            $result.Failed[0].Reason | Should -Match 'gesperrt'
        }

        It 'entfernt bei -WhatIf nichts' {
            Mock Uninstall-Module { }
            $modules = @(
                [pscustomobject]@{ Name = 'Pester'; Version = [version]'6.3.0' }
                [pscustomobject]@{ Name = 'Pester'; Version = [version]'6.4.0' }
            )

            $result = Remove-HigherPesterVersion -Module $modules -RequiredVersion ([version]'6.3.0') -WhatIf

            $result.Removed.Count | Should -Be 0
            Should -Invoke Uninstall-Module -Times 0 -Exactly -Scope It
        }
    }
}

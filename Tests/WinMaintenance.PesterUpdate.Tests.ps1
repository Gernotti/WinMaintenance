# Pester-Tests fuer die Aktualisierung von Pester innerhalb der Hauptversion 6
# (Update-PesterModule). Gallery, Installation und Pruefprozess sind gemockt;
# es wird nichts aus der PowerShell Gallery installiert.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
    Import-Module PowerShellGet -ErrorAction Stop
}

Describe 'Update-PesterModule (Hauptversion 6)' {

    InModuleScope WinMaintenance {

        BeforeAll {
            function Get-TestPesterModule {
                param([string]$Version)
                [pscustomobject]@{ Name = 'Pester'; Version = [version]$Version }
            }
        }

        It 'meldet nicht installiert, wenn nur Pester 3.4 vorhanden ist' {
            Mock Get-Module { @(Get-TestPesterModule '3.4.0') }
            Mock Find-Module { throw 'Gallery darf ohne Pester 6 nicht abgefragt werden' }
            Mock Install-Module { }

            $result = Update-PesterModule

            $result.Status | Should -Be 'nicht installiert'
            $result.Reason | Should -Match 'Install-Module Pester -MinimumVersion 6\.2\.0 -Scope CurrentUser'
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
        }

        It 'waehlt unter mehreren Versionen die hoechste installierte 6.x und ignoriert 3.4' {
            Mock Get-Module { @((Get-TestPesterModule '6.1.0'), (Get-TestPesterModule '6.2.0'), (Get-TestPesterModule '3.4.0')) }
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.2.0' } }

            $result = Update-PesterModule

            $result.Installed | Should -Be ([version]'6.2.0')
        }

        It 'fragt die Gallery nur innerhalb der Hauptversion 6 ab' {
            Mock Get-Module { @(Get-TestPesterModule '6.2.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.2.0' } }

            $null = Update-PesterModule

            Should -Invoke Find-Module -Times 1 -Exactly -Scope It -ParameterFilter {
                $Name -eq 'Pester' -and $MinimumVersion -eq '6.0' -and $MaximumVersion -eq '6.99.99'
            }
        }

        It 'meldet bereits aktuell, wenn die Gallery keine neuere 6.x-Version liefert' {
            Mock Get-Module { @(Get-TestPesterModule '6.2.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.2.0' } }
            Mock Install-Module { }

            $result = Update-PesterModule

            $result.Status | Should -Be 'bereits aktuell'
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
        }

        It 'installiert eine neuere 6.x-Version im Benutzerkontext und prueft sie' {
            Mock Get-Module { @(Get-TestPesterModule '6.2.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.2.1' } }
            Mock Install-Module { }
            Mock Test-PesterModuleLoad { $true }

            $result = Update-PesterModule

            $result.Status | Should -Be 'aktualisiert'
            $result.Installed | Should -Be ([version]'6.2.0')
            $result.Available | Should -Be ([version]'6.2.1')
            Should -Invoke Install-Module -Times 1 -Exactly -Scope It -ParameterFilter {
                $RequiredVersion -eq '6.2.1' -and $Scope -eq 'CurrentUser'
            }
            Should -Invoke Test-PesterModuleLoad -Times 1 -Exactly -Scope It -ParameterFilter {
                $Version -eq [version]'6.2.1'
            }
        }

        It 'entfernt eine neue Version wieder, wenn die Pruefung scheitert' {
            Mock Get-Module { @(Get-TestPesterModule '6.2.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.2.1' } }
            Mock Install-Module { }
            Mock Test-PesterModuleLoad { $false }
            Mock Uninstall-Module { }

            $result = Update-PesterModule

            $result.Status | Should -Be 'zurueckgerollt'
            $result.Reason | Should -Match 'Pester 6\.2\.0 bleibt aktiv'
            Should -Invoke Uninstall-Module -Times 1 -Exactly -Scope It -ParameterFilter {
                $Name -eq 'Pester' -and $RequiredVersion -eq '6.2.1'
            }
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
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.2.1' } }
            Mock Install-Module { throw 'Installation abgelehnt' }
            Mock Test-PesterModuleLoad { $true }

            $result = Update-PesterModule

            $result.Status | Should -Be 'fehlgeschlagen'
            $result.Reason | Should -Match 'Installation von Pester 6\.2\.1 fehlgeschlagen'
            Should -Invoke Test-PesterModuleLoad -Times 0 -Exactly -Scope It
        }

        It 'installiert im WhatIf-Lauf nichts' {
            Mock Get-Module { @(Get-TestPesterModule '6.2.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'Pester'; Version = '6.2.1' } }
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

# Pester-Tests fuer die PSScriptAnalyzer-Aktualisierung in Schritt 13
# (Update-PSScriptAnalyzerModule).
# Gallery, Installation und Pruefprozess sind gemockt; es wird nichts aus der
# PowerShell Gallery installiert.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
    Import-Module PowerShellGet -ErrorAction Stop
}

Describe 'Update-PSScriptAnalyzerModule' {

    InModuleScope WinMaintenance {

        BeforeAll {
            function Get-TestPSScriptAnalyzerModule {
                param([string]$Version)
                [pscustomobject]@{ Name = 'PSScriptAnalyzer'; Version = [version]$Version }
            }

            # Sicherheitsnetz: Kein Test darf ein echtes Modul deinstallieren.
            Mock Uninstall-Module { }
        }

        It 'meldet nicht installiert und installiert nicht, wenn PSScriptAnalyzer fehlt' {
            Mock Get-Module { @() }
            Mock Find-Module { throw 'Gallery darf ohne Installation nicht abgefragt werden' }
            Mock Install-Module { }

            $result = Update-PSScriptAnalyzerModule

            $result.Status | Should -Be 'nicht installiert'
            $result.Reason | Should -Match 'Install-Module PSScriptAnalyzer -Scope CurrentUser'
            Should -Invoke Find-Module -Times 0 -Exactly -Scope It
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
        }

        It 'meldet bereits aktuell, wenn die installierte Version der Gallery entspricht' {
            Mock Get-Module { @(Get-TestPSScriptAnalyzerModule '1.25.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'PSScriptAnalyzer'; Version = '1.25.0' } }
            Mock Install-Module { }

            $result = Update-PSScriptAnalyzerModule

            $result.Status | Should -Be 'bereits aktuell'
            $result.Installed | Should -Be ([version]'1.25.0')
            $result.Available | Should -Be ([version]'1.25.0')
            Should -Invoke Find-Module -Times 1 -Exactly -Scope It -ParameterFilter {
                $Name -eq 'PSScriptAnalyzer' -and $Repository -eq 'PSGallery'
            }
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
        }

        It 'wertet die hoechste installierte Version aus und aktualisiert nicht auf eine aeltere Gallery-Fassung' {
            Mock Get-Module {
                @(
                    (Get-TestPSScriptAnalyzerModule '1.24.0'),
                    (Get-TestPSScriptAnalyzerModule '1.26.0')
                )
            }
            Mock Find-Module { [pscustomobject]@{ Name = 'PSScriptAnalyzer'; Version = '1.25.0' } }
            Mock Install-Module { }

            $result = Update-PSScriptAnalyzerModule

            $result.Status | Should -Be 'bereits aktuell'
            $result.Installed | Should -Be ([version]'1.26.0')
            $result.Available | Should -Be ([version]'1.25.0')
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
        }

        It 'aktualisiert eine aeltere Installation auf die neue Gallery-Fassung' {
            Mock Get-Module { @(Get-TestPSScriptAnalyzerModule '1.25.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'PSScriptAnalyzer'; Version = '1.26.0' } }
            Mock Install-Module { }
            Mock Test-PSScriptAnalyzerModuleLoad { $true }

            $result = Update-PSScriptAnalyzerModule

            $result.Status | Should -Be 'aktualisiert'
            $result.Installed | Should -Be ([version]'1.25.0')
            $result.Available | Should -Be ([version]'1.26.0')
            Should -Invoke Install-Module -Times 1 -Exactly -Scope It -ParameterFilter {
                $Name -eq 'PSScriptAnalyzer' -and $RequiredVersion -eq '1.26.0' -and
                $Scope -eq 'CurrentUser' -and $Force -and $AllowClobber
            }
            Should -Invoke Test-PSScriptAnalyzerModuleLoad -Times 1 -Exactly -Scope It -ParameterFilter {
                $Version -eq [version]'1.26.0'
            }
        }

        It 'meldet fehlgeschlagen, wenn die PowerShell Gallery nicht erreichbar ist' {
            Mock Get-Module { @(Get-TestPSScriptAnalyzerModule '1.25.0') }
            Mock Find-Module { throw 'Netzwerk nicht erreichbar' }
            Mock Install-Module { }

            $result = Update-PSScriptAnalyzerModule

            $result.Status | Should -Be 'fehlgeschlagen'
            $result.Reason | Should -Match 'PowerShell Gallery'
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
        }

        It 'meldet fehlgeschlagen, wenn die Installation scheitert' {
            Mock Get-Module { @(Get-TestPSScriptAnalyzerModule '1.25.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'PSScriptAnalyzer'; Version = '1.26.0' } }
            Mock Install-Module { throw 'Installation abgelehnt' }
            Mock Test-PSScriptAnalyzerModuleLoad { $true }

            $result = Update-PSScriptAnalyzerModule

            $result.Status | Should -Be 'fehlgeschlagen'
            $result.Reason | Should -Match 'Installation von PSScriptAnalyzer 1\.26\.0 fehlgeschlagen'
            Should -Invoke Test-PSScriptAnalyzerModuleLoad -Times 0 -Exactly -Scope It
        }

        It 'entfernt die neue Version wieder, wenn die Pruefung scheitert' {
            Mock Get-Module { @(Get-TestPSScriptAnalyzerModule '1.25.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'PSScriptAnalyzer'; Version = '1.26.0' } }
            Mock Install-Module { }
            Mock Test-PSScriptAnalyzerModuleLoad { $false }
            Mock Uninstall-Module { }

            $result = Update-PSScriptAnalyzerModule

            $result.Status | Should -Be 'zurueckgerollt'
            $result.Reason | Should -Match 'PSScriptAnalyzer 1\.25\.0 bleibt aktiv'
            Should -Invoke Uninstall-Module -Times 1 -Exactly -Scope It -ParameterFilter {
                $Name -eq 'PSScriptAnalyzer' -and $RequiredVersion -eq '1.26.0'
            }
        }

        It 'installiert im WhatIf-Lauf nichts' {
            Mock Get-Module { @(Get-TestPSScriptAnalyzerModule '1.25.0') }
            Mock Find-Module { [pscustomobject]@{ Name = 'PSScriptAnalyzer'; Version = '1.26.0' } }
            Mock Install-Module { }

            $result = Update-PSScriptAnalyzerModule -WhatIf

            $result.Status | Should -Be 'uebersprungen'
            Should -Invoke Install-Module -Times 0 -Exactly -Scope It
        }

        It 'ueberspringt die Aktualisierung im Integrationstest' {
            $previous = $env:WINMAINTENANCE_TEST_NO_SCRIPTANALYZER_UPDATE
            try {
                $env:WINMAINTENANCE_TEST_NO_SCRIPTANALYZER_UPDATE = '1'
                Mock Get-Module { throw 'darf im Integrationstest nicht laufen' }
                Mock Find-Module { throw 'darf im Integrationstest nicht laufen' }

                $result = Update-PSScriptAnalyzerModule

                $result.Status | Should -Be 'uebersprungen'
                Should -Invoke Get-Module -Times 0 -Exactly -Scope It
                Should -Invoke Find-Module -Times 0 -Exactly -Scope It
            }
            finally {
                $env:WINMAINTENANCE_TEST_NO_SCRIPTANALYZER_UPDATE = $previous
            }
        }
    }
}

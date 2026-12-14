# Pester-Tests fuer Get-CurrentPowerShellExecutable (Engine des Aufrufs).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Seit 0.49.0 gibt es keine bevorzugte Engine mehr. Geprueft wird, dass die
# laufende Engine beschrieben wird, dass der Modulpfad dazu passt und dass der
# Cache greift.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

Describe 'Get-CurrentPowerShellExecutable (laufende Engine)' {

    InModuleScope WinMaintenance {

        It 'liefert ein Objekt mit den erwarteten Eigenschaften' {
            $script:CurrentPowerShellCache = $null

            $engine = Get-CurrentPowerShellExecutable -Force

            $engine | Should -Not -BeNullOrEmpty
            $engine.Path | Should -Not -BeNullOrEmpty
            $engine.Version | Should -Not -BeNullOrEmpty
            ($engine.MajorVersion -gt 0) | Should -Be $true
            ($engine.PSObject.Properties.Name -contains 'PSEdition') | Should -Be $true
            ($engine.PSObject.Properties.Name -contains 'ModulePath') | Should -Be $true
            $engine.ModulePath | Should -Not -BeNullOrEmpty
        }

        It 'beschreibt die tatsaechlich laufende Engine' {
            $script:CurrentPowerShellCache = $null

            $engine = Get-CurrentPowerShellExecutable -Force

            $expectedEdition = [string]$PSVersionTable.PSEdition
            $engine.PSEdition | Should -Be $expectedEdition
            $engine.Version | Should -Be ([string]$PSVersionTable.PSVersion)
            if ($expectedEdition -eq 'Core') {
                $engine.IsPowerShell7 | Should -Be $true
                (Split-Path -Leaf $engine.Path) | Should -Match '^pwsh\.exe$'
            }
            else {
                $engine.IsPowerShell7 | Should -Be $false
                (Split-Path -Leaf $engine.Path) | Should -Match '^powershell\.exe$'
            }
        }

        It 'liefert einen Modulpfad mit dem eigenen PSHOME' {
            $script:CurrentPowerShellCache = $null

            $engine = Get-CurrentPowerShellExecutable -Force

            $modulePathParts = @($engine.ModulePath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            ($modulePathParts.Count -gt 0) | Should -Be $true
            ($modulePathParts -contains (Join-Path $PSHOME 'Modules')) | Should -Be $true
        }

        It 'nutzt den Cache, solange -Force nicht gesetzt ist' {
            $script:CurrentPowerShellCache = $null

            $first = Get-CurrentPowerShellExecutable -Force
            $second = Get-CurrentPowerShellExecutable

            [object]::ReferenceEquals($first, $second) | Should -Be $true
        }

        It 'umgeht den Cache mit -Force' {
            $script:CurrentPowerShellCache = $null

            $first = Get-CurrentPowerShellExecutable -Force
            $second = Get-CurrentPowerShellExecutable -Force

            [object]::ReferenceEquals($first, $second) | Should -Be $false
        }
    }
}

Describe 'Get-MaintenanceEngineModulePath (Modulpfad je Engine)' {

    InModuleScope WinMaintenance {

        It 'liefert fuer die laufende Engine einen nicht leeren Pfad' {
            $engine = Get-CurrentPowerShellExecutable -Force
            $modulePath = Get-MaintenanceEngineModulePath -PowerShellPath $engine.Path -Force

            $modulePath | Should -Not -BeNullOrEmpty
            (@($modulePath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) | Should -Be $true
        }

        It 'enthaelt keinen Modulpfad einer fremden Engine' {
            $engine = Get-CurrentPowerShellExecutable -Force
            $modulePath = Get-MaintenanceEngineModulePath -PowerShellPath $engine.Path -Force

            if ($engine.PSEdition -ne 'Core') {
                # Windows PowerShell darf keine WindowsApps-Module von
                # PowerShell 7 erben (Lauf 14.12.2026).
                $modulePath | Should -Not -Match 'WindowsApps\\Microsoft\.PowerShell'
                $modulePath | Should -Not -Match 'PowerShell\\7\\Modules'
            }
        }
    }
}

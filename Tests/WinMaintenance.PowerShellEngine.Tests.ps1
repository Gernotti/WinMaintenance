# Pester-Tests fuer Get-PreferredPowerShellExecutable (Engine-Erkennung).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Die Tests pruefen die Auswahl-Logik (PowerShell 7 bevorzugt, sonst 5.1),
# den Cache und den Fallback. Wo echte Engines vorhanden sind, werden sie
# tatsaechlich per Testaufruf gestartet; fuer die Fehlerszenarien werden
# Get-Command und Test-Path gemockt.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Get-PreferredPowerShellExecutable (Engine-Erkennung)' {

    InModuleScope WinMaintenance {

        It 'liefert ein Objekt mit den erwarteten Eigenschaften' {
            $script:PreferredPowerShellCache = $null

            $engine = Get-PreferredPowerShellExecutable -Force

            $engine | Should -Not -BeNullOrEmpty
            $engine.Path | Should -Not -BeNullOrEmpty
            $engine.Version | Should -Not -BeNullOrEmpty
            ($engine.MajorVersion -gt 0) | Should -Be $true
            ($engine.PSObject.Properties.Name -contains 'IsPowerShell7') | Should -Be $true
            ($engine.PSObject.Properties.Name -contains 'Engine') | Should -Be $true
        }

        It 'bevorzugt PowerShell 7, wenn pwsh verfuegbar ist' {
            $script:PreferredPowerShellCache = $null
            $pwshCommand = Get-Command -Name 'pwsh' -CommandType Application -ErrorAction SilentlyContinue

            $engine = Get-PreferredPowerShellExecutable -Force

            if ($null -ne $pwshCommand) {
                $engine.IsPowerShell7 | Should -Be $true
                ($engine.MajorVersion -ge 7) | Should -Be $true
            }
            else {
                # Kein PowerShell 7 installiert: Windows PowerShell ist die beste Wahl.
                $engine.IsPowerShell7 | Should -Be $false
            }
        }

        It 'nutzt den Cache, solange -Force nicht gesetzt ist' {
            $script:PreferredPowerShellCache = $null

            $first = Get-PreferredPowerShellExecutable -Force
            $second = Get-PreferredPowerShellExecutable

            [object]::ReferenceEquals($first, $second) | Should -Be $true
        }

        It 'umgeht den Cache mit -Force' {
            $script:PreferredPowerShellCache = $null

            $first = Get-PreferredPowerShellExecutable -Force
            $second = Get-PreferredPowerShellExecutable -Force

            [object]::ReferenceEquals($first, $second) | Should -Be $false
        }

        It 'liefert $null, wenn keine Engine gefunden wird' {
            $script:PreferredPowerShellCache = $null
            Mock Get-Command { $null }
            Mock Test-Path { $false }

            $engine = Get-PreferredPowerShellExecutable -Force

            $engine | Should -BeNullOrEmpty
        }

        It 'faellt auf Windows PowerShell zurueck, wenn PowerShell 7 fehlt' {
            $script:PreferredPowerShellCache = $null
            Mock Get-Command {
                param($Name)
                if ($Name -eq 'pwsh') { return $null }
                if ($Name -eq 'powershell') {
                    return [pscustomobject]@{ Source = (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') }
                }
                return $null
            }
            Mock Test-Path {
                param($LiteralPath)
                return ($LiteralPath -like '*WindowsPowerShell*v1.0*powershell.exe')
            }

            $engine = Get-PreferredPowerShellExecutable -Force

            $engine | Should -Not -BeNullOrEmpty
            $engine.IsPowerShell7 | Should -Be $false
            ($engine.MajorVersion -lt 7) | Should -Be $true
        }
    }
}

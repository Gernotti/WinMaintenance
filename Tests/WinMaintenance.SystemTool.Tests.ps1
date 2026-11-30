# Pester-Tests fuer Resolve-SystemToolPath.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Geprueft wird:
# - feste System32-Pfade fuer die Werkzeuge aus dem Wartungslauf
# - Ergaenzung von .exe bei kurzen Namen (sfc/DISM/defrag)
# - unveraenderte Rueckgabe, wenn das Werkzeug fehlt
# - Vorrang einer gleichnamigen Funktion (Test-Harness)

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Resolve-SystemToolPath' {

    InModuleScope WinMaintenance {

        It 'liefert den festen System32-Pfad fuer defrag' {
            (Resolve-SystemToolPath -Name 'defrag') | Should -Be (Join-Path $env:SystemRoot 'System32\defrag.exe')
        }

        It 'liefert den festen System32-Pfad fuer cleanmgr.exe' {
            (Resolve-SystemToolPath -Name 'cleanmgr.exe') | Should -Be (Join-Path $env:SystemRoot 'System32\cleanmgr.exe')
        }

        It 'ergaenzt .exe bei fehlender Endung (DISM)' {
            (Resolve-SystemToolPath -Name 'DISM') | Should -Be (Join-Path $env:SystemRoot 'System32\DISM.exe')
        }

        It 'gibt den Namen unveraendert zurueck, wenn das Werkzeug fehlt' {
            (Resolve-SystemToolPath -Name 'wmint-no-such-tool-xyz') | Should -Be 'wmint-no-such-tool-xyz'
        }

        It 'laesst eine gleichnamige Funktion (Test-Mock) vor' {
            Mock cleanmgr.exe { }

            (Resolve-SystemToolPath -Name 'cleanmgr.exe') | Should -Be 'cleanmgr.exe'
        }
    }
}

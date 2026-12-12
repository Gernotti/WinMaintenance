# Pester-Tests fuer Format-MaintenanceInvocationContext.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines.
# Deckt den Aufrufkontext ab, der beim UAC- oder Engine-Neustart an den
# neuen Prozess uebergeben und im Logkopf genannt wird.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

Describe 'Format-MaintenanceInvocationContext' {

    InModuleScope WinMaintenance {

        It 'formatiert den Selbst-Neustart per UAC' {
            (Format-MaintenanceInvocationContext -Context 'unelevated-uac') |
                Should -Be 'ohne Administratorrechte gestartet, per UAC neu gestartet'
        }

        It 'formatiert einen bereits erhoehten Aufruf' {
            (Format-MaintenanceInvocationContext -Context 'elevated') |
                Should -Be 'bereits mit Administratorrechten gestartet'
        }

        It 'formatiert den eingeschraenkten Modus' {
            (Format-MaintenanceInvocationContext -Context 'restricted') |
                Should -Be 'eingeschraenkt ohne UAC (-SkipElevation)'
        }

        It 'formatiert abgebrochene und fehlgeschlagene UAC-Erhoehung' {
            (Format-MaintenanceInvocationContext -Context 'uac-cancelled') |
                Should -Be 'ohne Administratorrechte gestartet, UAC abgebrochen'
            (Format-MaintenanceInvocationContext -Context 'uac-failed') |
                Should -Be 'ohne Administratorrechte gestartet, UAC-Erhoehung fehlgeschlagen'
        }

        It 'faellt ohne Kontext auf den effektiven Rechtekontext zurueck' {
            (Format-MaintenanceInvocationContext -Context '' -Elevated $true) |
                Should -Be 'erhoeht (Herkunft nicht uebergeben)'
            (Format-MaintenanceInvocationContext -Context '' -Restricted $true) |
                Should -Be 'eingeschraenkt ohne UAC (Herkunft nicht uebergeben)'
            (Format-MaintenanceInvocationContext -Context '' -Elevated $false) |
                Should -Be 'nicht erhoeht (Herkunft nicht uebergeben)'
        }

        It 'behandelt Gross-/Kleinschreibung und Leerraum' {
            (Format-MaintenanceInvocationContext -Context '  ELEVATED  ') |
                Should -Be 'bereits mit Administratorrechten gestartet'
        }

        It 'faellt bei unbekanntem Kontext auf den effektiven Rechtekontext zurueck' {
            (Format-MaintenanceInvocationContext -Context 'unbekannt' -Elevated $true) |
                Should -Be 'erhoeht (Herkunft nicht uebergeben)'
        }
    }
}

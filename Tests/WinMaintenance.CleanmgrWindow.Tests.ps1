# Pester-Tests fuer die Bestmoeglich-Abhilfe gegen den cleanmgr-Fensterhaenger.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
# Der Timer wird nur kurz gestartet und sofort wieder beendet; es wird kein
# cleanmgr gestartet und nichts bereinigt.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Cleanmgr-Fenster-Impulsgeber' {

    InModuleScope WinMaintenance {

        It 'startet und stoppt den Timer und liefert die Zaehler zurueck' {
            $keepAlive = $null
            $result = $null
            try {
                $keepAlive = Start-CleanmgrWindowKeepAlive -ProcessName 'wmint_kein_solcher_prozess' -IntervalMilliseconds 250
                $null -ne $keepAlive | Should -Be $true
                $null -ne $keepAlive.Refresher | Should -Be $true
                $keepAlive.Refresher.RefreshOnce() | Should -Be 0
            }
            finally {
                if ($null -ne $keepAlive) {
                    $result = Stop-CleanmgrWindowKeepAlive -KeepAlive $keepAlive
                }
            }

            $null -ne $result | Should -Be $true
            $result.ImpulseCount | Should -Be 0
            $result.WindowTouchCount | Should -Be 0
            $result.LastError | Should -BeNullOrEmpty
        }

        It 'behandelt ein leeres Objekt ohne Fehler' {
            $result = Stop-CleanmgrWindowKeepAlive -KeepAlive $null

            $result.ImpulseCount | Should -Be 0
            $result.WindowTouchCount | Should -Be 0
            $result.LastError | Should -BeNullOrEmpty
        }
    }
}

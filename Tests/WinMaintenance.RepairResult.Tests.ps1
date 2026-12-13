# Pester-Tests fuer die Auswertung der SFC- und DISM-Ausgaben.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

Describe 'Get-SfcScanResult' {

    InModuleScope WinMaintenance {

        It 'erkennt eine saubere Systemsuche (deutsch)' {
            $result = Get-SfcScanResult -ExitCode 0 -Output @(
                'Systemsuche wird gestartet.',
                'Der Windows-Ressourcenschutz hat keine Integritaetsverletzungen gefunden.'
            )

            $result.Status | Should -Be 'Clean'
            $result.Repaired | Should -BeFalse
        }

        It 'erkennt eine saubere Systemsuche mit geschuetztem Leerzeichen' {
            $nbsp = [char]0x00A0
            $result = Get-SfcScanResult -ExitCode 0 -Output @(
                "Der Windows-Ressourcenschutz hat keine${nbsp}Integritätsverletzungen gefunden."
            )

            $result.Status | Should -Be 'Clean'
        }

        It 'erkennt eine saubere Systemsuche mit Zeilenumbruch im Wort' {
            $result = Get-SfcScanResult -ExitCode 0 -Output @(
                'Der Windows-Ressourcenschutz hat keine Integrit',
                'ätsverletzungen gefunden.'
            )

            $result.Status | Should -Be 'Clean'
        }

        It 'erkennt eine saubere Systemsuche mit weichem Trennzeichen' {
            $softHyphen = [char]0x00AD
            $result = Get-SfcScanResult -ExitCode 0 -Output @(
                "Der Windows-Ressourcenschutz hat keine Integritäts${softHyphen}verletzungen gefunden."
            )

            $result.Status | Should -Be 'Clean'
        }

        It 'erkennt eine saubere Systemsuche mit UTF-16-NUL-Bytes' {
            $clean = 'Der Windows-Ressourcenschutz hat keine Integritätsverletzungen gefunden.'
            $interleaved = ($clean.ToCharArray() -join [string][char]0)
            $result = Get-SfcScanResult -ExitCode 0 -Output @($interleaved)

            $result.Status | Should -Be 'Clean'
        }

        It 'erkennt eine saubere Systemsuche (englisch)' {
            $result = Get-SfcScanResult -ExitCode 0 -Output @(
                'Windows Resource Protection did not find any integrity violations.'
            )

            $result.Status | Should -Be 'Clean'
            $result.Repaired | Should -BeFalse
        }

        It 'erkennt eine erfolgreiche Reparatur' {
            $result = Get-SfcScanResult -ExitCode 0 -Output @(
                'Der Windows-Ressourcenschutz hat beschaedigte Dateien gefunden und erfolgreich repariert.'
            )

            $result.Status | Should -Be 'Repaired'
            $result.Repaired | Should -BeTrue
        }

        It 'erkennt eine unvollstaendige Reparatur' {
            $result = Get-SfcScanResult -ExitCode 2 -Output @(
                'Der Windows-Ressourcenschutz hat beschaedigte Dateien gefunden, konnte einige jedoch nicht reparieren.'
            )

            $result.Status | Should -Be 'Failed'
            $result.Repaired | Should -BeFalse
        }

        It 'meldet unbekannt bei nicht auswertbarer Ausgabe' {
            $result = Get-SfcScanResult -ExitCode 0 -Output @('Unbekannte Meldung.')

            $result.Status | Should -Be 'Unknown'
            $result.Repaired | Should -BeFalse
        }
    }
}

Describe 'Get-DismScanResult' {

    InModuleScope WinMaintenance {

        It 'erkennt einen sauberen Komponentenspeicher' {
            $result = Get-DismScanResult -Phase ScanHealth -ExitCode 0 -Output @(
                'Keine Komponentenspeicherbeschaedigung erkannt.'
            )

            $result.Status | Should -Be 'Clean'
        }

        It 'erkennt einen reparierbaren Komponentenspeicher' {
            $result = Get-DismScanResult -Phase ScanHealth -ExitCode 0 -Output @(
                'Der Komponentenspeicher ist reparierbar.'
            )

            $result.Status | Should -Be 'Repairable'
        }

        It 'erkennt einen erfolgreichen RestoreHealth-Lauf' {
            $result = Get-DismScanResult -Phase RestoreHealth -ExitCode 0 -Output @(
                'Der Wiederherstellungsvorgang wurde erfolgreich abgeschlossen.',
                'Der Vorgang wurde erfolgreich beendet.'
            )

            $result.Status | Should -Be 'Completed'
            $result.Repaired | Should -BeFalse
        }

        It 'erkennt einen DISM-Fehler' {
            $result = Get-DismScanResult -Phase RestoreHealth -ExitCode 1 -Output @(
                'Fehler: 0x800f081f'
            )

            $result.Status | Should -Be 'Failed'
        }
    }
}

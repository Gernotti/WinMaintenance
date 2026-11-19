# Pester-Tests fuer die Teil-Exit-Codes der Wartungsschritte.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'New-MaintenanceFailureException' {

    InModuleScope WinMaintenance {

        It 'belegt Bit 1 fuer den ersten Teil' {
            $exception = New-MaintenanceFailureException -Message 'Test' -Part @('a', 'b') -FailedPart @('a')

            $exception.Message | Should -Be 'Test'
            [int]$exception.Data['MaintenanceExitCode'] | Should -Be 1
            (@($exception.Data['MaintenanceFailureParts']) -join ',') | Should -Be 'a'
        }

        It 'fasst mehrere gescheiterte Teile bitorientiert zusammen' {
            $exception = New-MaintenanceFailureException -Message 'Test' -Part @('a', 'b', 'c', 'd') -FailedPart @('a', 'd')

            [int]$exception.Data['MaintenanceExitCode'] | Should -Be 9
            (@($exception.Data['MaintenanceFailureParts']) -join ',') | Should -Be 'a,d'
        }

        It 'belegt ab dem 16. Teil das Sammelbit' {
            $parts = @(1..17 | ForEach-Object { "Teil$_" })
            $exception = New-MaintenanceFailureException -Message 'Test' -Part $parts -FailedPart @('Teil1', 'Teil16', 'Teil17')

            # Teil1 = Bit 1, Teil16/17 = Sammelbit 32768.
            [int]$exception.Data['MaintenanceExitCode'] | Should -Be 32769
        }

        It 'uebernimmt einen fertigen Exit-Code' {
            $exception = New-MaintenanceFailureException -Message 'Test' -ExitCode 5

            [int]$exception.Data['MaintenanceExitCode'] | Should -Be 5
            $exception.Data.Contains('MaintenanceFailureParts') | Should -Be $false
        }

        It 'setzt ohne Teilliste keinen Code' {
            $exception = New-MaintenanceFailureException -Message 'Test'

            $exception.Data.Contains('MaintenanceExitCode') | Should -Be $false
        }
    }
}

Describe 'Get-MaintenanceFailureSummary' {

    InModuleScope WinMaintenance {

        It 'liest die letzte Markerzeile aus dem Text' {
            $marker = Get-MaintenanceFailureMarker
            $text = "Zeile 1`r`n$($marker)erste Meldung`r`n$($marker)letzte Meldung`r`n"

            (Get-MaintenanceFailureSummary -Text $text) | Should -Be 'erste Meldung'
        }

        It 'erkennt den Marker hinter einem Prozesspraefix' {
            $marker = Get-MaintenanceFailureMarker
            $text = "powershell.exe : $($marker)Teilfehler im Benutzerkontext: b`r`nIn C:\...\invoke.ps1:4 Zeichen:1`r`n    + CategoryInfo : NotSpecified: ($($marker)T...utzerkontext: b:String) [], RemoteException`r`n"

            (Get-MaintenanceFailureSummary -Text $text) | Should -Be 'Teilfehler im Benutzerkontext: b'
        }

        It 'liest die Markerzeile aus einer Datei' {
            $marker = Get-MaintenanceFailureMarker
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_marker_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                [IO.File]::WriteAllText($path, "Ausgabe`r`n$($marker)Dateimeldung`r`n", (New-Object Text.UTF8Encoding $true))

                (Get-MaintenanceFailureSummary -Path $path) | Should -Be 'Dateimeldung'
            }
            finally {
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert ohne Marker nichts' {
            (Get-MaintenanceFailureSummary -Text 'nur Ausgabe') | Should -BeNullOrEmpty
            (Get-MaintenanceFailureSummary -Path 'C:\gibt\es\nicht.log') | Should -BeNullOrEmpty
        }
    }
}

Describe 'Get-MaintenanceChildScriptText' {

    InModuleScope WinMaintenance {

        It 'enthaelt Aufruf, Marker und Exit-Code-Uebernahme' {
            $marker = Get-MaintenanceFailureMarker
            $text = Get-MaintenanceChildScriptText -ManifestPath 'C:\Modul\WinMaintenance.psd1' -Call 'Update-CliTool -SkipElevation'
            $manifestPattern = [regex]::Escape("Import-Module 'C:\Modul\WinMaintenance.psd1' -Force")

            $text | Should -Match $manifestPattern
            $text | Should -Match 'Update-CliTool -SkipElevation'
            $text | Should -Match 'MaintenanceExitCode'
            $text.Contains($marker) | Should -Be $true
            $text | Should -Match 'exit 0'
        }

        It 'maskiert Anfuehrungszeichen im Manifestpfad' {
            $text = Get-MaintenanceChildScriptText -ManifestPath "C:\O'Brien\WinMaintenance.psd1" -Call 'Get-Date'
            $pattern = [regex]::Escape("'C:\O''Brien\WinMaintenance.psd1'")

            $text | Should -Match $pattern
        }
    }
}

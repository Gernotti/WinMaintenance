# Pester-Tests fuer den Hinweis auf den letzten Wartungslauf.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'
    Import-Module $manifest -Force
}

Describe 'Get-LastMaintenanceLogSummary' {

    InModuleScope WinMaintenance {

        BeforeEach {
            $script:tempDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_lastrun_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $script:tempDir -Force | Out-Null
        }

        AfterEach {
            Remove-Item -LiteralPath $script:tempDir -Recurse -Force -ErrorAction SilentlyContinue
        }

        It 'liefert null ohne Logdatei' {
            (Get-LastMaintenanceLogSummary -Directory $script:tempDir) | Should -Be $null
        }

        It 'liest Exit-Code und Abschlusszeit aus der Zusammenfassung' {
            $path = Join-Path $script:tempDir 'WinMaintenance_2026-11-20.log'
            @(
                '=== Windows-Wartung V0.36.2 gestartet: 2026-11-20 18:12:07 ==='
                ''
                '=== Zusammenfassung | 2026-11-20 18:15:45 ==='
                'Vollwartung mit Fehlercode 97 abgeschlossen in 00:03:34.6076642.'
            ) | Set-Content -LiteralPath $path -Encoding UTF8

            $result = Get-LastMaintenanceLogSummary -Directory $script:tempDir

            $result.ExitCode | Should -Be 97
            $result.CompletedAt | Should -Be ([datetime]'2026-11-20 18:15:45')
            $result.ElapsedText | Should -Not -BeNullOrEmpty
        }

        It 'erkennt einen erfolgreichen Lauf als Exit-Code 0' {
            $path = Join-Path $script:tempDir 'WinMaintenance_2026-11-20.log'
            @(
                '=== Zusammenfassung | 2026-11-20 18:15:45 ==='
                'Vollwartung ohne Fehler abgeschlossen in 00:03:34.6076642.'
            ) | Set-Content -LiteralPath $path -Encoding UTF8

            (Get-LastMaintenanceLogSummary -Directory $script:tempDir).ExitCode | Should -Be 0
        }

        It 'ueberspringt eine neuere Datei ohne Zusammenfassung' {
            $old = Join-Path $script:tempDir 'WinMaintenance_2026-11-19.log'
            @(
                '=== Zusammenfassung | 2026-11-19 12:00:00 ==='
                'Vollwartung ohne Fehler abgeschlossen in 00:10:00.'
            ) | Set-Content -LiteralPath $old -Encoding UTF8
            $new = Join-Path $script:tempDir 'WinMaintenance_2026-11-20.log'
            '=== Windows-Wartung V0.36.3 gestartet: 2026-11-20 18:00:00 ===' | Set-Content -LiteralPath $new -Encoding UTF8
            (Get-Item -LiteralPath $new).LastWriteTime = (Get-Date)

            $result = Get-LastMaintenanceLogSummary -Directory $script:tempDir

            $result.LogPath | Should -Be $old
            $result.ExitCode | Should -Be 0
        }
    }
}

Describe 'Format-MaintenanceElapsed' {

    InModuleScope WinMaintenance {

        It 'formatiert Stunden und Minuten' {
            (Format-MaintenanceElapsed -Elapsed ([TimeSpan]::FromMinutes(325))) | Should -Be '5 Stunden und 25 Minuten'
        }

        It 'formatiert einen Tag und Stunden' {
            (Format-MaintenanceElapsed -Elapsed ([TimeSpan]::FromMinutes(1620))) | Should -Be '1 Tag und 3 Stunden'
        }

        It 'formatiert eine Minute' {
            (Format-MaintenanceElapsed -Elapsed ([TimeSpan]::FromMinutes(1))) | Should -Be '1 Minute'
        }

        It 'formatiert weniger als eine Minute' {
            (Format-MaintenanceElapsed -Elapsed ([TimeSpan]::FromSeconds(30))) | Should -Be 'weniger als einer Minute'
        }
    }
}

Describe 'Startsequenz: Hinweis vor der Engine-Zeile' {

    It 'ruft die Log-Auswertung vor der Engine-Ausgabe auf' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw
        $hintPos = $scriptText.IndexOf('Get-LastMaintenanceLogSummary')
        $enginePos = $scriptText.IndexOf('Write-Host "PowerShell-Engine:')

        $hintPos | Should -BeGreaterOrEqual 0
        $enginePos | Should -BeGreaterThan $hintPos
    }
}

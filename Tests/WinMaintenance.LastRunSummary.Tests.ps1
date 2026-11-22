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
            $result.Complete | Should -Be $true
            $result.Incomplete | Should -Be $false
            $result.Damaged | Should -Be $false
        }

        It 'erkennt einen erfolgreichen Lauf als Exit-Code 0' {
            $path = Join-Path $script:tempDir 'WinMaintenance_2026-11-20.log'
            @(
                '=== Zusammenfassung | 2026-11-20 18:15:45 ==='
                'Vollwartung ohne Fehler abgeschlossen in 00:03:34.6076642.'
            ) | Set-Content -LiteralPath $path -Encoding UTF8

            (Get-LastMaintenanceLogSummary -Directory $script:tempDir).ExitCode | Should -Be 0
        }

        It 'meldet die neueste unvollstaendige Logdatei als Error-Code 21' {
            $old = Join-Path $script:tempDir 'WinMaintenance_2026-11-19.log'
            @(
                '=== Zusammenfassung | 2026-11-19 12:00:00 ==='
                'Vollwartung ohne Fehler abgeschlossen in 00:10:00.'
            ) | Set-Content -LiteralPath $old -Encoding UTF8
            $new = Join-Path $script:tempDir 'WinMaintenance_2026-11-20.log'
            @(
                '=== Windows-Wartung V0.38.2 gestartet: 2026-11-20 18:00:00 ==='
                ''
                '=== SFC | 2026-11-20 18:01:00 ==='
            ) | Set-Content -LiteralPath $new -Encoding UTF8
            (Get-Item -LiteralPath $old).LastWriteTime = (Get-Date).AddHours(-3)
            (Get-Item -LiteralPath $new).LastWriteTime = (Get-Date).AddHours(-1)

            $result = Get-LastMaintenanceLogSummary -Directory $script:tempDir

            $result.LogPath | Should -Be $new
            $result.ExitCode | Should -Be 21
            $result.CompletedAt | Should -Be ([datetime]'2026-11-20 18:00:00')
            $result.Complete | Should -Be $false
            $result.Incomplete | Should -Be $true
            $result.Damaged | Should -Be $false
        }

        It 'nutzt bei fehlender Kopfzeile das Erstellungsdatum der Datei' {
            $path = Join-Path $script:tempDir 'WinMaintenance_2026-11-21.log'
            'abgebrochene Zeile ohne Kopf und Zusammenfassung' | Set-Content -LiteralPath $path -Encoding UTF8
            $created = [datetime]'2026-11-21 07:30:00'
            [IO.File]::SetCreationTime($path, $created)
            (Get-Item -LiteralPath $path).LastWriteTime = (Get-Date)

            $result = Get-LastMaintenanceLogSummary -Directory $script:tempDir

            $result.ExitCode | Should -Be 21
            $result.CompletedAt | Should -Be $created
            $result.Complete | Should -Be $false
            $result.Incomplete | Should -Be $true
            $result.Damaged | Should -Be $true
        }

        It 'ignoriert Startfehler-Protokolle bei der Auswertung' {
            $run = Join-Path $script:tempDir 'WinMaintenance_2026-11-20.log'
            @(
                '=== Windows-Wartung V0.38.2 gestartet: 2026-11-20 18:00:00 ==='
                '=== Zusammenfassung | 2026-11-20 18:05:00 ==='
                'Vollwartung ohne Fehler abgeschlossen in 00:05:00.'
            ) | Set-Content -LiteralPath $run -Encoding UTF8
            $failure = Join-Path $script:tempDir 'WinMaintenance_2026-11-21_090000_Startfehler.log'
            '2026-11-21 09:00:00 Startfehler: UAC-Erhoehung abgebrochen' |
                Set-Content -LiteralPath $failure -Encoding UTF8
            (Get-Item -LiteralPath $run).LastWriteTime = (Get-Date).AddHours(-2)
            (Get-Item -LiteralPath $failure).LastWriteTime = (Get-Date).AddHours(-1)

            $result = Get-LastMaintenanceLogSummary -Directory $script:tempDir

            $result.LogPath | Should -Be $run
            $result.ExitCode | Should -Be 0
            $result.Complete | Should -Be $true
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

    It 'nennt bei unvollstaendiger Logdatei den Code 21 und den Abbruchhinweis' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains('Error-Code 21 beendet (Logdatei unvollstaendig, Lauf vermutlich abgebrochen)') | Should -Be $true
        $scriptText.Contains('war anscheinend nicht erfolgreich, die Logdatei ist stark beschaedigt und unvollstaendig') | Should -Be $true
    }
}

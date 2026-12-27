# Pester-Tests fuer den Watchdog-Modus des Moduls.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Der Zustand liegt im Modulscope; die Signaldatei wird ueber -SignalPath
# geprueft, damit kein prozessweiter Umgebungswert gesetzt werden muss.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

Describe 'Modul: Watchdog-Modus' {

    InModuleScope WinMaintenance {

        BeforeEach {
            $script:MaintenanceWatchdogDisabled = $false
        }

        AfterEach {
            $script:MaintenanceWatchdogDisabled = $false
        }

        It 'ist standardmaessig aktiv' {
            (Test-MaintenanceWatchdogDisabled -SignalPath '') | Should -Be $false
        }

        It 'liest den Zustand aus der Signaldatei' {
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_watchdog_' + [guid]::NewGuid().ToString('N') + '.txt')
            try {
                Set-Content -LiteralPath $path -Value '1' -Encoding Ascii
                (Test-MaintenanceWatchdogDisabled -SignalPath $path) | Should -Be $true

                Set-Content -LiteralPath $path -Value '0' -Encoding Ascii
                (Test-MaintenanceWatchdogDisabled -SignalPath $path) | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }
        }

        It 'faellt ohne Signaldatei auf den Modulzustand zurueck' {
            $script:MaintenanceWatchdogDisabled = $true
            (Test-MaintenanceWatchdogDisabled -SignalPath '') | Should -Be $true
        }

        It 'unterdrueckt den Timeout eines externen Befehls' {
            $script:MaintenanceWatchdogDisabled = $true

            $result = Invoke-ExternalCommandWithTimeout -FilePath 'powershell.exe' `
                -ArgumentList @('-NoProfile', '-Command', 'Start-Sleep -Seconds 2; exit 0') `
                -TimeoutMinutes 0.01 -GraceSeconds 1 -StepName 'Test'

            $result.Completed | Should -Be $true
            $result.TimedOut | Should -Be $false
        }

        It 'dekodiert die Kindausgabe mit expliziter StandardOutputEncoding' {
            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_encoding_' + [guid]::NewGuid().ToString('N') + '.log')
            $expected = 'Änderung übersprungen'
            $enginePath = (Get-Process -Id $PID).Path
            $engineLiteral = $enginePath.Replace("'", "''")
            $childCommand = "[Console]::OutputEncoding = New-Object Text.UTF8Encoding(`$false); [Console]::Out.WriteLine('$expected')"
            try {
                $result = Invoke-ExternalCommandWithTimeout -FilePath $engineLiteral `
                    -ArgumentList @('-NoProfile', '-Command', $childCommand) `
                    -TimeoutMinutes 1 -StepName 'Test' -LogPath $logPath `
                    -StandardOutputEncoding ([Text.Encoding]::UTF8)

                $result.Completed | Should -Be $true
                $log = [IO.File]::ReadAllText($logPath, [Text.Encoding]::UTF8)
                $log.Contains($expected) | Should -Be $true
                $log.Contains([char]0xFFFD) | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

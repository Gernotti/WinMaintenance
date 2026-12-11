# Pester-Tests fuer Abbruchsignal und Bereinigung verwaister
# Benutzerkontext-Prozesse (Lauf 10.12.2026: Spiele-Launcher liefen nach dem
# Schliessen des PowerShell-Fensters weiter).

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

Describe 'Get-MaintenanceAbortStage' {

    InModuleScope WinMaintenance {

        It 'liest die Stufe aus der Signaldatei und begrenzt sie auf 0 bis 4' {
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_abort_' + [guid]::NewGuid().ToString('N') + '.txt')
            try {
                Set-Content -LiteralPath $path -Value '3' -Encoding Ascii
                Get-MaintenanceAbortStage -AbortSignalPath $path | Should -Be 3

                Set-Content -LiteralPath $path -Value '9' -Encoding Ascii
                Get-MaintenanceAbortStage -AbortSignalPath $path | Should -Be 4

                Set-Content -LiteralPath $path -Value '0' -Encoding Ascii
                Get-MaintenanceAbortStage -AbortSignalPath $path | Should -Be 0
            }
            finally {
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert 0 ohne Signaldatei' {
            Get-MaintenanceAbortStage -AbortSignalPath (Join-Path ([IO.Path]::GetTempPath()) ('wmint_missing_' + [guid]::NewGuid().ToString('N') + '.txt')) | Should -Be 0
            Get-MaintenanceAbortStage -AbortSignalPath '' | Should -Be 0
        }
    }
}

Describe 'Stop-MaintenanceContextProcess' {

    InModuleScope WinMaintenance {

        It 'beendet den Prozessbaum aus der PID-Datei und entfernt die Datei' {
            $runId = 'test' + [guid]::NewGuid().ToString('N')
            $pidFile = Join-Path $env:TEMP ('WinMaintenance_ContextPid_' + $runId + '_' + [guid]::NewGuid().ToString('N') + '.pid')
            $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') `
                -ArgumentList @('-NoProfile', '-Command', 'Start-Sleep -Seconds 60') `
                -WindowStyle Hidden -PassThru

            try {
                Set-Content -LiteralPath $pidFile -Value $process.Id -Encoding Ascii

                $result = Stop-MaintenanceContextProcess -RunId $runId -MaxAttempts 1 -DelayMilliseconds 0

                $result.Killed | Should -BeGreaterOrEqual 1
                (Test-Path -LiteralPath $pidFile) | Should -Be $false
                $null = $process.WaitForExit(5000)
                $process.HasExited | Should -Be $true
            }
            finally {
                if (-not $process.HasExited) {
                    try { $process.Kill() } catch { Write-Verbose "Testprozess nicht beendbar: $($_.Exception.Message)" }
                }
                Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'laesst fremde Laufkennungen unangetastet' {
            $runId = 'test' + [guid]::NewGuid().ToString('N')
            $foreignPidFile = Join-Path $env:TEMP ('WinMaintenance_ContextPid_foreign_' + [guid]::NewGuid().ToString('N') + '.pid')
            try {
                Set-Content -LiteralPath $foreignPidFile -Value '999999' -Encoding Ascii

                $result = Stop-MaintenanceContextProcess -RunId $runId -MaxAttempts 1 -DelayMilliseconds 0

                $result.Killed | Should -Be 0
                (Test-Path -LiteralPath $foreignPidFile) | Should -Be $true
            }
            finally {
                Remove-Item -LiteralPath $foreignPidFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

# Pester-Tests fuer den fensterlosen Start des Benutzerkontext-Laufs.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Hintergrund (Messung 14.11.2026): Ist Windows Terminal als Standardterminal
# eingerichtet, zeigt Windows fuer den Kindprozess einer Aufgabe trotz
# 'powershell -WindowStyle Hidden' ein leeres Terminalfenster. Der Store-Schritt
# lief dadurch 44 Sekunden mit sichtbarem Fenster. 'conhost.exe --headless'
# startet dieselbe Konsole ohne Fenster.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Get-ContextTaskAction (fensterloser Benutzerkontext-Lauf)' {

    InModuleScope WinMaintenance {

        It 'startet ueber conhost --headless, wenn verfuegbar' {
            $conhost = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conhost_' + [guid]::NewGuid().ToString('N') + '.exe')
            New-Item -ItemType File -Path $conhost -Force | Out-Null
            try {
                $action = Get-ContextTaskAction `
                    -PowerShellPath 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' `
                    -WrapperPath 'C:\Temp\invoke.ps1' `
                    -ConHostPath $conhost `
                    -BuildNumber 22621

                $action.Path | Should -Be $conhost
                $action.Arguments | Should -Match '^--headless "C:\\Windows\\System32\\WindowsPowerShell\\v1\.0\\powershell\.exe" -NoProfile -ExecutionPolicy Bypass -File "C:\\Temp\\invoke\.ps1"$'
            }
            finally {
                Remove-Item -LiteralPath $conhost -Force -ErrorAction SilentlyContinue
            }
        }

        It 'quotet einen Wrapperpfad mit Leerzeichen' {
            $conhost = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conhost_' + [guid]::NewGuid().ToString('N') + '.exe')
            New-Item -ItemType File -Path $conhost -Force | Out-Null
            try {
                $action = Get-ContextTaskAction `
                    -PowerShellPath 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' `
                    -WrapperPath 'C:\Users\Test User\AppData\Local\Temp\WinMaintenance_1\invoke.ps1' `
                    -ConHostPath $conhost `
                    -BuildNumber 22621

                $action.Arguments | Should -Match '-File "C:\\Users\\Test User\\AppData\\Local\\Temp\\WinMaintenance_1\\invoke\.ps1"$'
            }
            finally {
                Remove-Item -LiteralPath $conhost -Force -ErrorAction SilentlyContinue
            }
        }

        It 'faellt ohne conhost auf powershell -WindowStyle Hidden zurueck' {
            $missing = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conhost_' + [guid]::NewGuid().ToString('N') + '.exe')

            $action = Get-ContextTaskAction `
                -PowerShellPath 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' `
                -WrapperPath 'C:\Temp\invoke.ps1' `
                -ConHostPath $missing `
                -BuildNumber 22621

            $action.Path | Should -Be 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
            $action.Arguments | Should -Match '^-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\\Temp\\invoke\.ps1"$'
        }

        It 'nutzt vor Windows 10 1809 kein conhost --headless' {
            $conhost = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conhost_' + [guid]::NewGuid().ToString('N') + '.exe')
            New-Item -ItemType File -Path $conhost -Force | Out-Null
            try {
                $action = Get-ContextTaskAction `
                    -PowerShellPath 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' `
                    -WrapperPath 'C:\Temp\invoke.ps1' `
                    -ConHostPath $conhost `
                    -BuildNumber 17134

                $action.Path | Should -Be 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
                $action.Arguments | Should -Match '^-NoProfile -WindowStyle Hidden'
            }
            finally {
                Remove-Item -LiteralPath $conhost -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

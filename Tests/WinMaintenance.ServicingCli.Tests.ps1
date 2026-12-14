# Pester-Tests fuer den Schalter -TestServicing (nur Servicing-Erkennung).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Die Tests starten das Skript in einem Kindprozess, weil -TestServicing mit
# exit endet. Der echte Servicing-Stack wird ueber die vorhandenen Testhaken
# (WINMAINTENANCE_TEST_SERVICING_ACTIVE/IDLE) ersetzt.

Describe '-TestServicing (nur Erkennung)' {

    It 'antwortet mit Exit 0, wenn der Stack inaktiv ist' {
        $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Scripts\WinMaintenance.ps1'
        $env:WINMAINTENANCE_TEST_SERVICING_IDLE = '1'
        $env:WINMAINTENANCE_TEST_SERVICING_ACTIVE = $null
        try {
            $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -TestServicing
            $exitCode = $LASTEXITCODE
        }
        finally {
            $env:WINMAINTENANCE_TEST_SERVICING_IDLE = $null
        }

        $exitCode | Should -Be 0
        ($output -join ' ') | Should -Match 'Servicing-Pruefung'
        ($output -join ' ') | Should -Match 'inaktiv'
    }

    It 'antwortet mit Exit 91 und nennt die Sperre, wenn Servicing aktiv ist' {
        $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Scripts\WinMaintenance.ps1'
        $env:WINMAINTENANCE_TEST_SERVICING_ACTIVE = '1'
        $env:WINMAINTENANCE_TEST_SERVICING_IDLE = $null
        try {
            $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -TestServicing
            $exitCode = $LASTEXITCODE
        }
        finally {
            $env:WINMAINTENANCE_TEST_SERVICING_ACTIVE = $null
        }

        $exitCode | Should -Be 91
        ($output -join ' ') | Should -Match 'aktiv'
        ($output -join ' ') | Should -Match 'Sperre: Testkontext: Servicing aktiv'
    }

    It 'liefert mit -Json ein auswertbares Objekt' {
        $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Scripts\WinMaintenance.ps1'
        $env:WINMAINTENANCE_TEST_SERVICING_ACTIVE = '1'
        try {
            $json = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -TestServicing -Json
            $exitCode = $LASTEXITCODE
        }
        finally {
            $env:WINMAINTENANCE_TEST_SERVICING_ACTIVE = $null
        }

        $exitCode | Should -Be 91
        $state = ($json -join [Environment]::NewLine) | ConvertFrom-Json
        $state.Active | Should -BeTrue
        @($state.Reasons).Count | Should -BeGreaterThan 0
        $state.ActivityWindowMinutes | Should -Be 15
    }

    It 'respektiert -ActivityWindowMinutes in der Ausgabe' {
        $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Scripts\WinMaintenance.ps1'
        $env:WINMAINTENANCE_TEST_SERVICING_IDLE = '1'
        try {
            $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -TestServicing -ActivityWindowMinutes 30
        }
        finally {
            $env:WINMAINTENANCE_TEST_SERVICING_IDLE = $null
        }

        ($output -join ' ') | Should -Match 'Fenster 30 min'
    }
}

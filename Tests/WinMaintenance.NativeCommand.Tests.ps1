# Pester-Tests fuer die zentralen Helfer fuer externe Werkzeuge.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Windows PowerShell 5.1 macht aus einer native stderr-Zeile bei
# $ErrorActionPreference='Stop' eine abbrechende Ausnahme. Beide Helfer
# muessen das verhindern und den Exit-Code erhalten.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Write-NativeCommandOutput' {

    InModuleScope WinMaintenance {

        It 'schreibt stdout und stderr als Text, ohne bei Stop abzubrechen' {
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_native_' + [guid]::NewGuid().ToString('N') + '.log')
            $previousErrorAction = $ErrorActionPreference

            try {
                $ErrorActionPreference = 'Stop'
                $thrown = $null
                try {
                    Write-NativeCommandOutput -FilePath 'cmd.exe' -LogPath $logFile -ArgumentList @(
                        '/c', 'echo out-line & echo err-line 1>&2'
                    )
                }
                catch {
                    $thrown = $_.Exception.Message
                }

                $thrown | Should -BeNullOrEmpty
                $text = Get-Content -LiteralPath $logFile -Raw
                $text | Should -Match 'out-line'
                $text | Should -Match 'err-line'
                $text | Should -Not -Match 'NativeCommandError'
                $ErrorActionPreference | Should -Be 'Stop'
            }
            finally {
                $ErrorActionPreference = $previousErrorAction
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
        It 'gibt mit -PassThru dieselben Zeilen zurueck, die im Log landen' {
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_native_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $lines = @(Write-NativeCommandOutput -FilePath 'cmd.exe' -LogPath $logFile -PassThru -ArgumentList @(
                        '/c', 'echo erste-zeile & echo zweite-zeile'
                    ))

                ($lines -join [Environment]::NewLine) | Should -Match 'erste-zeile'
                ($lines -join [Environment]::NewLine) | Should -Match 'zweite-zeile'
                $text = Get-Content -LiteralPath $logFile -Raw
                $text | Should -Match 'erste-zeile'
                $text | Should -Match 'zweite-zeile'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Get-NativeCommandOutput' {

    InModuleScope WinMaintenance {

        It 'liefert stdout und stderr als Text und behaelt den Exit-Code' {
            $previousErrorAction = $ErrorActionPreference

            try {
                $ErrorActionPreference = 'Stop'
                $thrown = $null
                $output = @()
                try {
                    $output = @(Get-NativeCommandOutput -FilePath 'cmd.exe' -ArgumentList @(
                            '/c', 'echo out-line & echo err-line 1>&2 & exit /b 3'
                        ))
                }
                catch {
                    $thrown = $_.Exception.Message
                }

                $thrown | Should -BeNullOrEmpty
                ($output -join [Environment]::NewLine) | Should -Match 'out-line'
                ($output -join [Environment]::NewLine) | Should -Match 'err-line'
                ($output[0] -is [string]) | Should -Be $true
                $LASTEXITCODE | Should -Be 3
                $ErrorActionPreference | Should -Be 'Stop'
            }
            finally {
                $ErrorActionPreference = $previousErrorAction
            }
        }

        It 'uebergibt -InputObject an die Standardeingabe' {
            $previousErrorAction = $ErrorActionPreference

            try {
                $ErrorActionPreference = 'Stop'
                $thrown = $null
                $output = @()
                try {
                    $output = @(Get-NativeCommandOutput -FilePath 'cmd.exe' -ArgumentList @('/c', 'more') -InputObject 'eingabe')
                }
                catch {
                    $thrown = $_.Exception.Message
                }

                $thrown | Should -BeNullOrEmpty
                ($output -join [Environment]::NewLine) | Should -Match 'eingabe'
            }
            finally {
                $ErrorActionPreference = $previousErrorAction
            }
        }
    }
}

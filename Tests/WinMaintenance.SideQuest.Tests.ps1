# Unit-Tests fuer die SideQuest-Aktualisierung ueber das offizielle
# GitHub-Release (Get-SideQuestInstallation, Update-SideQuest), kompatibel mit
# Pester 6 unter Windows PowerShell 5.1 und PowerShell 7. Netzwerk, Setup,
# Prozesse und Ereignisprotokoll werden simuliert.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Get-SideQuestInstallation' {

    InModuleScope WinMaintenance {

        It 'liest Version und Pfad aus der Uninstall-Registrierung' {
            $installDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_sq_inst_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $installDir -Force | Out-Null
            try {
                $script:sqTestInstallDir = $installDir
                Mock Get-ItemProperty {
                    [pscustomobject]@{
                        DisplayName = 'SideQuest'
                        DisplayVersion = '1.5.0'
                        InstallLocation = $script:sqTestInstallDir
                    }
                }

                $result = Get-SideQuestInstallation

                $null -ne $result | Should -Be $true
                $result.Version.ToString() | Should -Be ([version]'1.5.0').ToString()
                $result.InstallDir | Should -Be $installDir
            }
            finally {
                Remove-Item -LiteralPath $installDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert im Integrationstest nichts' {
            $previous = $env:WINMAINTENANCE_TEST_GAME_LAUNCHERS
            $env:WINMAINTENANCE_TEST_GAME_LAUNCHERS = '1'
            try {
                $result = Get-SideQuestInstallation
                $null -eq $result | Should -Be $true
            }
            finally {
                $env:WINMAINTENANCE_TEST_GAME_LAUNCHERS = $previous
            }
        }
    }
}

Describe 'Update-SideQuest' {

    InModuleScope WinMaintenance {

        BeforeEach {
            $script:sqLog = Join-Path ([IO.Path]::GetTempPath()) ('wmint_sq_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:sqEvents = New-Object System.Collections.ArrayList
            $script:sqStartCalls = New-Object System.Collections.ArrayList
            $script:sqRunning = $false
            $script:sqInstallCalls = 0
            $script:sqInstallation = [pscustomobject]@{ Version = [version]'1.5.0'; InstallDir = 'C:\Test\SideQuest' }
            $script:sqAfterInstallation = [pscustomobject]@{ Version = [version]'1.6.0'; InstallDir = 'C:\Test\SideQuest' }
            $script:sqSetupExitCode = 0
            $script:sqPayload = [Text.Encoding]::UTF8.GetBytes('sidequest-setup-testdaten')
            $sha512 = [System.Security.Cryptography.SHA512]::Create()
            try {
                $script:sqSha = [Convert]::ToBase64String($sha512.ComputeHash($script:sqPayload))
            }
            finally {
                $sha512.Dispose()
            }
            $script:sqRelease = [pscustomobject]@{
                tag_name = 'v1.6.0'
                assets = @(
                    [pscustomobject]@{ name = 'SideQuest-Setup-1.6.0-x64-win.exe'; browser_download_url = 'https://example.invalid/SideQuest-Setup-1.6.0-x64-win.exe' },
                    [pscustomobject]@{ name = 'latest.yml'; browser_download_url = 'https://example.invalid/latest.yml' }
                )
            }

            Mock Write-MaintenanceEvent {
                param($Message, $EventID, $Type)
                $script:sqEvents.Add([pscustomobject]@{ Message = [string]$Message; EventID = $EventID; Type = $Type }) | Out-Null
            }
            Mock Write-Warning { }
            Mock Get-SideQuestInstallation {
                $script:sqInstallCalls++
                if ($script:sqInstallCalls -le 1) { return $script:sqInstallation }
                return $script:sqAfterInstallation
            }
            Mock Get-Process {
                if ($script:sqRunning) { [pscustomobject]@{ ProcessName = 'SideQuest' } } else { @() }
            }
            Mock Invoke-RestMethod { $script:sqRelease }
            Mock Invoke-WebRequest {
                param($Uri, $OutFile)
                $text = [string]$Uri
                if ($text -like '*latest.yml') {
                    return [pscustomobject]@{ Content = "version: 1.6.0`nsha512: $script:sqSha`n" }
                }
                if ($null -ne $OutFile) {
                    [IO.File]::WriteAllBytes($OutFile, $script:sqPayload)
                    return
                }
                return [pscustomobject]@{ Content = '' }
            }
            Mock Start-Process {
                param($FilePath, $ArgumentList)
                $script:sqStartCalls.Add([pscustomobject]@{
                        FilePath = [string]$FilePath
                        Arguments = (@($ArgumentList) -join ' ')
                    }) | Out-Null
                return [pscustomobject]@{ ExitCode = [int]$script:sqSetupExitCode }
            }
        }

        AfterEach {
            Remove-Item -LiteralPath $script:sqLog -Force -ErrorAction SilentlyContinue
        }

        It 'laedt das Setup, prueft die SHA-512 aus latest.yml und installiert still mit /S' {
            $result = Update-SideQuest -LogPath $script:sqLog

            $result.Status | Should -Be 'aktualisiert'
            $result.Version | Should -Be '1.6.0'
            $script:sqStartCalls.Count | Should -Be 1
            (Split-Path -Leaf $script:sqStartCalls[0].FilePath) | Should -Be 'SideQuest-Setup-1.6.0-x64-win.exe'
            $script:sqStartCalls[0].Arguments | Should -Be '/S'
            $log = Get-Content -LiteralPath $script:sqLog -Raw
            $log | Should -Match 'SHA-512 des Setups geprueft'
            $log | Should -Match 'auf 1\.6\.0 aktualisiert'
            @($script:sqEvents | Where-Object { $_.EventID -eq 10805 }).Count | Should -Be 0
        }

        It 'verweigert die Installation bei falscher SHA-512' {
            $script:sqSha = [Convert]::ToBase64String([byte[]](1..64))

            $result = Update-SideQuest -LogPath $script:sqLog

            $result.Status | Should -Be 'fehlgeschlagen'
            $result.Reason | Should -Match 'SHA-512 ungueltig'
            $script:sqStartCalls.Count | Should -Be 0
            $warnings = @($script:sqEvents | Where-Object { $_.EventID -eq 10805 })
            $warnings.Count | Should -Be 1
            $warnings[0].Message | Should -Match 'SHA-512'
        }

        It 'ueberspringt bei laufendem SideQuest mit Warnung' {
            $script:sqRunning = $true

            $result = Update-SideQuest -LogPath $script:sqLog

            $result.Status | Should -Be 'uebersprungen'
            $result.Reason | Should -Match 'laeuft'
            Should -Invoke Invoke-RestMethod -Times 0 -Exactly
            @($script:sqEvents | Where-Object { $_.EventID -eq 10805 -and $_.Message -match 'laeuft' }).Count | Should -Be 1
        }

        It 'ueberspringt ohne Installation still' {
            Mock Get-SideQuestInstallation { $null }

            $result = Update-SideQuest -LogPath $script:sqLog

            $result.Status | Should -Be 'uebersprungen'
            $result.Reason | Should -Match 'nicht installiert'
            Should -Invoke Invoke-RestMethod -Times 0 -Exactly
            @($script:sqEvents | Where-Object { $_.EventID -eq 10805 }).Count | Should -Be 0
        }

        It 'meldet bereits aktuelle Installation ohne Download' {
            $script:sqRelease.tag_name = 'v1.5.0'

            $result = Update-SideQuest -LogPath $script:sqLog

            $result.Status | Should -Be 'aktuell'
            $script:sqStartCalls.Count | Should -Be 0
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        }

        It 'meldet einen fehlenden latest.yml-Eintrag als Warnung ohne Ausfuehrung' {
            $script:sqRelease.assets = @(
                [pscustomobject]@{ name = 'SideQuest-Setup-1.6.0-x64-win.exe'; browser_download_url = 'https://example.invalid/SideQuest-Setup-1.6.0-x64-win.exe' }
            )

            $result = Update-SideQuest -LogPath $script:sqLog

            $result.Status | Should -Be 'fehlgeschlagen'
            $result.Reason | Should -Match 'latest.yml fehlt'
            $script:sqStartCalls.Count | Should -Be 0
        }

        It 'meldet eine fehlgeschlagene Release-Abfrage als Warnung' {
            Mock Invoke-RestMethod { throw 'GitHub nicht erreichbar' }

            $result = Update-SideQuest -LogPath $script:sqLog

            $result.Status | Should -Be 'fehlgeschlagen'
            $result.Reason | Should -Match 'Release-Abfrage fehlgeschlagen'
            @($script:sqEvents | Where-Object { $_.EventID -eq 10805 }).Count | Should -Be 1
        }

        It 'meldet einen anderen Setup-Exit-Code als Warnung' {
            $script:sqSetupExitCode = 2

            $result = Update-SideQuest -LogPath $script:sqLog

            $result.Status | Should -Be 'fehlgeschlagen'
            $result.Reason | Should -Match 'Exit-Code 2'
            @($script:sqEvents | Where-Object { $_.EventID -eq 10805 }).Count | Should -Be 1
        }

        It 'liefert bei -WhatIf ein Abbruchobjekt ohne Abfrage' {
            $result = Update-SideQuest -LogPath $script:sqLog -WhatIf

            $result.Status | Should -Be 'abgebrochen'
            Should -Invoke Invoke-RestMethod -Times 0 -Exactly
        }
    }
}

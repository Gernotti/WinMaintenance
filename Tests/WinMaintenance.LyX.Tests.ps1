# Pester-Tests fuer die LyX-Aktualisierung in Schritt 9.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Es wird kein echtes Setup ausgefuehrt und nichts heruntergeladen.
# Registry, HTTP, Start-Process und Authenticode sind gemockt; Dateien liegen
# in temporaeren Ordnern.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

Describe 'Get-LyXInstallation' {

    InModuleScope WinMaintenance {

        It 'liest Pfad und Version aus dem Deinstallationseintrag' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_lyx_' + [guid]::NewGuid().ToString('N'))
            $bin = Join-Path $root 'bin'
            New-Item -ItemType Directory -Path $bin -Force | Out-Null
            $exe = Join-Path $bin 'LyX.exe'
            Set-Content -LiteralPath $exe -Value 'dummy' -Encoding Ascii
            try {
                Mock Get-ItemProperty {
                    [pscustomobject]@{
                        DisplayName = 'LyX 2.5.0'
                        DisplayVersion = '2.5.0'
                        InstallLocation = $root
                        Publisher = 'LyX Team'
                    }
                }

                $result = Get-LyXInstallation

                $result.InstallPath | Should -Be $root
                $result.ExePath | Should -Be $exe
                $result.Version | Should -Not -BeNullOrEmpty
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert im Integrationstest nichts' {
            $previous = $env:WINMAINTENANCE_TEST_LYX
            $env:WINMAINTENANCE_TEST_LYX = '1'
            try {
                Get-LyXInstallation | Should -BeNullOrEmpty
            }
            finally {
                $env:WINMAINTENANCE_TEST_LYX = $previous
            }
        }
    }
}

Describe 'Get-LyXRelease' {

    InModuleScope WinMaintenance {

        It 'liest Version und 64-Bit-Installer von der Downloadseite' {
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    Content = '<p>The current LyX release (version 2.5.3)</p><a href="https://example.invalid/LyX-253-Installer-1-x64.exe">Windows Installer (64 bit)</a>'
                }
            }

            $release = Get-LyXRelease

            $release.Version | Should -Be '2.5.3'
            $release.DownloadUrl | Should -Be 'https://example.invalid/LyX-253-Installer-1-x64.exe'
        }

        It 'meldet einen Fehler, wenn die Seite keine Version nennt' {
            Mock Invoke-WebRequest { [pscustomobject]@{ Content = '<html>kein Release</html>' } }

            $message = ''
            try { Get-LyXRelease } catch { $message = $_.Exception.Message }
            $message | Should -Match 'keine aktuelle Version'
        }
    }
}

Describe 'Invoke-LyXUpdate' {

    InModuleScope WinMaintenance {

        BeforeEach {
            Mock Get-MaintenanceTempRoot { [IO.Path]::GetTempPath() }
        }

        It 'meldet eine fehlende Installation' {
            Mock Get-LyXInstallation { $null }

            $result = Invoke-LyXUpdate -LogPath ((Join-Path ([IO.Path]::GetTempPath()) ('wmint_lyx_' + [guid]::NewGuid().ToString('N') + '.log')))

            $result.Status | Should -Be 'nicht installiert'
        }

        It 'ueberspringt bei laufendem LyX' {
            Mock Get-LyXInstallation {
                [pscustomobject]@{ InstallPath = 'C:\LaTeX\LyX'; ExePath = 'C:\LaTeX\LyX\bin\LyX.exe'; Version = '2.5.0' }
            }
            Mock Get-Process { @([pscustomobject]@{ ProcessName = 'LyX' }) }
            Mock Get-LyXRelease { throw 'darf nicht abgefragt werden' }

            $result = Invoke-LyXUpdate -LogPath ((Join-Path ([IO.Path]::GetTempPath()) ('wmint_lyx_' + [guid]::NewGuid().ToString('N') + '.log')))

            $result.Status | Should -Be 'uebersprungen'
        }

        It 'laesst eine bereits aktuelle Installation unveraendert' {
            Mock Get-LyXInstallation {
                [pscustomobject]@{ InstallPath = 'C:\LaTeX\LyX'; ExePath = 'C:\LaTeX\LyX\bin\LyX.exe'; Version = '2.5.3' }
            }
            Mock Get-Process { @() }
            Mock Get-LyXRelease { [pscustomobject]@{ Version = '2.5.3'; DownloadUrl = 'https://example.invalid/LyX-253.exe' } }
            Mock Invoke-WebRequest { }
            Mock Start-Process { }

            $result = Invoke-LyXUpdate -LogPath ((Join-Path ([IO.Path]::GetTempPath()) ('wmint_lyx_' + [guid]::NewGuid().ToString('N') + '.log')))

            $result.Status | Should -Be 'aktuell'
            Should -Invoke Invoke-WebRequest -Times 0 -Exactly
            Should -Invoke Start-Process -Times 0 -Exactly
        }

        It 'meldet ein fehlendes Netz als offline statt als Fehler' {
            Mock Get-LyXInstallation {
                [pscustomobject]@{ InstallPath = 'C:\LaTeX\LyX'; ExePath = 'C:\LaTeX\LyX\bin\LyX.exe'; Version = '2.5.0' }
            }
            Mock Get-Process { @() }
            Mock Get-LyXRelease { throw 'kein Netz' }

            $result = Invoke-LyXUpdate -LogPath ((Join-Path ([IO.Path]::GetTempPath()) ('wmint_lyx_' + [guid]::NewGuid().ToString('N') + '.log')))

            $result.Status | Should -Be 'offline'
            $result.Message | Should -Match 'offline'
        }

        It 'ueberspringt im eingeschraenkten Modus ein Update ausserhalb des Benutzerprofils ohne Download und UAC' {
            Mock Get-LyXInstallation {
                [pscustomobject]@{ InstallPath = 'C:\LaTeX\LyX'; ExePath = 'C:\LaTeX\LyX\bin\LyX.exe'; Version = '2.5.0' }
            }
            Mock Get-Process { @() }
            Mock Get-LyXRelease { [pscustomobject]@{ Version = '2.5.3'; DownloadUrl = 'https://example.invalid/LyX-253-Installer-1-x64.exe' } }
            Mock Test-IsElevated { $false }
            Mock Invoke-WebRequest { }
            Mock Start-Process { }
            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_lyx_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $result = Invoke-LyXUpdate -RestrictedMode -LogPath $log

                $result.Status | Should -Be 'erhoeht-erforderlich'
                $result.Message | Should -Match '2\.5\.3'
                Should -Invoke Invoke-WebRequest -Times 0 -Exactly
                Should -Invoke Start-Process -Times 0 -Exactly
                (Get-Content -LiteralPath $log -Raw) | Should -Match 'ohne Download uebersprungen'
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'laedt und installiert den NSIS-Installer still mit Zielordner' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_lyx_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path (Join-Path $root 'bin') -Force | Out-Null
            $exe = Join-Path $root 'bin\LyX.exe'
            Set-Content -LiteralPath $exe -Value 'dummy' -Encoding Ascii
            $script:lyxCalls = 0
            Mock Get-LyXInstallation {
                $script:lyxCalls++
                if ($script:lyxCalls -eq 1) {
                    return [pscustomobject]@{ InstallPath = $root; ExePath = $exe; Version = '2.5.0' }
                }
                return [pscustomobject]@{ InstallPath = $root; ExePath = $exe; Version = '2.5.3' }
            }
            Mock Get-Process { @() }
            Mock Get-LyXRelease { [pscustomobject]@{ Version = '2.5.3'; DownloadUrl = 'https://example.invalid/LyX-253-Installer-1-x64.exe' } }
            Mock Invoke-WebRequest { [IO.File]::WriteAllBytes($OutFile, [Text.Encoding]::UTF8.GetBytes('dummyinstaller')) }
            Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'NotSigned' } }
            Mock Test-IsElevated { $true }
            $script:lyxArguments = ''
            $script:lyxVerb = ''
            Mock Start-Process {
                $script:lyxArguments = $ArgumentList
                $script:lyxVerb = $Verb
                [pscustomobject]@{ ExitCode = 0 }
            }
            $log = Join-Path $root 'lyx.log'
            try {
                $result = Invoke-LyXUpdate -LogPath $log

                $result.Status | Should -Be 'aktualisiert'
                $result.Version | Should -Be '2.5.3'
                $script:lyxArguments | Should -Match '/S /D='
                $script:lyxArguments | Should -Not -Match '"'
                $script:lyxVerb | Should -BeNullOrEmpty
                (Get-Content -LiteralPath $log -Raw) | Should -Match 'SHA-256'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet einen fehlgeschlagenen Setup-Exit-Code als Fehler' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_lyx_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path (Join-Path $root 'bin') -Force | Out-Null
            $exe = Join-Path $root 'bin\LyX.exe'
            Set-Content -LiteralPath $exe -Value 'dummy' -Encoding Ascii
            Mock Get-LyXInstallation {
                [pscustomobject]@{ InstallPath = $root; ExePath = $exe; Version = '2.5.0' }
            }
            Mock Get-Process { @() }
            Mock Get-LyXRelease { [pscustomobject]@{ Version = '2.5.3'; DownloadUrl = 'https://example.invalid/LyX-253-Installer-1-x64.exe' } }
            Mock Invoke-WebRequest { [IO.File]::WriteAllBytes($OutFile, [Text.Encoding]::UTF8.GetBytes('dummyinstaller')) }
            Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'NotSigned' } }
            Mock Test-IsElevated { $true }
            Mock Start-Process { [pscustomobject]@{ ExitCode = 2 } }
            $log = Join-Path $root 'lyx.log'
            try {
                $message = ''
                try { Invoke-LyXUpdate -LogPath $log } catch { $message = $_.Exception.Message }
                $message | Should -Match 'Exit-Code 2'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-MikTexPackage mit LyX' {

    InModuleScope WinMaintenance {

        BeforeAll {
            function miktex {
                param(
                    [Parameter(ValueFromRemainingArguments = $true)]
                    [string[]]$Arguments
                )
                Write-Output ("Mock miktex: " + ($Arguments -join ' '))
            }
        }

        It 'fuehrt LyX als vierten Unterpunkt aus und meldet Fehler als Bit 8' {
            Mock Write-EventLog { }
            Mock Get-MikTexCommand { 'miktex' }
            Mock Test-MikTexSharedSetup { $true }
            Mock Test-IsElevated { $true }
            Mock miktex {
                $global:LASTEXITCODE = 0
                'Mock miktex'
            }
            Mock Get-LyXInstallation {
                [pscustomobject]@{ InstallPath = 'C:\LaTeX\LyX'; ExePath = 'C:\LaTeX\LyX\bin\LyX.exe'; Version = '2.5.0' }
            }
            Mock Invoke-LyXUpdate { throw 'LyX-Setup kaputt' }
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $true

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            try {
                $failure = $null
                $code = -1
                try {
                    Update-MikTexPackage -LogPath $logFile
                }
                catch {
                    $failure = $_.Exception.Message
                    $code = [int]$_.Exception.Data['MaintenanceExitCode']
                }

                $failure | Should -Match 'LyX'
                $code | Should -Be 8
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match '=== LyX \|'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 10706 }
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet eine aktuelle LyX-Installation im Unterpunkt als erledigt' {
            Mock Write-EventLog { }
            Mock Get-MikTexCommand { 'miktex' }
            Mock Test-MikTexSharedSetup { $true }
            Mock Test-IsElevated { $true }
            Mock miktex {
                $global:LASTEXITCODE = 0
                'Mock miktex'
            }
            Mock Get-LyXInstallation {
                [pscustomobject]@{ InstallPath = 'C:\LaTeX\LyX'; ExePath = 'C:\LaTeX\LyX\bin\LyX.exe'; Version = '2.5.3' }
            }
            Mock Invoke-LyXUpdate { [pscustomobject]@{ Status = 'aktuell'; Version = '2.5.3'; Message = 'LyX ist bereits aktuell (2.5.3).' } }
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $true

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            try {
                { Update-MikTexPackage -LogPath $logFile } | Should -Not -Throw
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match '=== LyX \|'
                $log | Should -Match 'LyX ist bereits aktuell'
                Should -Invoke Invoke-LyXUpdate -Times 1 -Exactly
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 10701 }
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet ein im eingeschraenkten Modus uebersprungenes LyX-Update als Warnung' {
            Mock Write-EventLog { }
            Mock Get-MikTexCommand { 'miktex' }
            Mock Test-MikTexSharedSetup { $false }
            Mock Test-IsElevated { $false }
            Mock miktex {
                $global:LASTEXITCODE = 0
                'Mock miktex'
            }
            Mock Get-LyXInstallation {
                [pscustomobject]@{ InstallPath = 'C:\LaTeX\LyX'; ExePath = 'C:\LaTeX\LyX\bin\LyX.exe'; Version = '2.5.0' }
            }
            Mock Invoke-LyXUpdate {
                [pscustomobject]@{
                    Status = 'erhoeht-erforderlich'
                    Version = '2.5.0'
                    Message = 'LyX-Update 2.5.3 verfuegbar - Installation ausserhalb des Benutzerprofils erfordert Administratorrechte und wird im eingeschraenkten Modus uebersprungen.'
                }
            }
            Mock Write-Warning { }
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $true

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            try {
                { Update-MikTexPackage -RestrictedMode -LogPath $logFile } | Should -Not -Throw
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'erfordert Administratorrechte'
                Should -Invoke Invoke-LyXUpdate -Times 1 -Exactly -ParameterFilter { $RestrictedMode -eq $true }
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 10705 }
                Should -Invoke Write-Warning -Times 1 -Exactly
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

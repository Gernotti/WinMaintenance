# Pester-Tests fuer Meta Horizon Link in Schritt 12.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Es wird kein Client gestartet und kein Spiel aktualisiert. Registry,
# Prozesse, HTTP und Start-Process sind gemockt; Manifeste liegen in
# temporaeren Ordnern.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

Describe 'Get-MetaHorizonCoreState' {

    InModuleScope WinMaintenance {

        It 'liest Version und VersionCode aus dem Client-Manifest' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_meta_' + [guid]::NewGuid().ToString('N'))
            $manifests = Join-Path $root 'Manifests'
            New-Item -ItemType Directory -Path $manifests -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $manifests 'oculus-client.json'),
                '{"version":"210.0.0.139.541","versionCode":1796423615}',
                (New-Object Text.UTF8Encoding($false)))
            try {
                $state = Get-MetaHorizonCoreState -InstallPath $root

                $state.Version | Should -Be '210.0.0.139.541'
                [string]$state.VersionCode | Should -Be '1796423615'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'faellt auf die Versionsdatei zurueck' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_meta_' + [guid]::NewGuid().ToString('N'))
            $clientDir = Join-Path $root 'Support\oculus-client'
            New-Item -ItemType Directory -Path $clientDir -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $clientDir 'version') -Value '32.1.1' -Encoding Ascii
            try {
                $state = Get-MetaHorizonCoreState -InstallPath $root

                $state.Version | Should -Be '32.1.1'
                $state.VersionCode | Should -BeNullOrEmpty
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Get-MetaHorizonLibraryApplication' {

    InModuleScope WinMaintenance {

        It 'liest installierte Anwendungen und ignoriert .mini-Dateien' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_meta_' + [guid]::NewGuid().ToString('N'))
            $manifests = Join-Path $root 'Software\Manifests'
            New-Item -ItemType Directory -Path $manifests -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $manifests 'oculus-dreamdeck.json'),
                '{"canonicalName":"oculus-dreamdeck","version":"1.3","versionCode":22,"appId":"123"}',
                (New-Object Text.UTF8Encoding($false)))
            [IO.File]::WriteAllText((Join-Path $manifests 'oculus-dreamdeck.mini.json'),
                '{"canonicalName":"mini","version":"0.1"}',
                (New-Object Text.UTF8Encoding($false)))
            [IO.File]::WriteAllText((Join-Path $manifests 'oculus-dreamdeck.json.mini'),
                '{"canonicalName":"mini2","version":"0.2"}',
                (New-Object Text.UTF8Encoding($false)))
            try {
                $apps = @(Get-MetaHorizonLibraryApplication -InstallPath $root)

                $apps.Count | Should -Be 1
                $apps[0].Name | Should -Be 'oculus-dreamdeck'
                $apps[0].Version | Should -Be '1.3'
                [string]$apps[0].VersionCode | Should -Be '22'
                $apps[0].InstallPath | Should -Be (Join-Path $root 'Software\Software\oculus-dreamdeck')
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Get-MetaHorizonRunningProcess' {

    InModuleScope WinMaintenance {

        It 'erkennt Launcher-Prozesse und Spiele aus der Installation' {
            $root = 'C:\Program Files\Meta Horizon'
            Mock Get-Process {
                @(
                    [pscustomobject]@{ Id = 1; ProcessName = 'Client'; Path = "$root\Support\oculus-client\Client.exe" },
                    [pscustomobject]@{ Id = 2; ProcessName = 'loneecho'; Path = "$root\Software\Software\ready-at-dawn-lone-echo\bin\win64\LoneEcho.exe" },
                    [pscustomobject]@{ Id = 3; ProcessName = 'notepad'; Path = 'C:\Windows\System32\notepad.exe' },
                    [pscustomobject]@{ Id = 4; ProcessName = 'Client'; Path = 'D:\Andere App\Client.exe' }
                )
            }

            $running = @(Get-MetaHorizonRunningProcess -InstallPath $root)

            $running.Count | Should -Be 2
            ($running | ForEach-Object { $_.Id }) -join ',' | Should -Be '1,2'
        }
    }
}

Describe 'Invoke-MetaHorizonUpdate' {

    InModuleScope WinMaintenance {

        It 'ueberspringt ohne Installation mit Warnung' {
            Mock Get-MetaHorizonInstallation { $null }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }
            Mock Start-Process { }

            Invoke-MetaHorizonUpdate -TimeoutMinutes 3 -LogPath (Join-Path ([IO.Path]::GetTempPath()) 'wmint_meta.log')

            Should -Invoke Start-Process -Times 0 -Exactly
            Should -Invoke Write-MaintenanceEvent -Times 1 -Exactly -ParameterFilter { $EventID -eq 10805 }
            Should -Invoke Write-MaintenanceStepOutcome -Times 1 -Exactly -ParameterFilter { $Status -eq 'uebersprungen' }
        }

        It 'ueberspringt bei laufendem Client oder Spiel' {
            Mock Get-MetaHorizonInstallation {
                [pscustomobject]@{ InstallPath = 'C:\Program Files\Meta Horizon'; ClientPath = 'C:\Program Files\Meta Horizon\Support\oculus-client\Client.exe'; Version = '1.115.0'; ClientVersion = '32.1.1'; LogPath = '' }
            }
            Mock Test-Path { $true }
            Mock Get-MetaHorizonRunningProcess { @([pscustomobject]@{ Id = 7; ProcessName = 'Client' }) }
            Mock Start-Process { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            Invoke-MetaHorizonUpdate -TimeoutMinutes 3 -LogPath (Join-Path ([IO.Path]::GetTempPath()) 'wmint_meta.log')

            Should -Invoke Start-Process -Times 0 -Exactly
            Should -Invoke Write-MaintenanceStepOutcome -Times 1 -Exactly -ParameterFilter { $Status -eq 'uebersprungen' }
            Should -Invoke Write-MaintenanceEvent -Times 1 -Exactly -ParameterFilter { $EventID -eq 10805 }
        }

        It 'startet den Client versteckt, wartet und vergleicht Kern und Bibliothek' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_meta_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $client = Join-Path $root 'Client.exe'
            Set-Content -LiteralPath $client -Value 'dummy' -Encoding Ascii
            $logDir = Join-Path $root 'Oculus'
            New-Item -ItemType Directory -Path $logDir -Force | Out-Null
            $logFile = Join-Path $root 'step.log'
            $script:coreCalls = 0
            $script:appCalls = 0

            Mock Get-MetaHorizonInstallation {
                [pscustomobject]@{
                    InstallPath = $root
                    ClientPath = $client
                    Version = '1.115.0'
                    ClientVersion = '32.1.1'
                    LogPath = (Join-Path $logDir 'OVRLibrarian.log')
                }
            }
            Mock Get-MetaHorizonRunningProcess { @() }
            Mock Get-MetaHorizonCoreState {
                $script:coreCalls++
                if ($script:coreCalls -eq 1) {
                    return [pscustomobject]@{ Component = 'oculus-client'; Version = '210.0.0.139.541'; VersionCode = 1796423615 }
                }
                return [pscustomobject]@{ Component = 'oculus-client'; Version = '211.0.0.1'; VersionCode = 1796500000 }
            }
            Mock Get-MetaHorizonLibraryApplication {
                $script:appCalls++
                if ($script:appCalls -eq 1) {
                    return @([pscustomobject]@{ Name = 'oculus-dreamdeck'; Version = '1.3'; VersionCode = 22 })
                }
                return @([pscustomobject]@{ Name = 'oculus-dreamdeck'; Version = '1.4'; VersionCode = 23 })
            }
            Mock Start-Process { }
            Mock Wait-GameLauncherIdle { [pscustomobject]@{ ElapsedSeconds = 90; TimedOut = $false; SawProcess = $true } }
            Mock Hide-GameLauncherWindow { 0 }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 1; Forced = 0 } }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            try {
                Invoke-MetaHorizonUpdate -TimeoutMinutes 3 -LogPath $logFile

                Should -Invoke Start-Process -Times 1 -Exactly -Scope It -ParameterFilter {
                    $FilePath -eq $client -and $WindowStyle -eq 'Hidden'
                }
                Should -Invoke Wait-GameLauncherIdle -Times 1 -Exactly -Scope It -ParameterFilter {
                    $HideWindows -eq $true -and ($ProcessName -contains 'Client') -and
                    ($LogPath -contains (Join-Path $logDir 'OVRLibraryService.log')) -and
                    $IoNoiseThresholdBytes -eq 65536
                }
                Should -Invoke Hide-GameLauncherWindow -Times 5 -Exactly -Scope It -ParameterFilter {
                    $ProcessName -contains 'Client' -and $ProcessName -contains 'RemoteDesktopCompanion'
                }
                Should -Invoke Stop-StartedProcess -Times 4 -Exactly -Scope It -ParameterFilter {
                    $ProcessName -contains 'Client' -and $ProcessName -contains 'OVRLibrarian' -and
                    $ProcessName -contains 'OculusDash' -and $ProcessName -contains 'OculusClient' -and
                    $ProcessName -contains 'RemoteDesktopCompanion' -and ($ProcessName -notcontains 'OVRServer_x64')
                }
                Should -Invoke Complete-MaintenanceStep -Times 1 -Exactly
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'Kern aktualisiert'
                $content | Should -Match 'oculus-dreamdeck \(1\.3 -> 1\.4\)'
                $content | Should -Match '1 von 1 Anwendungen aktualisiert'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet das Zeitlimit als Warnung (EventID 10805) und raeumt den VR-Server auf' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_meta_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $client = Join-Path $root 'Client.exe'
            Set-Content -LiteralPath $client -Value 'dummy' -Encoding Ascii
            $logFile = Join-Path $root 'step.log'

            Mock Get-MetaHorizonInstallation {
                [pscustomobject]@{ InstallPath = $root; ClientPath = $client; Version = '1.115.0'; ClientVersion = '32.1.1'; LogPath = '' }
            }
            Mock Get-MetaHorizonRunningProcess { @() }
            Mock Get-MetaHorizonCoreState { $null }
            Mock Get-MetaHorizonLibraryApplication { @() }
            Mock Start-Process { }
            Mock Wait-GameLauncherIdle { [pscustomobject]@{ ElapsedSeconds = 186; TimedOut = $true; SawProcess = $true } }
            Mock Hide-GameLauncherWindow { 0 }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 1 } }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            try {
                Invoke-MetaHorizonUpdate -TimeoutMinutes 3 -LogPath $logFile

                Should -Invoke Wait-GameLauncherIdle -Times 1 -Exactly -Scope It -ParameterFilter {
                    $TimeoutMinutes -eq 3 -and $IoNoiseThresholdBytes -eq 65536 -and $HideWindows -eq $true
                }
                Should -Invoke Stop-StartedProcess -Times 4 -Exactly -Scope It -ParameterFilter {
                    $ProcessName -contains 'Client' -and $ProcessName -contains 'OVRLibrarian' -and
                    $ProcessName -contains 'OculusDash' -and $ProcessName -contains 'OculusClient' -and
                    $ProcessName -contains 'RemoteDesktopCompanion' -and ($ProcessName -notcontains 'OVRServer_x64')
                }
                Should -Invoke Hide-GameLauncherWindow -Times 5 -Exactly -Scope It
                Should -Invoke Write-MaintenanceEvent -Times 1 -Exactly -Scope It -ParameterFilter {
                    $EventID -eq 10805 -and $Type -eq [System.Diagnostics.EventLogEntryType]::Warning -and $Message -match 'Zeitlimit nach 03:06 erreicht'
                }
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'Zeitlimit nach 03:06 erreicht; Synchronisierung nicht abgeschlossen\.'
                $content | Should -Match 'Kern unveraendert; Bibliothek: 0 von 0 Anwendungen aktualisiert\.'
                $content | Should -Match 'Meta Horizon Link beendet\.'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet einen Fehler mit EventID 10806' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_meta_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $client = Join-Path $root 'Client.exe'
            Set-Content -LiteralPath $client -Value 'dummy' -Encoding Ascii
            $logFile = Join-Path $root 'step.log'

            Mock Get-MetaHorizonInstallation {
                [pscustomobject]@{ InstallPath = $root; ClientPath = $client; Version = '1.115.0'; ClientVersion = '32.1.1'; LogPath = '' }
            }
            Mock Get-MetaHorizonRunningProcess { @() }
            Mock Get-MetaHorizonCoreState { $null }
            Mock Get-MetaHorizonLibraryApplication { @() }
            Mock Start-Process { throw 'Start kaputt' }
            Mock Hide-GameLauncherWindow { 0 }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 0 } }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            try {
                $message = ''
                try { Invoke-MetaHorizonUpdate -TimeoutMinutes 3 -LogPath $logFile } catch { $message = $_.Exception.Message }
                $message | Should -Match 'Start kaputt'
                Should -Invoke Write-MaintenanceEvent -Times 1 -Exactly -ParameterFilter { $EventID -eq 10806 }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-GameLauncher mit Meta Horizon Link' {

    InModuleScope WinMaintenance {

        It 'vergibt fuer Meta Horizon Link das Teil-Bit 16 und fuehrt Rai Pal danach aus' {
            $script:order = @()
            Mock Test-IsElevated { $false }
            Mock Update-SteamClient { }
            Mock Invoke-UbisoftConnectUpdate { }
            Mock Invoke-EpicGamesLauncherUpdate { }
            Mock Invoke-KnossosUpdate { }
            Mock Invoke-MetaHorizonUpdate { throw 'Meta kaputt' }
            Mock Invoke-RaiPalUpdate { $script:order += 'RaiPal' }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceStepOutcome { }

            $message = ''
            $failureCode = -1
            try {
                Update-GameLauncher -TimeoutMinutes 40 -LogPath (Join-Path ([IO.Path]::GetTempPath()) 'wmint_games_meta.log')
            }
            catch {
                $message = $_.Exception.Message
                $failureCode = [int]$_.Exception.Data['MaintenanceExitCode']
            }

            $message | Should -Match 'Meta Horizon Link'
            $failureCode | Should -Be 16
            $script:order -join ',' | Should -Be 'RaiPal'
        }
    }
}

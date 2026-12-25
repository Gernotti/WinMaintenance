# Pester-Tests fuer die Steam-Aktualisierung.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Steam wird nicht gestartet: Installation, Manifeste, Logs und Prozesse sind
# gemockt; die App-Manifest-Parser laufen gegen temporaere Dateien.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Get-SteamInstallation' {

    InModuleScope WinMaintenance {

        It 'liest Pfad, Auto-Login und laufende App aus der Registrierung' {
            Mock Get-ItemProperty {
                [pscustomobject]@{
                    SteamPath = 'c:/program files (x86)/steam'
                    SteamExe = 'c:/program files (x86)/steam/steam.exe'
                    AutoLoginUser = 'tester'
                    RunningAppID = 0
                }
            }
            # Get-SteamInstallation prueft die Existenz von steam.exe. Der Test
            # wertet nur die Registrierungswerte aus und darf keine echte
            # Steam-Installation auf dem Testrechner voraussetzen.
            Mock Test-Path { $true }

            $installation = Get-SteamInstallation
            $installation.SteamPath | Should -Be 'c:\program files (x86)\steam'
            $installation.SteamExe | Should -Be 'c:\program files (x86)\steam\steam.exe'
            $installation.AutoLoginUser | Should -Be 'tester'
            $installation.RunningAppID | Should -Be 0
        }

        It 'liefert im Integrationstest nichts' {
            $previous = $env:WINMAINTENANCE_TEST_STEAM
            try {
                $env:WINMAINTENANCE_TEST_STEAM = '1'
                ($null -eq (Get-SteamInstallation)) | Should -Be $true
            }
            finally {
                $env:WINMAINTENANCE_TEST_STEAM = $previous
            }
        }
    }
}

Describe 'Test-SteamAppSettled' {

    InModuleScope WinMaintenance {

        It 'erkennt vollstaendig installierte Apps' {
            (Test-SteamAppSettled -StateFlags 4) | Should -Be $true
        }

        It 'erkennt ausstehende und laufende Updates' {
            (Test-SteamAppSettled -StateFlags 2) | Should -Be $false
            (Test-SteamAppSettled -StateFlags 6) | Should -Be $false
            (Test-SteamAppSettled -StateFlags 1026) | Should -Be $false
            (Test-SteamAppSettled -StateFlags 0) | Should -Be $false
        }
    }
}

Describe 'Get-SteamAppState' {

    InModuleScope WinMaintenance {

        It 'liest Apps aus mehreren Bibliotheken' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_' + [guid]::NewGuid().ToString('N'))
            $second = Join-Path $root 'SecondLibrary'
            $appsA = Join-Path $root 'Steam\steamapps'
            $appsB = Join-Path $second 'steamapps'
            New-Item -ItemType Directory -Path $appsA, $appsB -Force | Out-Null

            Set-Content -LiteralPath (Join-Path $appsA 'appmanifest_1.acf') -Encoding Ascii -Value @'
"AppState"
{
    "appid" "1"
    "name" "Test Spiel"
    "StateFlags" "4"
    "BytesDownloaded" "100"
    "BytesToDownload" "100"
    "LastUpdated" "1000"
    "ScheduledAutoUpdate" "0"
    "AutoUpdateBehavior" "0"
}
'@
            Set-Content -LiteralPath (Join-Path $appsB 'appmanifest_2.acf') -Encoding Ascii -Value @'
"AppState"
{
    "appid" "2"
    "name" "Zweites Spiel"
    "StateFlags" "2"
    "BytesDownloaded" "50"
    "BytesToDownload" "100"
    "LastUpdated" "2000"
    "ScheduledAutoUpdate" "1795145576"
    "AutoUpdateBehavior" "1"
}
'@
            $escaped = $second.Replace('\', '\\')
            Set-Content -LiteralPath (Join-Path $appsA 'libraryfolders.vdf') -Encoding Ascii -Value @"
"libraryfolders"
{
    "1"
    {
        "path" "$escaped"
    }
}
"@

            try {
                $rows = @(Get-SteamAppState -SteamPath (Join-Path $root 'Steam'))
                $rows.Count | Should -Be 2
                ($rows | Where-Object { $_.AppId -eq '1' }).Name | Should -Be 'Test Spiel'
                ($rows | Where-Object { $_.AppId -eq '1' }).StateFlags | Should -Be 4
                ($rows | Where-Object { $_.AppId -eq '2' }).StateFlags | Should -Be 2
                ($rows | Where-Object { $_.AppId -eq '2' }).BytesToDownload | Should -Be 100
                ($rows | Where-Object { $_.AppId -eq '2' }).ScheduledAutoUpdate | Should -Be 1795145576
                ($rows | Where-Object { $_.AppId -eq '2' }).AutoUpdateBehavior | Should -Be 1
                ($rows | Where-Object { $_.AppId -eq '1' }).ScheduledAutoUpdate | Should -Be 0
                ($rows | Where-Object { $_.AppId -eq '1' }).AutoUpdateBehavior | Should -Be 0
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Get-SteamClientVersion' {

    InModuleScope WinMaintenance {

        It 'liest die Version aus dem Client-Manifest' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_' + [guid]::NewGuid().ToString('N'))
            $package = Join-Path $root 'package'
            New-Item -ItemType Directory -Path $package -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $package 'steam_client_win64.manifest') -Encoding Ascii -Value @'
"win64"
{
    "version" "1794536281"
}
'@

            try {
                Get-SteamClientVersion -SteamPath $root | Should -Be '1794536281'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-SteamClient' {

    InModuleScope WinMaintenance {

        # Fenster-Ausblendung ist eine Kosmetik-Hilfe; fuer die Tests reicht
        # der Nachweis, dass sie mit den Steam-Prozessen aufgerufen wird.
        BeforeAll {
            Mock Hide-GameLauncherWindow { 0 }
        }

        It 'ueberspringt den Schritt ohne Steam-Installation' {
            Mock Get-SteamInstallation { $null }
            Mock Write-EventLog { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-SteamClient -LogPath $log -WarningAction SilentlyContinue
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'Steam nicht installiert'
                $content | Should -Match 'Steam: 0 Spiele aktualisiert'
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt den Schritt bei laufendem Spiel' {
            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = 'C:\Steam'; SteamExe = 'C:\Steam\steam.exe'; AutoLoginUser = 'tester'; RunningAppID = 123 }
            }
            Mock Write-EventLog { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-SteamClient -LogPath $log -WarningAction SilentlyContinue
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'Ein Steam-Spiel laeuft'
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt den Schritt, wenn Steam bereits laeuft' {
            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = 'C:\Steam'; SteamExe = 'C:\Steam\steam.exe'; AutoLoginUser = 'tester'; RunningAppID = 0 }
            }
            Mock Get-Process { @([pscustomobject]@{ Name = 'steam' }) } -ParameterFilter { $Name -eq 'steam' }
            Mock Write-EventLog { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-SteamClient -LogPath $log -WarningAction SilentlyContinue
                (Get-Content -LiteralPath $log -Raw) | Should -Match 'Steam laeuft bereits'
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'aktualisiert ein ausstehendes Spiel und beendet Steam wieder' {
            $marker = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_marker_' + [guid]::NewGuid().ToString('N'))
            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = 'C:\Steam'; SteamExe = 'C:\Steam\steam.exe'; AutoLoginUser = 'tester'; RunningAppID = 0 }
            }
            Mock Get-SteamAppState {
                if (Test-Path -LiteralPath $marker) {
                    @([pscustomobject]@{ Library = 'C:\Steam\steamapps'; AppId = '1'; Name = 'Test Spiel'; StateFlags = 4; BytesDownloaded = 100; BytesToDownload = 100; LastUpdated = 2000 })
                }
                else {
                    Set-Content -LiteralPath $marker -Value 'seen' -Encoding Ascii
                    @([pscustomobject]@{ Library = 'C:\Steam\steamapps'; AppId = '1'; Name = 'Test Spiel'; StateFlags = 2; BytesDownloaded = 50; BytesToDownload = 100; LastUpdated = 1000 })
                }
            }
            Mock Get-SteamClientVersion { '1794536281' }
            Mock Read-SteamLogDelta { [pscustomobject]@{ Text = '[Logged On, 4, 7]' + "`n" + 'Nothing to do'; Offset = 0 } }
            Mock Start-Process { }
            Mock Stop-SteamClient { $true }
            Mock Start-Sleep { }
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            Mock Get-Process { @() } -ParameterFilter { $Name -eq 'steam' }
            Mock Get-Process { @() }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-SteamClient -SkipContextSwitch -TimeoutMinutes 1 -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'Steam angemeldet als tester'
                $content | Should -Match 'Test Spiel: aktualisiert'
                $content | Should -Match 'Steam: 1 Spiele aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
                $content | Should -Match 'erledigt nach'
                Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $ArgumentList -contains '-silent' }
                Should -Invoke Stop-SteamClient -Times 1 -Exactly
                Should -Invoke Hide-GameLauncherWindow -Times 1 -Scope It -ParameterFilter { $ProcessName -contains 'steamwebhelper' }
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet eine nicht bestaetigte Anmeldung als uebersprungen' {
            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = 'C:\Steam'; SteamExe = 'C:\Steam\steam.exe'; AutoLoginUser = 'tester'; RunningAppID = 0 }
            }
            Mock Get-SteamAppState { @() }
            Mock Get-SteamClientVersion { '1794536281' }
            Mock Read-SteamLogDelta { [pscustomobject]@{ Text = ''; Offset = 0 } }
            Mock Start-Process { }
            Mock Stop-SteamClient { $true }
            Mock Start-Sleep { }
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            Mock Get-Process { @([pscustomobject]@{ Name = 'steamwebhelper'; MainWindowTitle = 'Bei Steam anmelden' }) }
            Mock Get-Process { @() } -ParameterFilter { $Name -eq 'steam' }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-SteamClient -SkipContextSwitch -TimeoutMinutes 1 -LogPath $log -WarningAction SilentlyContinue
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'Steam-Anmeldung nicht bestaetigt'
                $content | Should -Match '1 uebersprungen'
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erzwingt ein von Steam zurueckgestelltes Update per steam://validate' {
            $future = [DateTimeOffset]::UtcNow.AddDays(3).ToUnixTimeSeconds()
            $marker = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_marker_' + [guid]::NewGuid().ToString('N'))
            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = 'C:\Steam'; SteamExe = 'C:\Steam\steam.exe'; AutoLoginUser = 'tester'; RunningAppID = 0 }
            }
            Mock Get-SteamAppState {
                if (Test-Path -LiteralPath $marker) {
                    @([pscustomobject]@{
                            Library = 'C:\Steam\steamapps'; AppId = '410340'; Name = 'Liftoff'; StateFlags = 4
                            BytesDownloaded = 6097029; BytesToDownload = 6097029; LastUpdated = 2000
                            ScheduledAutoUpdate = 0; AutoUpdateBehavior = 0
                        })
                }
                else {
                    Set-Content -LiteralPath $marker -Value 'seen' -Encoding Ascii
                    @([pscustomobject]@{
                            Library = 'C:\Steam\steamapps'; AppId = '410340'; Name = 'Liftoff'; StateFlags = 6
                            BytesDownloaded = 0; BytesToDownload = 6097029; LastUpdated = 1000
                            ScheduledAutoUpdate = $future; AutoUpdateBehavior = 0
                        })
                }
            }
            Mock Get-SteamClientVersion { '1794536281' }
            Mock Read-SteamLogDelta { [pscustomobject]@{ Text = '[Logged On, 4, 7]' + "`n" + 'Nothing to do'; Offset = 0 } }
            Mock Start-Process { }
            Mock Stop-SteamClient { $true }
            Mock Start-Sleep { }
            Mock Write-EventLog { }
            Mock Get-Process { @() }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-SteamClient -SkipContextSwitch -TimeoutMinutes 1 -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'Liftoff: Update erzwungen \(steam://validate/410340; von Steam zurueckgestellt bis'
                $content | Should -Match 'Liftoff: aktualisiert'
                $content | Should -Match 'Steam: 1 Spiele aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
                Should -Invoke Start-Process -Times 1 -Exactly -Scope It -ParameterFilter { $ArgumentList -contains 'steam://validate/410340' }
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
            }
        }

        It 'aktiviert einen pausierten Download und laedt ihn herunter' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_paused_' + [guid]::NewGuid().ToString('N'))
            $steamApps = Join-Path $root 'steamapps'
            New-Item -ItemType Directory -Path $steamApps -Force | Out-Null
            $manifest = Join-Path $steamApps 'appmanifest_410340.acf'
            [IO.File]::WriteAllText($manifest, @'
"AppState"
{
	"appid"		"410340"
	"name"		"Liftoff"
	"StateFlags"		"518"
	"ScheduledAutoUpdate"		"0"
}
'@, (New-Object Text.UTF8Encoding $false))
            $marker = Join-Path $root 'updated.marker'
            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = $root; SteamExe = (Join-Path $root 'steam.exe'); AutoLoginUser = 'tester'; RunningAppID = 0 }
            }
            Mock Get-SteamAppState {
                if (Test-Path -LiteralPath $marker) {
                    @([pscustomobject]@{
                            Library = $steamApps; AppId = '410340'; Name = 'Liftoff'; StateFlags = 4
                            BytesDownloaded = 6097029; BytesToDownload = 6097029; LastUpdated = 2000
                            ScheduledAutoUpdate = 0; AutoUpdateBehavior = 0
                        })
                }
                else {
                    Set-Content -LiteralPath $marker -Value 'seen' -Encoding Ascii
                    @([pscustomobject]@{
                            Library = $steamApps; AppId = '410340'; Name = 'Liftoff'; StateFlags = 518
                            BytesDownloaded = 100; BytesToDownload = 6097029; LastUpdated = 1000
                            ScheduledAutoUpdate = 0; AutoUpdateBehavior = 0
                        })
                }
            }
            Mock Get-SteamClientVersion { '1794536281' }
            Mock Read-SteamLogDelta { [pscustomobject]@{ Text = '[Logged On, 4, 7]' + "`n" + 'Nothing to do'; Offset = 0 } }
            Mock Start-Process { }
            Mock Stop-SteamClient { $true }
            Mock Start-Sleep { }
            Mock Write-EventLog { }
            Mock Get-Process { @() }

            $log = Join-Path $root 'steam.log'
            try {
                Update-SteamClient -SkipContextSwitch -TimeoutMinutes 1 -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'Liftoff: pausierter Download wird aktiviert \(Pause-Bit entfernt\)'
                $content | Should -Match 'Liftoff: Update erzwungen \(steam://validate/410340; sofort ausstehend\)'
                $content | Should -Match 'Liftoff: aktualisiert'
                $content | Should -Match 'Steam: 1 Spiele aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
                ([IO.File]::ReadAllText($manifest)) | Should -Match '"StateFlags"\s+"6"'
                Should -Invoke Start-Process -Times 1 -Exactly -Scope It -ParameterFilter { $ArgumentList -contains 'steam://validate/410340' }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'aktiviert ein in die Zukunft verschobenes Update und laedt es herunter' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_sched_' + [guid]::NewGuid().ToString('N'))
            $steamApps = Join-Path $root 'steamapps'
            New-Item -ItemType Directory -Path $steamApps -Force | Out-Null
            $manifest = Join-Path $steamApps 'appmanifest_410340.acf'
            $future = [DateTimeOffset]::UtcNow.AddDays(3).ToUnixTimeSeconds()
            [IO.File]::WriteAllText($manifest, @"
"AppState"
{
	"appid"		"410340"
	"name"		"Liftoff"
	"StateFlags"		"6"
	"ScheduledAutoUpdate"		"$future"
}
"@, (New-Object Text.UTF8Encoding $false))
            $marker = Join-Path $root 'updated.marker'
            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = $root; SteamExe = (Join-Path $root 'steam.exe'); AutoLoginUser = 'tester'; RunningAppID = 0 }
            }
            Mock Get-SteamAppState {
                if (Test-Path -LiteralPath $marker) {
                    @([pscustomobject]@{
                            Library = $steamApps; AppId = '410340'; Name = 'Liftoff'; StateFlags = 4
                            BytesDownloaded = 6097029; BytesToDownload = 6097029; LastUpdated = 2000
                            ScheduledAutoUpdate = 0; AutoUpdateBehavior = 0
                        })
                }
                else {
                    Set-Content -LiteralPath $marker -Value 'seen' -Encoding Ascii
                    @([pscustomobject]@{
                            Library = $steamApps; AppId = '410340'; Name = 'Liftoff'; StateFlags = 6
                            BytesDownloaded = 0; BytesToDownload = 6097029; LastUpdated = 1000
                            ScheduledAutoUpdate = $future; AutoUpdateBehavior = 0
                        })
                }
            }
            Mock Get-SteamClientVersion { '1794536281' }
            Mock Read-SteamLogDelta { [pscustomobject]@{ Text = '[Logged On, 4, 7]' + "`n" + 'Nothing to do'; Offset = 0 } }
            Mock Start-Process { }
            Mock Stop-SteamClient { $true }
            Mock Start-Sleep { }
            Mock Write-EventLog { }
            Mock Get-Process { @() }

            $log = Join-Path $root 'steam.log'
            try {
                Update-SteamClient -SkipContextSwitch -TimeoutMinutes 1 -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'Liftoff: geplante Aktualisierung .* wird auf sofort umgestellt'
                $content | Should -Match 'Liftoff: Update erzwungen \(steam://validate/410340; geplante Aktualisierung aufgehoben\)'
                $content | Should -Match 'Liftoff: aktualisiert'
                ([IO.File]::ReadAllText($manifest)) | Should -Match '"ScheduledAutoUpdate"\s+"0"'
                Should -Invoke Start-Process -Times 1 -Exactly -Scope It -ParameterFilter { $ArgumentList -contains 'steam://validate/410340' }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erzwingt kein Spiel, das Steam nur beim Start aktualisiert' {
            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = 'C:\Steam'; SteamExe = 'C:\Steam\steam.exe'; AutoLoginUser = 'tester'; RunningAppID = 0 }
            }
            Mock Get-SteamAppState {
                @([pscustomobject]@{
                        Library = 'C:\Steam\steamapps'; AppId = '410340'; Name = 'Liftoff'; StateFlags = 6
                        BytesDownloaded = 0; BytesToDownload = 6097029; LastUpdated = 1000
                        ScheduledAutoUpdate = 0; AutoUpdateBehavior = 1
                    })
            }
            Mock Get-SteamClientVersion { '1794536281' }
            Mock Read-SteamLogDelta { [pscustomobject]@{ Text = '[Logged On, 4, 7]' + "`n" + 'Nothing to do'; Offset = 0 } }
            Mock Start-Process { }
            Mock Stop-SteamClient { $true }
            Mock Start-Sleep { }
            Mock Write-EventLog { }
            Mock Get-Process { @() }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-SteamClient -SkipContextSwitch -TimeoutMinutes 1 -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'Liftoff: Steam aktualisiert nur beim Spielstart'
                $content | Should -Match 'Steam: 0 Spiele aktualisiert, 0 bereits aktuell, 1 uebersprungen, 0 fehlgeschlagen'
                Should -Invoke Start-Process -Times 1 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wechselt im erhoehten Lauf in den Benutzerkontext' {
            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = 'C:\Steam'; SteamExe = 'C:\Steam\steam.exe'; AutoLoginUser = 'tester'; RunningAppID = 0 }
            }
            Mock Test-IsElevated { $true }
            Mock Invoke-UnelevatedScript { 0 }
            Mock Write-EventLog { }
            Mock Get-Process { @() }
            Mock Get-Process { @() } -ParameterFilter { $Name -eq 'steam' }
            $script:MaintenanceForceCurrentContext = $false

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-SteamClient -LogPath $log
                Should -Invoke Invoke-UnelevatedScript -Times 1 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wertet ein von Steam geplantes Update als uebersprungen, nicht als Fehler' {
            $future = [DateTimeOffset]::UtcNow.AddDays(9).ToUnixTimeSeconds()
            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = 'C:\Steam'; SteamExe = 'C:\Steam\steam.exe'; AutoLoginUser = 'tester'; RunningAppID = 0 }
            }
            # SpaceEngine-Fall vom 16.11.2026: Update erscheint erst nach der
            # Anmeldung, Steam verschiebt es um Tage.
            Mock Get-SteamAppState {
                @([pscustomobject]@{
                        Library = 'C:\Steam\steamapps'; AppId = '314650'; Name = 'SpaceEngine'; StateFlags = 6
                        BytesDownloaded = 0; BytesToDownload = 8072441; LastUpdated = 1000
                        ScheduledAutoUpdate = $future; AutoUpdateBehavior = 3
                    })
            }
            Mock Get-SteamClientVersion { '1794536281' }
            Mock Read-SteamLogDelta { [pscustomobject]@{ Text = '[Logged On, 4, 7]' + "`n" + 'Nothing to do'; Offset = 0 } }
            Mock Start-Process { }
            Mock Stop-SteamClient { $true }
            Mock Start-Sleep { }
            Mock Write-EventLog { }
            Mock Get-Process { @() }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-SteamClient -SkipContextSwitch -TimeoutMinutes 1 -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'SpaceEngine: Update von Steam zurueckgestellt bis'
                $content | Should -Match 'Steam: 0 Spiele aktualisiert, 0 bereits aktuell, 1 uebersprungen, 0 fehlgeschlagen'
                $content | Should -Match 'erledigt nach'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11005 }
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Test-SteamAppDeferred' {

    InModuleScope WinMaintenance {

        It 'erkennt ein Update hinter dem Wartungsfenster ohne Fortschritt' {
            $app = [pscustomobject]@{
                StateFlags = 6; BytesDownloaded = 0
                ScheduledAutoUpdate = [DateTimeOffset]::UtcNow.AddDays(9).ToUnixTimeSeconds()
            }

            $result = Test-SteamAppDeferred -App $app -Deadline (Get-Date).AddMinutes(20)

            ($result -is [datetime]) | Should -Be $true
        }

        It 'beobachtet ein Update innerhalb des Wartungsfensters weiter' {
            $app = [pscustomobject]@{
                StateFlags = 6; BytesDownloaded = 0
                ScheduledAutoUpdate = [DateTimeOffset]::UtcNow.AddMinutes(5).ToUnixTimeSeconds()
            }

            (Test-SteamAppDeferred -App $app -Deadline (Get-Date).AddMinutes(20)) | Should -BeNullOrEmpty
        }

        It 'beobachtet ein bereits ladendes Update weiter' {
            $app = [pscustomobject]@{
                StateFlags = 6; BytesDownloaded = 1048576
                ScheduledAutoUpdate = [DateTimeOffset]::UtcNow.AddDays(9).ToUnixTimeSeconds()
            }

            (Test-SteamAppDeferred -App $app -Deadline (Get-Date).AddMinutes(20)) | Should -BeNullOrEmpty
        }

        It 'beobachtet ein Update mit laufender Update-Phase weiter' {
            $app = [pscustomobject]@{
                StateFlags = 258; BytesDownloaded = 0
                ScheduledAutoUpdate = [DateTimeOffset]::UtcNow.AddDays(9).ToUnixTimeSeconds()
            }

            (Test-SteamAppDeferred -App $app -Deadline (Get-Date).AddMinutes(20)) | Should -BeNullOrEmpty
        }

        It 'ignoriert Apps ohne geplanten Zeitpunkt' {
            $app = [pscustomobject]@{ StateFlags = 6; BytesDownloaded = 0; ScheduledAutoUpdate = 0 }

            (Test-SteamAppDeferred -App $app -Deadline (Get-Date).AddMinutes(20)) | Should -BeNullOrEmpty
        }
    }
}

Describe 'Stop-SteamClient' {

    InModuleScope WinMaintenance {

        It 'meldet sofort Erfolg, wenn kein Steam laeuft' {
            Mock Get-Process { @() }
            Mock Start-Process { throw 'darf nicht starten' }

            Stop-SteamClient -SteamExe 'C:\Steam\steam.exe' | Should -Be $true
            Should -Invoke Start-Process -Times 0 -Exactly
        }

        It 'beendet haengende Steam-Prozesse nach dem Zeitlimit zwangsweise' {
            $script:steamProcessRunning = $true
            Mock Get-Process {
                if ($script:steamProcessRunning) {
                    return @([pscustomobject]@{ Id = 4242; ProcessName = 'steam' })
                }
                return @()
            }
            Mock Start-Process { }
            Mock Stop-Process { $script:steamProcessRunning = $false }
            Mock Start-Sleep { }
            Mock Write-MaintenanceLogOutput { }

            Stop-SteamClient -SteamExe 'C:\Steam\steam.exe' -TimeoutSeconds 0 -LogPath 'test.log' | Should -Be $true
            Should -Invoke Stop-Process -Times 1 -Exactly
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly
        }
    }
}

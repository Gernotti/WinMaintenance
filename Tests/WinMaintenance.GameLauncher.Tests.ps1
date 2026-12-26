# Pester-Tests fuer den Schritt 'Spiele aktualisieren'.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Es werden keine Launcher gestartet und keine Downloads ausgefuehrt.
# Registry, Prozesse, HTTP und Start-Process sind gemockt; Dateien liegen in
# temporaeren Ordnern.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Get-GameLauncherTimeoutPlan' {

    InModuleScope WinMaintenance {

        It 'teilt die Standardwerte 29 Minuten in 9 plus sechsmal 3 mit Reserve' {
            $plan = Get-GameLauncherTimeoutPlan

            $plan.Steam | Should -Be 9
            $plan.Auxiliary | Should -Be 3
            $plan.Reserved | Should -Be 2
            ($plan.Steam + 6 * $plan.Auxiliary + $plan.Reserved) | Should -Be 29
        }

        It 'teilt 40 Minuten in 20 plus sechsmal 3 mit Reserve' {
            $plan = Get-GameLauncherTimeoutPlan -TimeoutMinutes 40

            $plan.Steam | Should -Be 20
            $plan.Auxiliary | Should -Be 3
            $plan.Reserved | Should -Be 2
            ($plan.Steam + 6 * $plan.Auxiliary + $plan.Reserved) | Should -Be 40
        }

        It 'verkleinert die Anteile bei kurzen Gesamtzeiten' {
            $plan = Get-GameLauncherTimeoutPlan -TimeoutMinutes 20

            $plan.Steam | Should -Be 5
            $plan.Auxiliary | Should -Be 2
            ($plan.Steam + 6 * $plan.Auxiliary) | Should -BeLessThan 21
        }
    }
}

Describe 'Update-UbisoftAutoPatchingSetting' {

    InModuleScope WinMaintenance {

        It 'schaltet autoPatching um und laesst andere Einstellungen unveraendert' {
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_ubi_' + [guid]::NewGuid().ToString('N') + '.yaml')
            $original = @"
autoPatching:
  enabled: false
branded_installer:
  pending_protocol: ""
downloads:
  limitEnabled: true
"@
            [IO.File]::WriteAllText($path, $original, (New-Object Text.UTF8Encoding($false)))
            try {
                $before = Update-UbisoftAutoPatchingSetting -Path $path -Enabled $true
                $null -ne $before | Should -Be $true
                $content = [IO.File]::ReadAllText($path)
                $content | Should -Match '(?m)^autoPatching:\s*\r?\n\s+enabled: true'
                $content | Should -Match 'limitEnabled: true'
                $content | Should -Match 'pending_protocol: ""'

                $again = Update-UbisoftAutoPatchingSetting -Path $path -Enabled $true
                $null -eq $again | Should -Be $true

                $restore = Update-UbisoftAutoPatchingSetting -Path $path -Enabled $false
                $null -ne $restore | Should -Be $true
                ([IO.File]::ReadAllText($path)) | Should -Match '(?m)^autoPatching:\s*\r?\n\s+enabled: false'
            }
            finally {
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Get-UbisoftConnectInstallation' {

    InModuleScope WinMaintenance {

        It 'liest Launcher, Version und Auto-Patching aus der Installation' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_ubi_' + [guid]::NewGuid().ToString('N'))
            $install = Join-Path $root 'Ubisoft Game Launcher'
            $local = Join-Path $root 'Local'
            $settingsDir = Join-Path $local 'Ubisoft Game Launcher'
            New-Item -ItemType Directory -Path $install, $settingsDir -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $install 'UbisoftConnect.exe') -Value 'dummy' -Encoding Ascii
            Set-Content -LiteralPath (Join-Path $settingsDir 'settings.yaml') -Encoding Ascii -Value @'
autoPatching:
  enabled: false
downloads:
  limitEnabled: true
'@

            try {
                Mock Get-ItemProperty {
                    [pscustomobject]@{
                        DisplayName = 'Ubisoft Connect'
                        DisplayVersion = '170.2.13140'
                        InstallLocation = $install
                    }
                }
                Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*Ubisoft\Launcher\Installs*' }

                $result = Get-UbisoftConnectInstallation -LocalAppData $local

                $result.LauncherPath | Should -Be (Join-Path $install 'UbisoftConnect.exe')
                $result.Version | Should -Be '170.2.13140'
                $result.SettingsPath | Should -Be (Join-Path $settingsDir 'settings.yaml')
                $result.AutoPatchingEnabled | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Get-EpicInstalledApplication' {

    InModuleScope WinMaintenance {

        It 'liest Apps und Engines aus LauncherInstalled.dat' {
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_epic_' + [guid]::NewGuid().ToString('N') + '.dat')
            $json = @'
{
  "InstallationList": [
    { "InstallLocation": "D:\\Games\\UE_5.8", "AppVersion": "5.8.4-1", "AppName": "UE_5.8" },
    { "InstallLocation": "D:\\Games\\Demo", "AppVersion": "1.2.3", "AppName": "Demo" }
  ]
}
'@
            [IO.File]::WriteAllText($path, $json, (New-Object Text.UTF8Encoding($false)))
            try {
                $apps = @(Get-EpicInstalledApplication -ManifestPath $path -ItemPath '')
                $apps.Count | Should -Be 2
                ($apps | Where-Object { $_.AppName -eq 'UE_5.8' }).Version | Should -Be '5.8.4-1'
                ($apps | Where-Object { $_.AppName -eq 'Demo' }).InstallLocation | Should -Be 'D:\Games\Demo'
            }
            finally {
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert ohne Manifest eine leere Liste' {
            @(Get-EpicInstalledApplication -ManifestPath (Join-Path ([IO.Path]::GetTempPath()) 'fehlt.dat') -ItemPath '').Count | Should -Be 0
        }
    }
}

Describe 'Get-EpicGamesLauncherInstallation' {

    InModuleScope WinMaintenance {

        It 'findet den Launcher unter einem frei gewaehlten Installationsordner' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_epic_' + [guid]::NewGuid().ToString('N'))
            $launcherDir = Join-Path $root 'Launcher\Portal\Binaries\Win64'
            New-Item -ItemType Directory -Path $launcherDir -Force | Out-Null
            $launcher = Join-Path $launcherDir 'EpicGamesLauncher.exe'
            Set-Content -LiteralPath $launcher -Value 'dummy' -Encoding Ascii

            try {
                Mock Get-ItemProperty {
                    [pscustomobject]@{
                        DisplayName = 'Epic Games Launcher'
                        DisplayVersion = '1.3.135.0'
                        InstallLocation = $root
                    }
                }

                $result = Get-EpicGamesLauncherInstallation

                $result.LauncherPath | Should -Be $launcher
                $result.Version | Should -Be '1.3.135.0'
                $result.InstallPath | Should -Be $root
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'findet das neue EGLv2-Layout mit der EXE direkt im Installationsordner' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_epic_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $launcher = Join-Path $root 'EpicGamesLauncher.exe'
            Set-Content -LiteralPath $launcher -Value 'dummy' -Encoding Ascii

            try {
                Mock Get-ItemProperty {
                    [pscustomobject]@{
                        DisplayName = 'Epic Games Launcher'
                        DisplayVersion = '0.136.1'
                        InstallLocation = $root
                    }
                }

                $result = Get-EpicGamesLauncherInstallation

                $result.LauncherPath | Should -Be $launcher
                $result.Version | Should -Be '0.136.1'
                $result.InstallPath | Should -Be $root
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'faellt ohne Registry-Eintrag auf den benutzerlokalen EGLv2-Pfad zurueck' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_epic_' + [guid]::NewGuid().ToString('N'))
            $launcherDir = Join-Path $root 'Epic Games\Launcher'
            New-Item -ItemType Directory -Path $launcherDir -Force | Out-Null
            $launcher = Join-Path $launcherDir 'EpicGamesLauncher.exe'
            Set-Content -LiteralPath $launcher -Value 'dummy' -Encoding Ascii

            try {
                Mock Get-ItemProperty { $null }

                $result = Get-EpicGamesLauncherInstallation -LocalAppData $root

                $result.LauncherPath | Should -Be $launcher
                $result.InstallPath | Should -Be $launcherDir
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Get-EpicStagedLauncherVersion' {

    InModuleScope WinMaintenance {

        It 'liest die Version aus dem neuen direkten Staged-Pfad' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_epic_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $staged = Join-Path $root 'EpicGamesLauncher.exe'
            Copy-Item -LiteralPath (Join-Path $env:SystemRoot 'System32\cmd.exe') -Destination $staged -Force
            $expected = [string](Get-Item -LiteralPath $staged).VersionInfo.ProductVersion

            try {
                (Get-EpicStagedLauncherVersion -StagedLauncherPath '' -StagedLauncherDirectPath $staged) | Should -Be $expected
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liest die Version aus dem alten Portal-Staged-Pfad' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_epic_' + [guid]::NewGuid().ToString('N'))
            $stagedDir = Join-Path $root 'Portal\Binaries\Win64'
            New-Item -ItemType Directory -Path $stagedDir -Force | Out-Null
            $staged = Join-Path $stagedDir 'EpicGamesLauncher.exe'
            Copy-Item -LiteralPath (Join-Path $env:SystemRoot 'System32\cmd.exe') -Destination $staged -Force
            $expected = [string](Get-Item -LiteralPath $staged).VersionInfo.ProductVersion

            try {
                (Get-EpicStagedLauncherVersion -StagedLauncherPath $staged -StagedLauncherDirectPath '') | Should -Be $expected
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert eine leere Version, wenn keine Staged-Datei vorhanden ist' {
            $missingOld = Join-Path ([IO.Path]::GetTempPath()) ('wmint_epic_fehl_' + [guid]::NewGuid().ToString('N'))
            $missingNew = Join-Path ([IO.Path]::GetTempPath()) ('wmint_epic_fehl_' + [guid]::NewGuid().ToString('N'))

            (Get-EpicStagedLauncherVersion -StagedLauncherPath $missingOld -StagedLauncherDirectPath $missingNew) | Should -Be ''
        }
    }
}

Describe 'Get-RaiPalInstallation' {

    InModuleScope WinMaintenance {

        It 'bereinigt Anfuehrungszeichen im Installationspfad' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_raipal_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $root 'Rai-Pal.exe') -Value 'dummy' -Encoding Ascii

            try {
                Mock Get-ItemProperty {
                    [pscustomobject]@{
                        DisplayName = 'Rai Pal'
                        DisplayVersion = '0.24.1'
                        InstallLocation = "`"$root`""
                    }
                }

                $result = Get-RaiPalInstallation

                $result.InstallPath | Should -Be $root
                $result.ExePath | Should -Be (Join-Path $root 'Rai-Pal.exe')
                $result.Version | Should -Be '0.24.1'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Get-RaiPalRelease' {

    InModuleScope WinMaintenance {

        It 'liest Version und Windows-Updater aus der GitHub-Antwort' {
            Mock Invoke-RestMethod {
                [pscustomobject]@{
                    tag_name = 'v1.0.1'
                    published_at = '2026-11-15T11:02:57Z'
                    assets = @(
                        [pscustomobject]@{ name = 'RaiPal.exe'; size = 7677153; browser_download_url = 'https://example.invalid/RaiPal.exe' },
                        [pscustomobject]@{ name = 'updater-windows.zip'; size = 7677283; digest = 'sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'; browser_download_url = 'https://example.invalid/updater-windows.zip' }
                    )
                }
            }

            $release = Get-RaiPalRelease

            $release.Version | Should -Be '1.0.1'
            $release.DownloadUrl | Should -Be 'https://example.invalid/updater-windows.zip'
            $release.SizeBytes | Should -Be 7677283
            $release.Sha256 | Should -Be '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'
        }

        It 'meldet ein fehlendes Updatepaket' {
            Mock Invoke-RestMethod {
                [pscustomobject]@{
                    tag_name = 'v1.0.1'
                    assets = @([pscustomobject]@{ name = 'RaiPal.exe'; size = 1; browser_download_url = 'https://example.invalid/RaiPal.exe' })
                }
            }

            $message = ''
            try {
                Get-RaiPalRelease | Out-Null
            }
            catch {
                $message = $_.Exception.Message
            }
            $message | Should -Match 'updater-windows.zip'
        }
    }
}

Describe 'Update-GameLauncher' {

    InModuleScope WinMaintenance {

        It 'fuehrt die Anbieter in der Reihenfolge Steam, Ubisoft, Epic, Knossos, Meta Horizon Link, SideQuest, Rai Pal aus' {
            $script:order = @()
            Mock Test-IsElevated { $false }
            Mock Update-SteamClient { $script:order += 'Steam' }
            Mock Invoke-UbisoftConnectUpdate { $script:order += 'Ubisoft' }
            Mock Invoke-EpicGamesLauncherUpdate { $script:order += 'Epic' }
            Mock Invoke-KnossosUpdate { $script:order += 'Knossos' }
            Mock Invoke-MetaHorizonUpdate { $script:order += 'Meta' }
            Mock Update-SideQuest { $script:order += 'SideQuest'; [pscustomobject]@{ Status = 'aktuell'; Reason = 'aktuell' } }
            Mock Invoke-RaiPalUpdate { $script:order += 'RaiPal' }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceStepOutcome { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_games_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-GameLauncher -TimeoutMinutes 40 -LogPath $log
                ($script:order -join ',') | Should -Be 'Steam,Ubisoft,Epic,Knossos,Meta,SideQuest,RaiPal'
                Should -Invoke Complete-MaintenanceStep -Times 1 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'setzt die abgeleiteten Zeitanteile an die Anbieter' {
            $script:timeouts = @()
            Mock Test-IsElevated { $false }
            Mock Update-SteamClient { param($TimeoutMinutes) $script:timeouts += "Steam=$TimeoutMinutes" }
            Mock Invoke-UbisoftConnectUpdate { param($TimeoutMinutes) $script:timeouts += "Ubisoft=$TimeoutMinutes" }
            Mock Invoke-EpicGamesLauncherUpdate { param($TimeoutMinutes) $script:timeouts += "Epic=$TimeoutMinutes" }
            Mock Invoke-KnossosUpdate { param($TimeoutMinutes) $script:timeouts += "Knossos=$TimeoutMinutes" }
            Mock Invoke-MetaHorizonUpdate { param($TimeoutMinutes) $script:timeouts += "Meta=$TimeoutMinutes" }
            Mock Update-SideQuest { [pscustomobject]@{ Status = 'aktuell'; Reason = 'aktuell' } }
            Mock Invoke-RaiPalUpdate { param($TimeoutMinutes) $script:timeouts += "RaiPal=$TimeoutMinutes" }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceStepOutcome { }

            Update-GameLauncher -TimeoutMinutes 40 -LogPath ([IO.Path]::GetTempPath())

            ($script:timeouts -join ',') | Should -Be 'Steam=20,Ubisoft=3,Epic=3,Knossos=3,Meta=3,RaiPal=3'
        }

        It 'fuehrt nach einem Anbieterfehler die uebrigen Anbieter weiter aus' {
            $script:order = @()
            Mock Test-IsElevated { $false }
            Mock Update-SteamClient { $script:order += 'Steam' }
            Mock Invoke-UbisoftConnectUpdate { $script:order += 'Ubisoft'; throw 'Ubisoft kaputt' }
            Mock Invoke-EpicGamesLauncherUpdate { $script:order += 'Epic' }
            Mock Invoke-KnossosUpdate { $script:order += 'Knossos' }
            Mock Invoke-MetaHorizonUpdate { $script:order += 'Meta' }
            Mock Update-SideQuest { $script:order += 'SideQuest'; [pscustomobject]@{ Status = 'aktuell'; Reason = 'aktuell' } }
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
                Update-GameLauncher -TimeoutMinutes 40 -LogPath ([IO.Path]::GetTempPath())
            }
            catch {
                $message = $_.Exception.Message
                $failureCode = [int]$_.Exception.Data['MaintenanceExitCode']
            }

            ($script:order -join ',') | Should -Be 'Steam,Ubisoft,Epic,Knossos,Meta,SideQuest,RaiPal'
            $message | Should -Match 'Ubisoft Connect'
            $failureCode | Should -Be 2
            Should -Invoke Write-MaintenanceEvent -ParameterFilter { $EventID -eq 10806 } -Times 1 -Exactly
        }

        It 'reicht die Anbieter-Bitmaske aus dem Benutzerkontext weiter' {
            Mock Test-IsElevated { $true }
            Mock Get-RaiPalInstallation { $null }
            Mock Invoke-UnelevatedScript {
                $marker = Get-MaintenanceFailureMarker
                Set-Content -LiteralPath $LogFile -Value ($marker + 'Spiele-Aktualisierung fuer folgende Anbieter fehlgeschlagen: Steam, Rai Pal') -Encoding UTF8
                5
            }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }
            Mock Write-MaintenanceLogOutput { }
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_games_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $message = ''
                $failureCode = -1
                try {
                    Update-GameLauncher -TimeoutMinutes 40 -LogPath $log
                }
                catch {
                    $message = $_.Exception.Message
                    $failureCode = [int]$_.Exception.Data['MaintenanceExitCode']
                }

                $message | Should -Match 'Steam, Rai Pal'
                $failureCode | Should -Be 5
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wechselt im erhoehten Lauf in den Benutzerkontext' {
            Mock Test-IsElevated { $true }
            Mock Get-RaiPalInstallation { $null }
            Mock Invoke-UnelevatedScript { 0 }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_games_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-GameLauncher -TimeoutMinutes 40 -LogPath $log
                Should -Invoke Invoke-UnelevatedScript -Times 1 -Exactly -Scope It
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'installiert ein Rai-Pal-Update im erhoehten Lauf vorab' {
            Mock Test-IsElevated { $true }
            Mock Get-RaiPalInstallation {
                [pscustomobject]@{
                    InstallPath = 'C:\Program Files\Hardware\VR\RaiPal'
                    ExePath = 'C:\Program Files\Hardware\VR\RaiPal\Rai-Pal.exe'
                    Version = '0.24.1'
                }
            }
            Mock Test-IsUnderProgramFilesRoot { $true }
            Mock Get-Process { @() }
            Mock Update-RaiPalInstallation { [pscustomobject]@{ Status = 'aktualisiert'; Version = '1.0.1'; Message = 'ok' } }
            Mock Invoke-UnelevatedScript { $script:childText = Get-Content -LiteralPath $ScriptPath -Raw; 0 }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }
            $script:childText = ''
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_games_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-GameLauncher -TimeoutMinutes 40 -LogPath $log

                Should -Invoke Update-RaiPalInstallation -Times 1 -Exactly
                $script:childText.Contains('-SuppressElevationPrompt') | Should -Be $true
                $script:childText.Contains('MaintenanceExitCode') | Should -Be $true
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'reicht die Vorgabe ohne UAC-Abfrage an Rai Pal weiter' {
            Mock Test-IsElevated { $false }
            Mock Update-SteamClient { }
            Mock Invoke-UbisoftConnectUpdate { }
            Mock Invoke-EpicGamesLauncherUpdate { }
            Mock Invoke-KnossosUpdate { }
            Mock Invoke-MetaHorizonUpdate { }
            Mock Update-SideQuest { [pscustomobject]@{ Status = 'aktuell'; Reason = 'aktuell' } }
            Mock Invoke-RaiPalUpdate { }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceStepOutcome { }

            Update-GameLauncher -TimeoutMinutes 40 -SuppressElevationPrompt -LogPath ([IO.Path]::GetTempPath())

            Should -Invoke Invoke-RaiPalUpdate -Times 1 -Exactly -ParameterFilter { $SuppressElevationPrompt -eq $true }
        }

        It 'reicht den eingeschraenkten Modus ohne UAC an Rai Pal weiter' {
            Mock Test-IsElevated { $false }
            Mock Update-SteamClient { }
            Mock Invoke-UbisoftConnectUpdate { }
            Mock Invoke-EpicGamesLauncherUpdate { }
            Mock Invoke-KnossosUpdate { }
            Mock Invoke-MetaHorizonUpdate { }
            Mock Update-SideQuest { [pscustomobject]@{ Status = 'aktuell'; Reason = 'aktuell' } }
            Mock Invoke-RaiPalUpdate { }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceStepOutcome { }

            Update-GameLauncher -TimeoutMinutes 40 -RestrictedMode -LogPath ([IO.Path]::GetTempPath())

            Should -Invoke Invoke-RaiPalUpdate -Times 1 -Exactly -ParameterFilter {
                $SuppressElevationPrompt -eq $true -and $RestrictedMode -eq $true
            }
        }

        It 'meldet einen SideQuest-Fehler mit dem Anbieter-Bit 64' {
            Mock Test-IsElevated { $false }
            Mock Update-SteamClient { }
            Mock Invoke-UbisoftConnectUpdate { }
            Mock Invoke-EpicGamesLauncherUpdate { }
            Mock Invoke-KnossosUpdate { }
            Mock Invoke-MetaHorizonUpdate { }
            Mock Update-SideQuest { throw 'SideQuest kaputt' }
            Mock Invoke-RaiPalUpdate { }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceStepOutcome { }

            $message = ''
            $failureCode = -1
            try {
                Update-GameLauncher -TimeoutMinutes 40 -LogPath ([IO.Path]::GetTempPath())
            }
            catch {
                $message = $_.Exception.Message
                $failureCode = [int]$_.Exception.Data['MaintenanceExitCode']
            }

            $message | Should -Match 'SideQuest'
            $failureCode | Should -Be 64
            Should -Invoke Write-MaintenanceEvent -ParameterFilter { $EventID -eq 10806 } -Times 1 -Exactly
        }

        It 'ueberspringt SideQuest mit -SkipSideQuest' {
            Mock Test-IsElevated { $false }
            Mock Update-SteamClient { }
            Mock Invoke-UbisoftConnectUpdate { }
            Mock Invoke-EpicGamesLauncherUpdate { }
            Mock Invoke-KnossosUpdate { }
            Mock Invoke-MetaHorizonUpdate { }
            Mock Update-SideQuest { throw 'darf nicht laufen' }
            Mock Invoke-RaiPalUpdate { }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceStepOutcome { }

            Update-GameLauncher -TimeoutMinutes 40 -SkipSideQuest -LogPath ([IO.Path]::GetTempPath())

            Should -Invoke Update-SideQuest -Times 0 -Exactly
            Should -Invoke Complete-MaintenanceStep -Times 1 -Exactly
        }

        It 'reicht -SkipSideQuest im erhoehten Lauf an den Kindprozess weiter' {
            Mock Test-IsElevated { $true }
            Mock Get-RaiPalInstallation { $null }
            Mock Invoke-UnelevatedScript { $script:childText = Get-Content -LiteralPath $ScriptPath -Raw; 0 }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }
            Mock Write-MaintenanceLogOutput { }
            $script:childText = ''
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_games_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-GameLauncher -TimeoutMinutes 40 -SkipSideQuest -LogPath $log
                $script:childText.Contains('SkipSideQuest') | Should -Be $true
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-RaiPalInstallation' {

    InModuleScope WinMaintenance {

        It 'meldet bereits aktuelle Installationen ohne Download' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_raipal_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $installation = [pscustomobject]@{
                InstallPath = $root
                ExePath = (Join-Path $root 'Rai-Pal.exe')
                Version = '1.0.1'
            }
            Set-Content -LiteralPath $installation.ExePath -Value 'dummy' -Encoding Ascii

            Mock Get-RaiPalRelease {
                [pscustomobject]@{ Version = '1.0.1'; Tag = 'v1.0.1'; DownloadUrl = 'https://example.invalid/updater-windows.zip'; SizeBytes = 1 }
            }
            Mock Invoke-WebRequest { }
            Mock Start-Process { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_raipal_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $result = Update-RaiPalInstallation -Installation $installation -LogPath $log

                $result.Status | Should -Be 'aktuell'
                Should -Invoke Invoke-WebRequest -Times 0 -Exactly
                Should -Invoke Start-Process -Times 0 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet ohne Erhoehung fehlende Administratorrechte statt einer UAC-Abfrage' {
            $installation = [pscustomobject]@{
                InstallPath = 'C:\Program Files\Hardware\VR\RaiPal'
                ExePath = 'C:\Program Files\Hardware\VR\RaiPal\Rai-Pal.exe'
                Version = '0.24.1'
            }

            Mock Get-RaiPalRelease {
                [pscustomobject]@{ Version = '2.0.0'; Tag = 'v2.0.0'; DownloadUrl = 'https://example.invalid/updater-windows.zip'; SizeBytes = 2 }
            }
            Mock Test-IsElevated { $false }
            Mock Test-IsUnderProgramFilesRoot { $true }
            Mock Start-Process { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_raipal_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $result = Update-RaiPalInstallation -Installation $installation -SuppressElevationPrompt -LogPath $log

                $result.Status | Should -Be 'erhoeht-erforderlich'
                Should -Invoke Start-Process -Times 0 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'laedt im eingeschraenkten Modus kein Update, das Administratorrechte verlangt' {
            $installation = [pscustomobject]@{
                InstallPath = 'C:\Program Files\Hardware\VR\RaiPal'
                ExePath = 'C:\Program Files\Hardware\VR\RaiPal\Rai-Pal.exe'
                Version = '0.24.1'
            }

            Mock Get-RaiPalRelease {
                [pscustomobject]@{ Version = '2.0.0'; Tag = 'v2.0.0'; DownloadUrl = 'https://example.invalid/updater-windows.zip'; SizeBytes = 2 }
            }
            Mock Test-IsElevated { $false }
            Mock Test-IsUnderProgramFilesRoot { $true }
            Mock Invoke-WebRequest { }
            Mock Start-Process { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_raipal_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $result = Update-RaiPalInstallation -Installation $installation -RestrictedMode -LogPath $log

                $result.Status | Should -Be 'erhoeht-erforderlich'
                $result.AvailableVersion | Should -Be '2.0.0'
                $result.Message | Should -Match '2\.0\.0'
                Should -Invoke Invoke-WebRequest -Times 0 -Exactly
                Should -Invoke Start-Process -Times 0 -Exactly
                (Get-Content -LiteralPath $log -Raw) | Should -Match 'ohne Download uebersprungen'
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'installiert im erhoehten Kontext ohne RunAs' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_raipal_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $installation = [pscustomobject]@{
                InstallPath = $root
                ExePath = (Join-Path $root 'Rai-Pal.exe')
                Version = '0.24.1'
            }
            Set-Content -LiteralPath $installation.ExePath -Value 'dummy' -Encoding Ascii

            $dummyBytes = [Text.Encoding]::UTF8.GetBytes('dummyzip')
            $dummyHash = ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($dummyBytes)) -replace '-', '').ToLowerInvariant()

            Mock Get-RaiPalRelease {
                [pscustomobject]@{ Version = '1.0.1'; Tag = 'v1.0.1'; DownloadUrl = 'https://example.invalid/updater-windows.zip'; SizeBytes = 2; Sha256 = $dummyHash }
            }
            Mock Test-IsElevated { $true }
            Mock Test-IsUnderProgramFilesRoot { $true }
            Mock Invoke-WebRequest { [IO.File]::WriteAllBytes($OutFile, $dummyBytes) }
            Mock Expand-Archive {
                New-Item -ItemType Directory -Path $DestinationPath -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $DestinationPath 'RaiPal-Setup.exe') -Value 'dummy' -Encoding Ascii
            }
            Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'NotSigned' } }
            Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_raipal_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $result = Update-RaiPalInstallation -Installation $installation -LogPath $log

                $result.Status | Should -Be 'aktualisiert'
                Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $null -eq $Verb }
                (Get-Content -LiteralPath $log -Raw) | Should -Match 'SHA-256 geprueft'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'bricht ab, wenn das Release keine SHA-256 nennt' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_raipal_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $installation = [pscustomobject]@{
                InstallPath = $root
                ExePath = (Join-Path $root 'Rai-Pal.exe')
                Version = '0.24.1'
            }
            Set-Content -LiteralPath $installation.ExePath -Value 'dummy' -Encoding Ascii

            Mock Get-RaiPalRelease {
                [pscustomobject]@{ Version = '1.0.1'; Tag = 'v1.0.1'; DownloadUrl = 'https://example.invalid/updater-windows.zip'; SizeBytes = 2; Sha256 = '' }
            }
            Mock Test-IsElevated { $true }
            Mock Test-IsUnderProgramFilesRoot { $true }
            Mock Invoke-WebRequest { [IO.File]::WriteAllBytes($OutFile, [Text.Encoding]::UTF8.GetBytes('dummyzip')) }
            Mock Start-Process { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_raipal_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $message = ''
                try { Update-RaiPalInstallation -Installation $installation -LogPath $log } catch { $message = $_.Exception.Message }
                $message | Should -Match 'keine SHA-256'
                Should -Invoke Start-Process -Times 0 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'bricht ab, wenn die SHA-256 nicht zur Datei passt' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_raipal_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $installation = [pscustomobject]@{
                InstallPath = $root
                ExePath = (Join-Path $root 'Rai-Pal.exe')
                Version = '0.24.1'
            }
            Set-Content -LiteralPath $installation.ExePath -Value 'dummy' -Encoding Ascii

            Mock Get-RaiPalRelease {
                [pscustomobject]@{ Version = '1.0.1'; Tag = 'v1.0.1'; DownloadUrl = 'https://example.invalid/updater-windows.zip'; SizeBytes = 2; Sha256 = ('0' * 64) }
            }
            Mock Test-IsElevated { $true }
            Mock Test-IsUnderProgramFilesRoot { $true }
            Mock Invoke-WebRequest { [IO.File]::WriteAllBytes($OutFile, [Text.Encoding]::UTF8.GetBytes('dummyzip')) }
            Mock Start-Process { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_raipal_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $message = ''
                try { Update-RaiPalInstallation -Installation $installation -LogPath $log } catch { $message = $_.Exception.Message }
                $message | Should -Match 'SHA-256 stimmt nicht'
                Should -Invoke Start-Process -Times 0 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Invoke-UbisoftConnectUpdate' {

    InModuleScope WinMaintenance {

        It 'blendet die Launcher-Fenster waehrend der Wartezeit aus' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_ubi_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $launcher = Join-Path $root 'UbisoftConnect.exe'
            Set-Content -LiteralPath $launcher -Value 'dummy' -Encoding Ascii
            $log = Join-Path $root 'step.log'

            Mock Get-UbisoftConnectInstallation {
                [pscustomobject]@{
                    InstallPath = $root
                    LauncherPath = $launcher
                    Version = '170.2.13140'
                    SettingsPath = (Join-Path $root 'settings.yaml')
                    AutoPatchingEnabled = $true
                    GameDirectories = @()
                }
            }
            Mock Get-Process { @() }
            Mock Start-Process { }
            Mock Wait-GameLauncherIdle { [pscustomobject]@{ ElapsedSeconds = 60; TimedOut = $false; SawProcess = $true } }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 0 } }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            try {
                Invoke-UbisoftConnectUpdate -TimeoutMinutes 5 -LogPath $log

                Should -Invoke Wait-GameLauncherIdle -Times 1 -Exactly -ParameterFilter { $HideWindows -eq $true }
                Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $ArgumentList -contains '-uplay_silent' }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet ein Zeitlimit als Warnung EventID 10805 und im Tageslog' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_ubi_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $launcher = Join-Path $root 'UbisoftConnect.exe'
            Set-Content -LiteralPath $launcher -Value 'dummy' -Encoding Ascii
            $log = Join-Path $root 'step.log'

            Mock Get-UbisoftConnectInstallation {
                [pscustomobject]@{
                    InstallPath = $root
                    LauncherPath = $launcher
                    Version = '170.2.13140'
                    SettingsPath = (Join-Path $root 'settings.yaml')
                    AutoPatchingEnabled = $true
                    GameDirectories = @()
                }
            }
            Mock Get-Process { @() }
            Mock Start-Process { }
            Mock Wait-GameLauncherIdle { [pscustomobject]@{ ElapsedSeconds = 187; TimedOut = $true; SawProcess = $true } }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 0 } }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceStepOutcome { }
            Mock Write-EventLog { }

            try {
                Invoke-UbisoftConnectUpdate -TimeoutMinutes 5 -LogPath $log

                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'Ubisoft Connect: Zeitlimit nach 03:07 erreicht; Ergebnis nicht ermittelbar, Downloads werden beim naechsten Lauf fortgesetzt\.'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                    $EventId -eq 10805 -and
                    $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning -and
                    $Message -like 'Ubisoft Connect: Zeitlimit nach 03:07 erreicht*'
                }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Invoke-EpicGamesLauncherUpdate (Fenster)' {

    InModuleScope WinMaintenance {

        It 'blendet die Epic-Fenster waehrend der Wartezeit aus' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_epic_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            Mock Get-EpicGamesLauncherInstallation {
                [pscustomobject]@{
                    LauncherPath = (Join-Path $root 'EpicGamesLauncher.exe')
                    ManifestPath = (Join-Path $root 'LauncherInstalled.dat')
                    Version = '1.3.135.0'
                    LauncherVersion = '20.3.8'
                }
            }
            Mock Get-Process { @() }
            Mock Get-EpicInstalledApplication { @() }
            Mock Get-EpicStagedLauncherVersion { '' }
            Mock Start-Process { }
            Mock Wait-GameLauncherIdle { [pscustomobject]@{ ElapsedSeconds = 90; TimedOut = $false; SawProcess = $true } }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 0 } }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            try {
                Invoke-EpicGamesLauncherUpdate -TimeoutMinutes 5 -LogPath (Join-Path $root 'epic.log')

                Should -Invoke Wait-GameLauncherIdle -Times 1 -Exactly -Scope It -ParameterFilter {
                    $HideWindows -eq $true -and ($ProcessName -contains 'EpicWebHelper') -and $IoNoiseThresholdBytes -eq 65536
                }
                Should -Invoke Stop-StartedProcess -Times 1 -Exactly -Scope It -ParameterFilter { -not $GracefulOnly }
                Should -Invoke Start-Process -Times 1 -Exactly -Scope It -ParameterFilter { $ArgumentList -contains '-silent' }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet eine aeltere Build-Nummer als Rueckschritt statt als Update' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_epic_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $logPath = Join-Path $root 'epic.log'
            $script:EpicBefore = @([pscustomobject]@{
                    AppName = 'FabPlugin_5.8'
                    Version = '5.8.0-55116800+++UE5+Release-5.8-0.0.23-60393117-Windows'
                })
            $script:EpicAfter = @([pscustomobject]@{
                    AppName = 'FabPlugin_5.8'
                    Version = '5.8.0-55116800+++UE5+Release-5.8-0.0.21-59183337-Windows'
                })
            $script:EpicCalls = 0

            Mock Get-EpicGamesLauncherInstallation {
                [pscustomobject]@{
                    LauncherPath = (Join-Path $root 'EpicGamesLauncher.exe')
                    ManifestPath = (Join-Path $root 'LauncherInstalled.dat')
                    Version = '1.3.135.0'
                    LauncherVersion = '20.3.8'
                }
            }
            Mock Get-Process { @() }
            Mock Get-EpicInstalledApplication {
                $script:EpicCalls++
                if ($script:EpicCalls -eq 1) { return $script:EpicBefore }
                return $script:EpicAfter
            }
            Mock Get-EpicStagedLauncherVersion { '' }
            Mock Start-Process { }
            Mock Wait-GameLauncherIdle { [pscustomobject]@{ ElapsedSeconds = 90; TimedOut = $false; SawProcess = $true } }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 0 } }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            try {
                Invoke-EpicGamesLauncherUpdate -TimeoutMinutes 5 -LogPath $logPath

                $content = Get-Content -LiteralPath $logPath -Raw
                $content | Should -Match '0\.0\.23-60393117-Windows -> .*0\.0\.21-59183337-Windows \(aeltere Version\)'
                $content | Should -Match '1 Rueckschritt\(e\)'
                $content | Should -Not -Match '1 aktualisiert'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Variable -Name EpicBefore, EpicAfter, EpicCalls -Scope Script -ErrorAction SilentlyContinue
            }
        }

        It 'erkennt ein Launcher-Selbstupdate an der neuen Launcher-Version' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_epic_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $logPath = Join-Path $root 'epic.log'
            $script:EpicInstallCalls = 0

            Mock Get-EpicGamesLauncherInstallation {
                $script:EpicInstallCalls++
                $version = if ($script:EpicInstallCalls -eq 1) { '20.3.10-0+UE5' } else { '20.3.12-0+UE5' }
                [pscustomobject]@{
                    LauncherPath = (Join-Path $root 'EpicGamesLauncher.exe')
                    ManifestPath = (Join-Path $root 'LauncherInstalled.dat')
                    Version = '1.3.135.0'
                    LauncherVersion = $version
                }
            }
            Mock Get-Process { @() }
            Mock Get-EpicInstalledApplication { @() }
            Mock Get-EpicStagedLauncherVersion { '' }
            Mock Start-Process { }
            Mock Wait-GameLauncherIdle { [pscustomobject]@{ ElapsedSeconds = 113; TimedOut = $false; SawProcess = $true } }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 0 } }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            try {
                Invoke-EpicGamesLauncherUpdate -TimeoutMinutes 5 -LogPath $logPath

                $content = Get-Content -LiteralPath $logPath -Raw
                $content | Should -Match 'Epic Games Launcher: 20\.3\.10-0\+UE5 -> 20\.3\.12-0\+UE5 \(aktualisiert\)'
                $content | Should -Match 'Epic Games Launcher: Launcher aktualisiert \(Laufzeit 01:53\)'
                $content | Should -Not -Match 'keine Aktualisierung erkannt'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Variable -Name EpicInstallCalls -Scope Script -ErrorAction SilentlyContinue
            }
        }

        It 'beendet den gestarteten Launcher auch nach dem Zeitlimit' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_epic_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $logPath = Join-Path $root 'epic.log'

            Mock Get-EpicGamesLauncherInstallation {
                [pscustomobject]@{
                    LauncherPath = (Join-Path $root 'EpicGamesLauncher.exe')
                    ManifestPath = (Join-Path $root 'LauncherInstalled.dat')
                    Version = '0.139.0'
                    LauncherVersion = '0.139.0+g4a988bb'
                }
            }
            Mock Get-Process { @() }
            Mock Get-EpicInstalledApplication { @() }
            Mock Get-EpicStagedLauncherVersion { '' }
            Mock Start-Process { }
            Mock Wait-GameLauncherIdle { [pscustomobject]@{ ElapsedSeconds = 183; TimedOut = $true; SawProcess = $true } }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 1 } }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            try {
                Invoke-EpicGamesLauncherUpdate -TimeoutMinutes 3 -LogPath $logPath

                Should -Invoke Wait-GameLauncherIdle -Times 1 -Exactly -Scope It -ParameterFilter {
                    $TimeoutMinutes -eq 3 -and $IoNoiseThresholdBytes -eq 65536 -and $HideWindows -eq $true
                }
                Should -Invoke Stop-StartedProcess -Times 1 -Exactly -Scope It -ParameterFilter {
                    -not $GracefulOnly -and ($ProcessName -contains 'EpicGamesLauncher')
                }
                $content = Get-Content -LiteralPath $logPath -Raw
                $content | Should -Match 'Zeitlimit nach 03:03 erreicht'
                $content | Should -Match 'Epic Games Launcher beendet\.'
                $content | Should -Not -Match 'laeuft nach dem Zeitlimit weiter'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet ein bereitgestelltes Launcher-Update statt keiner Aktualisierung' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_epic_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $logPath = Join-Path $root 'epic.log'

            Mock Get-EpicGamesLauncherInstallation {
                [pscustomobject]@{
                    LauncherPath = (Join-Path $root 'EpicGamesLauncher.exe')
                    ManifestPath = (Join-Path $root 'LauncherInstalled.dat')
                    Version = '1.3.135.0'
                    LauncherVersion = '20.3.10-0+UE5'
                }
            }
            Mock Get-Process { @() }
            Mock Get-EpicInstalledApplication { @() }
            Mock Get-EpicStagedLauncherVersion { '20.3.12-0+UE5' }
            Mock Start-Process { }
            Mock Wait-GameLauncherIdle { [pscustomobject]@{ ElapsedSeconds = 113; TimedOut = $false; SawProcess = $true } }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 0 } }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            try {
                Invoke-EpicGamesLauncherUpdate -TimeoutMinutes 5 -LogPath $logPath

                $content = Get-Content -LiteralPath $logPath -Raw
                $content | Should -Match 'Update auf 20\.3\.12-0\+UE5 bereitgestellt; wird beim naechsten Start aktiv\.'
                $content | Should -Match 'Epic Games Launcher: Launcher-Update bereitgestellt \(Laufzeit 01:53\)'
                $content | Should -Not -Match 'keine Aktualisierung erkannt'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Invoke-RaiPalUpdate (Fenster)' {

    InModuleScope WinMaintenance {

        It 'blendet das Rai-Pal-Fenster waehrend des Scans aus' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_raipal_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            Mock Get-RaiPalInstallation {
                [pscustomobject]@{
                    InstallPath = $root
                    ExePath = (Join-Path $root 'Rai-Pal.exe')
                    Version = '1.0.1'
                    LogPath = (Join-Path $root 'raipal.log')
                }
            }
            Mock Update-RaiPalInstallation { [pscustomobject]@{ Status = 'aktuell'; Version = '1.0.1'; Message = 'ok' } }
            Mock Get-Process { @() }
            Mock Start-Process { }
            Mock Wait-GameLauncherIdle { [pscustomobject]@{ ElapsedSeconds = 40; TimedOut = $false; SawProcess = $true } }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 0 } }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            try {
                Invoke-RaiPalUpdate -TimeoutMinutes 5 -LogPath (Join-Path $root 'step.log')

                Should -Invoke Wait-GameLauncherIdle -Times 1 -Exactly -Scope It -ParameterFilter { $HideWindows -eq $true }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'warnt im eingeschraenkten Modus vor einem Update und fuehrt den Scan trotzdem aus' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_raipal_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            Mock Get-RaiPalInstallation {
                [pscustomobject]@{
                    InstallPath = 'C:\Program Files\Hardware\VR\RaiPal'
                    ExePath = (Join-Path $root 'Rai-Pal.exe')
                    Version = '1.0.1'
                    LogPath = (Join-Path $root 'raipal.log')
                }
            }
            Mock Update-RaiPalInstallation {
                [pscustomobject]@{
                    Status = 'erhoeht-erforderlich'
                    Version = '1.0.1'
                    Message = 'Rai-Pal-Update 2.0.0 verfuegbar - Programm-Update im eingeschraenkten Modus uebersprungen (erfordert Administratorrechte).'
                    AvailableVersion = '2.0.0'
                }
            }
            Mock Get-Process { @() }
            Mock Start-Process { }
            Mock Wait-GameLauncherIdle { [pscustomobject]@{ ElapsedSeconds = 40; TimedOut = $false; SawProcess = $true } }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 0 } }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }
            Mock Write-Warning { }

            try {
                Invoke-RaiPalUpdate -TimeoutMinutes 5 -RestrictedMode -LogPath (Join-Path $root 'step.log')

                Should -Invoke Update-RaiPalInstallation -Times 1 -Exactly -ParameterFilter {
                    $SuppressElevationPrompt -eq $true -and $RestrictedMode -eq $true
                }
                Should -Invoke Start-Process -Times 1 -Exactly
                Should -Invoke Wait-GameLauncherIdle -Times 1 -Exactly
                Should -Invoke Write-MaintenanceEvent -Times 1 -Exactly -ParameterFilter { $EventID -eq 10805 }
                Should -Invoke Write-Warning -Times 1 -Exactly
                Should -Invoke Complete-MaintenanceStep -Times 1 -Exactly
                Should -Invoke Write-MaintenanceStepOutcome -Times 0 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Get-ProcessIoTransferTotal' {

    InModuleScope WinMaintenance {

        It 'summiert Lese- und Schreibzaehler aus Win32_Process' {
            Mock Get-CimInstance {
                param($Filter)
                if ($Filter -match 'ProcessId = 10') {
                    [pscustomobject]@{ ReadTransferCount = 100; WriteTransferCount = 20 }
                }
                elseif ($Filter -match 'ProcessId = 11') {
                    [pscustomobject]@{ ReadTransferCount = 5; WriteTransferCount = 7 }
                }
            }

            (Get-ProcessIoTransferTotal -ProcessId 10, 11) | Should -Be 132
        }

        It 'ueberspringt fehlende Prozesse' {
            Mock Get-CimInstance { $null }

            (Get-ProcessIoTransferTotal -ProcessId 99) | Should -Be 0
        }

        It 'liefert bei einer CIM-Ausnahme den bisherigen Stand' {
            Mock Get-CimInstance { throw 'CIM nicht verfuegbar' }

            (Get-ProcessIoTransferTotal -ProcessId 10, 11) | Should -Be 0
        }
    }
}

Describe 'Wait-GameLauncherIdle (E/A-Hintergrundrauschen)' {

    InModuleScope WinMaintenance {

        BeforeEach {
            $script:fakeClock = [datetime]'2026-01-01 00:00:00'
            $script:fakeIo = 1000000
            $script:fakeProcess = [pscustomobject]@{ Id = 4242; ProcessName = 'EpicGamesLauncher' }
        }

        AfterEach {
            Remove-Variable -Name fakeClock, fakeIo, fakeProcess -Scope Script -ErrorAction SilentlyContinue
        }

        It 'ignoriert kleine E/A-Aenderungen als Hintergrundrauschen' {
            Mock Get-Date { $script:fakeClock }
            Mock Start-Sleep { param([int]$Seconds) $script:fakeClock = $script:fakeClock.AddSeconds($Seconds) }
            Mock Get-Process { @($script:fakeProcess) }
            Mock Get-ProcessIoTransferTotal { $script:fakeIo += 2048; return [double]$script:fakeIo }

            $wait = Wait-GameLauncherIdle -ProcessName 'EpicGamesLauncher' -TimeoutMinutes 3 -MinimumSeconds 90 -IdleSeconds 30 -IoNoiseThresholdBytes 65536

            $wait.TimedOut | Should -Be $false
            $wait.SawProcess | Should -Be $true
            [int]$wait.ElapsedSeconds | Should -Be 90
        }

        It 'wertet kleine Aenderungen ohne Schwellwert weiter als Aktivitaet und laeuft ins Zeitlimit' {
            Mock Get-Date { $script:fakeClock }
            Mock Start-Sleep { param([int]$Seconds) $script:fakeClock = $script:fakeClock.AddSeconds($Seconds) }
            Mock Get-Process { @($script:fakeProcess) }
            Mock Get-ProcessIoTransferTotal { $script:fakeIo += 2048; return [double]$script:fakeIo }

            $wait = Wait-GameLauncherIdle -ProcessName 'EpicGamesLauncher' -TimeoutMinutes 1 -MinimumSeconds 90 -IdleSeconds 30

            $wait.TimedOut | Should -Be $true
            [int]$wait.ElapsedSeconds | Should -Be 60
        }
    }
}

Describe 'Get-KnossosInstallation' {

    InModuleScope WinMaintenance {

        It 'findet den Launcher unter einem frei gewaehlten Installationsordner' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_knossos_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $exe = Join-Path $root 'Knossos.NET.exe'
            Set-Content -LiteralPath $exe -Value 'dummy' -Encoding Ascii

            try {
                Mock Get-ItemProperty {
                    [pscustomobject]@{
                        DisplayName = 'Knossos.NET'
                        DisplayVersion = '1.3.14'
                        InstallLocation = $root
                        DisplayIcon = $exe
                    }
                }

                $result = Get-KnossosInstallation

                $result.ExePath | Should -Be $exe
                $result.InstallPath | Should -Be $root
                $result.Version | Should -Be '1.3.14'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert im Integrationstest nichts' {
            $previous = $env:WINMAINTENANCE_TEST_GAME_LAUNCHERS
            $env:WINMAINTENANCE_TEST_GAME_LAUNCHERS = '1'
            try {
                $result = Get-KnossosInstallation
                $null -eq $result | Should -Be $true
            }
            finally {
                $env:WINMAINTENANCE_TEST_GAME_LAUNCHERS = $previous
            }
        }
    }
}

Describe 'Invoke-KnossosUpdate' {

    InModuleScope WinMaintenance {

        It 'ueberspringt einen nicht installierten Launcher' {
            Mock Get-KnossosInstallation { $null }
            Mock Start-Process { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            Invoke-KnossosUpdate -TimeoutMinutes 5 -LogPath (Join-Path ([IO.Path]::GetTempPath()) 'wmint_knossos.log')

            Should -Invoke Start-Process -Times 0 -Exactly
            Should -Invoke Write-MaintenanceStepOutcome -Times 1 -Exactly -ParameterFilter { $Status -eq 'uebersprungen' }
        }

        It 'ueberspringt einen bereits laufenden Launcher' {
            Mock Get-KnossosInstallation {
                [pscustomobject]@{ ExePath = 'x'; Version = '1.3.14'; LogPath = '' }
            }
            Mock Get-Process { @([pscustomobject]@{ ProcessName = 'Knossos.NET' }) }
            Mock Start-Process { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            Invoke-KnossosUpdate -TimeoutMinutes 5 -LogPath (Join-Path ([IO.Path]::GetTempPath()) 'wmint_knossos.log')

            Should -Invoke Start-Process -Times 0 -Exactly
            Should -Invoke Write-MaintenanceStepOutcome -Times 1 -Exactly -ParameterFilter { $Status -eq 'uebersprungen' }
        }

        It 'blendet die Fenster waehrend der Wartezeit aus' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_knossos_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            Mock Get-KnossosInstallation {
                [pscustomobject]@{
                    InstallPath = $root
                    ExePath = (Join-Path $root 'Knossos.NET.exe')
                    Version = '1.3.14'
                    LogPath = (Join-Path $root 'Knossos.log')
                }
            }
            Mock Get-Process { @() }
            Mock Start-Process { }
            Mock Wait-GameLauncherIdle { [pscustomobject]@{ ElapsedSeconds = 60; TimedOut = $false; SawProcess = $true } }
            Mock Stop-StartedProcess { [pscustomobject]@{ Closed = 0; Forced = 0 } }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }

            try {
                Invoke-KnossosUpdate -TimeoutMinutes 5 -LogPath (Join-Path $root 'step.log')

                Should -Invoke Wait-GameLauncherIdle -Times 1 -Exactly -Scope It -ParameterFilter {
                    $HideWindows -eq $true -and ($ProcessName -contains 'Knossos.NET')
                }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Hide-GameLauncherWindow' {

    InModuleScope WinMaintenance {

        It 'liefert 0 ohne laufenden Launcher' {
            (Hide-GameLauncherWindow -ProcessName 'WinMaintenanceNichtGestartet') | Should -Be 0
        }

        It 'laeuft fuer den eigenen Prozess ohne Fehler durch' {
            # Ob der Testprozess ein sichtbares Konsolenfenster hat, haengt
            # vom Terminal ab; entscheidend ist, dass die Funktion nicht wirft.
            $name = (Get-Process -Id $PID).ProcessName
            $hidden = Hide-GameLauncherWindow -ProcessName $name
            ($hidden -ge 0) | Should -Be $true
        }
    }
}

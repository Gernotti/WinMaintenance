# Pester-Tests fuer die ArtCraft-Aktualisierung.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Es werden keine echten MSIs geladen oder installiert; HTTP, Signaturpruefung,
# Prozessstart und Installation sind gemockt.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

Describe 'Get-ArtCraftDefinition' {

    InModuleScope WinMaintenance {

        It 'enthaelt die installierten Apps, ArtCraft selbst und den Launcher' {
            $definitions = @(Get-ArtCraftDefinition)

            $definitions.Count | Should -Be 21
            ($definitions | Where-Object { $_.Name -eq 'SoundCraft' }).Repo | Should -Be 'storytold/soundcraft'
            ($definitions | Where-Object { $_.Name -eq 'SolidCraft' }).Repo | Should -Be 'tangency-labs/solidcraft'
            ($definitions | Where-Object { $_.Name -eq 'Craft Anything' }).Id | Should -Be 'craft-anything'
            ($definitions | Where-Object { $_.Name -eq 'ArtCraft' }).Repo | Should -Be 'storytold/artcraft'
            ($definitions | Where-Object { $_.Name -eq 'ArtCraft' }).ProcessName | Should -Be 'artcraft'
            ($definitions | Where-Object { $_.Name -eq 'ArtCraft' }).Installer | Should -Be 'Nsis'
            ($definitions | Where-Object { $_.Name -eq 'ArtCraft Launcher' }).Kind | Should -Be 'Launcher'
        }

        It 'hat eindeutige Namen und Ids' {
            $definitions = @(Get-ArtCraftDefinition)
            ($definitions | ForEach-Object { $_.Name } | Select-Object -Unique).Count | Should -Be $definitions.Count
            ($definitions | ForEach-Object { $_.Id } | Select-Object -Unique).Count | Should -Be $definitions.Count
        }
    }
}

Describe 'Get-ArtCraftInstallation' {

    InModuleScope WinMaintenance {

        It 'ordnet Deinstallationseintraege den Definitionen zu' {
            Mock Get-ItemProperty {
                @(
                    [pscustomobject]@{
                        DisplayName = 'SoundCraft'
                        DisplayVersion = '0.20.1'
                        PSChildName = '{24E49412-F379-4C6A-A749-520159E6A20F}'
                        InstallSource = 'C:\Users\Test\AppData\Local\ArtCraft Launcher\downloads\'
                    },
                    [pscustomobject]@{
                        DisplayName = 'Fremdes Programm'
                        DisplayVersion = '1.0'
                        PSChildName = '{00000000-0000-0000-0000-000000000000}'
                    }
                )
            }

            $installations = @(Get-ArtCraftInstallation)
            $installations.Count | Should -Be 1
            $installations[0].Name | Should -Be 'SoundCraft'
            $installations[0].Version | Should -Be '0.20.1'
            $installations[0].Scope | Should -Be 'PerMachine'
            $installations[0].Repo | Should -Be 'storytold/soundcraft'
        }

        It 'bevorzugt bei doppelten Uninstall-Eintraegen die hoechste Version' {
            Mock Get-ItemProperty {
                @(
                    [pscustomobject]@{
                        DisplayName = 'ArtCraft Launcher'
                        DisplayVersion = '0.19.2'
                        PSChildName = '{FB9F21B4-8E3C-4926-8BB5-12E65E7BBE86}'
                        InstallSource = 'C:\Users\Test\AppData\Local\ArtCraft Launcher\downloads\'
                    },
                    [pscustomobject]@{
                        DisplayName = 'ArtCraft Launcher'
                        DisplayVersion = '0.20.3'
                        PSChildName = '{FD04D1C4-8EF5-46A3-9C2A-6AA814CC1026}'
                        InstallSource = 'C:\Users\Test\AppData\Local\Temp\WinMaintenance_ArtCraft_Test\'
                    }
                )
            }

            $installations = @(Get-ArtCraftInstallation | Where-Object { $_.Name -eq 'ArtCraft Launcher' })
            $installations.Count | Should -Be 1
            $installations[0].Version | Should -Be '0.20.3'
        }

        It 'liefert im Integrationstest eine leere Liste' {
            $previous = $env:WINMAINTENANCE_TEST_ARTCRAFT
            try {
                $env:WINMAINTENANCE_TEST_ARTCRAFT = '1'
                @(Get-ArtCraftInstallation).Count | Should -Be 0
            }
            finally {
                $env:WINMAINTENANCE_TEST_ARTCRAFT = $previous
            }
        }
    }
}

Describe 'Get-ArtCraftRelease' {

    InModuleScope WinMaintenance {

        It 'liest Version, MSI und Pruefsumme aus der GitHub-Antwort' {
            Mock Invoke-RestMethod {
                [pscustomobject]@{
                    tag_name = 'v0.21.0'
                    assets = @(
                        [pscustomobject]@{
                            name = 'soundcraft-0.21.0-windows-x64.msi'
                            size = 16000000
                            digest = 'sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
                            browser_download_url = 'https://example.invalid/soundcraft.msi'
                        }
                    )
                }
            }

            $release = Get-ArtCraftRelease -Repo 'storytold/soundcraft'
            $release.Version | Should -Be '0.21.0'
            $release.AssetName | Should -Be 'soundcraft-0.21.0-windows-x64.msi'
            $release.Sha256 | Should -Be ('a' * 64)
            $release.AssetUrl | Should -Be 'https://example.invalid/soundcraft.msi'
        }

        It 'erkennt ArtCraft an Programmnamen im Tag und en-US-MSI' {
            Mock Invoke-RestMethod {
                [pscustomobject]@{
                    tag_name = 'artcraft-v0.41.1'
                    assets = @(
                        [pscustomobject]@{ name = 'artcraft-0.41.1-linux-x86_64.AppImage' },
                        [pscustomobject]@{
                            name = 'ArtCraft_0.41.1_x64_en-US.msi'
                            size = 47058944
                            digest = 'sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc'
                            browser_download_url = 'https://example.invalid/ArtCraft_0.41.1_x64_en-US.msi'
                        }
                    )
                }
            }

            $release = Get-ArtCraftRelease -Repo 'storytold/artcraft'
            $release.Version | Should -Be '0.41.1'
            $release.Tag | Should -Be 'artcraft-v0.41.1'
            $release.AssetName | Should -Be 'ArtCraft_0.41.1_x64_en-US.msi'
            $release.Sha256 | Should -Be ('c' * 64)
        }

        It 'waehlt mit AssetPattern das NSIS-Setup von ArtCraft' {
            Mock Invoke-RestMethod {
                [pscustomobject]@{
                    tag_name = 'artcraft-v0.41.1'
                    assets = @(
                        [pscustomobject]@{
                            name = 'ArtCraft_0.41.1_x64_en-US.msi'
                            size = 47058944
                            digest = 'sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd'
                            browser_download_url = 'https://example.invalid/ArtCraft_0.41.1_x64_en-US.msi'
                        },
                        [pscustomobject]@{
                            name = 'ArtCraft_0.41.1_x64-setup.exe'
                            size = 41991072
                            digest = 'sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee'
                            browser_download_url = 'https://example.invalid/ArtCraft_0.41.1_x64-setup.exe'
                        }
                    )
                }
            }

            $release = Get-ArtCraftRelease -Repo 'storytold/artcraft' -AssetPattern '_x64-setup\.exe$'
            $release.Version | Should -Be '0.41.1'
            $release.AssetName | Should -Be 'ArtCraft_0.41.1_x64-setup.exe'
            $release.AssetUrl | Should -Be 'https://example.invalid/ArtCraft_0.41.1_x64-setup.exe'
            $release.Sha256 | Should -Be ('e' * 64)
        }

        It 'faellt ohne digest auf SHA256SUMS.txt zurueck' {
            Mock Invoke-RestMethod {
                [pscustomobject]@{
                    tag_name = 'v0.21.0'
                    assets = @(
                        [pscustomobject]@{
                            name = 'soundcraft-0.21.0-windows-x64.msi'
                            size = 16000000
                            browser_download_url = 'https://example.invalid/soundcraft.msi'
                        },
                        [pscustomobject]@{
                            name = 'SHA256SUMS.txt'
                            browser_download_url = 'https://example.invalid/SHA256SUMS.txt'
                        }
                    )
                }
            }
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    Content = ('b' * 64) + "  soundcraft-0.21.0-windows-x64.msi`n"
                }
            }

            $release = Get-ArtCraftRelease -Repo 'storytold/soundcraft'
            $release.Sha256 | Should -Be ('b' * 64)
        }

        It 'liefert nichts ohne Windows-x64-MSI' {
            Mock Invoke-RestMethod {
                [pscustomobject]@{
                    tag_name = 'v0.21.0'
                    assets = @(
                        [pscustomobject]@{ name = 'soundcraft-0.21.0-linux-x86_64.deb' }
                    )
                }
            }

            $release = Get-ArtCraftRelease -Repo 'storytold/soundcraft'
            ($null -eq $release) | Should -Be $true
        }

        It 'lehnt Asset-Namen mit Pfadanteilen ab' {
            Mock Invoke-RestMethod {
                [pscustomobject]@{
                    tag_name = 'v0.21.0'
                    assets = @(
                        [pscustomobject]@{
                            name = '..\..\evil-windows-x64.msi'
                            size = 1
                            browser_download_url = 'https://example.invalid/evil.msi'
                        }
                    )
                }
            }

            $release = Get-ArtCraftRelease -Repo 'storytold/soundcraft'
            ($null -eq $release) | Should -Be $true
        }
    }
}

Describe 'Invoke-ArtCraftInstallation' {

    InModuleScope WinMaintenance {

        It 'installiert unsignierte Pakete direkt mit msiexec /qn' {
            Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }

            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            try {
                $msi = Join-Path $work 'solidcraft-0.42.0-windows-x64.msi'
                Set-Content -LiteralPath $msi -Value 'dummy' -Encoding Ascii
                $result = @(Invoke-ArtCraftInstallation -Package @(
                        [pscustomobject]@{
                            Name = 'SolidCraft'
                            Id = 'solidcraft'
                            FilePath = $msi
                            Sha256 = ('c' * 64)
                            Scope = 'PerMachine'
                            UseLauncher = $false
                        }
                    ) -WorkDirectory $work)

                $result.Count | Should -Be 1
                $result[0].Method | Should -Be 'MSI'
                $result[0].ExitCode | Should -Be 0
                Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
                    $ArgumentList -like '*/i * */qn *ALLUSERS=1*'
                }
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'schreibt fuer signierte Pakete ein Manifest und liest die Ergebnisdatei' {
            Mock Start-Process {
                $argText = [string]($ArgumentList -join ' ')
                $manifest = [regex]::Match($argText, '"([^"]+\.json)"').Groups[1].Value
                $data = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
                $results = [IO.Path]::ChangeExtension($manifest, '.results')
                [IO.File]::WriteAllText($results, $data.token + "`nsoundcraft`t0`n", (New-Object Text.UTF8Encoding($false)))
                [pscustomobject]@{ ExitCode = 0 }
            }

            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            try {
                $msi = Join-Path $work 'soundcraft-0.21.0-windows-x64.msi'
                Set-Content -LiteralPath $msi -Value 'dummy' -Encoding Ascii
                $launcher = Join-Path $work 'artcraft-launcher.exe'
                Set-Content -LiteralPath $launcher -Value 'dummy' -Encoding Ascii
                $result = @(Invoke-ArtCraftInstallation -Package @(
                        [pscustomobject]@{
                            Name = 'SoundCraft'
                            Id = 'soundcraft'
                            FilePath = $msi
                            Sha256 = ('d' * 64)
                            Scope = 'PerMachine'
                            UseLauncher = $true
                        }
                    ) -LauncherPath $launcher -WorkDirectory $work)

                $result.Count | Should -Be 1
                $result[0].Method | Should -Be 'Launcher'
                $result[0].ExitCode | Should -Be 0
                Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
                    $ArgumentList[0] -eq '--install-msis'
                }
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet ein fehlendes Launcher-Paket als Fehler' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            try {
                $result = @(Invoke-ArtCraftInstallation -Package @(
                        [pscustomobject]@{
                            Name = 'SoundCraft'
                            Id = 'soundcraft'
                            FilePath = (Join-Path $work 'x.msi')
                            Sha256 = ('e' * 64)
                            Scope = 'PerMachine'
                            UseLauncher = $true
                        }
                    ) -LauncherPath (Join-Path $work 'fehlt.exe') -WorkDirectory $work)

                $result[0].ExitCode | Should -Be -1
                $result[0].Detail | Should -Match 'Launcher nicht gefunden'
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'installiert NSIS-Pakete still mit /S /NS' {
            Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }

            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            try {
                $setup = Join-Path $work 'ArtCraft_0.41.1_x64-setup.exe'
                Set-Content -LiteralPath $setup -Value 'dummy' -Encoding Ascii
                $result = @(Invoke-ArtCraftInstallation -Package @(
                        [pscustomobject]@{
                            Name = 'ArtCraft'
                            Id = 'artcraft'
                            FilePath = $setup
                            Sha256 = ('f' * 64)
                            Scope = 'PerUser'
                            Installer = 'Nsis'
                            UseLauncher = $false
                        }
                    ) -WorkDirectory $work)

                $result.Count | Should -Be 1
                $result[0].Method | Should -Be 'NSIS'
                $result[0].ExitCode | Should -Be 0
                Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
                    $FilePath -eq $setup -and ($ArgumentList -contains '/S') -and ($ArgumentList -contains '/NS')
                }
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Test-TransientNetworkError' {

    InModuleScope WinMaintenance {

        It 'erkennt einen Verbindungs-Timeout' {
            $exception = New-Object System.Net.WebException('Ein Verbindungsversuch ist fehlgeschlagen, da die Gegenstelle nach einer bestimmten Zeitspanne nicht richtig reagiert hat.')
            $record = New-Object System.Management.Automation.ErrorRecord($exception, 'test', [System.Management.Automation.ErrorCategory]::ConnectionError, $null)

            Test-TransientNetworkError -ErrorRecord $record | Should -Be $true
        }

        It 'lehnt einen gewoehnlichen Anwendungsfehler ab' {
            $exception = New-Object System.InvalidOperationException('ungueltige Version')
            $record = New-Object System.Management.Automation.ErrorRecord($exception, 'test', [System.Management.Automation.ErrorCategory]::InvalidData, $null)

            Test-TransientNetworkError -ErrorRecord $record | Should -Be $false
        }

        It 'erkennt einen Timeout in der Werkzeugausgabe' {
            Test-TransientNetworkError -Text 'Sorry, but: Timeout was reached' | Should -Be $true
        }

        It 'lehnt eine gewoehnliche Werkzeugausgabe ab' {
            Test-TransientNetworkError -Text 'Der Befehl ist fehlgeschlagen.' | Should -Be $false
        }
    }
}

Describe 'Update-ArtCraftApplication' {

    InModuleScope WinMaintenance {

        It 'wirft bei einem unbekannten Namen' {
            $thrown = $null
            try { Update-ArtCraftApplication -Name 'GibtEsNicht' } catch { $thrown = $_.Exception.Message }
            $thrown | Should -Match 'Unbekannte ArtCraft-Anwendungen'
        }

        It 'ueberspringt den Schritt ohne installierte ArtCraft-Anwendung' {
            Mock Get-ArtCraftInstallation { @() }
            Mock Write-EventLog { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-ArtCraftApplication -WarningAction SilentlyContinue -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'Keine ArtCraft-Anwendung installiert'
                $content | Should -Match 'ArtCraft: 0 aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'behandelt einen Netzwerkfehler bei der Release-Abfrage als Warnung' {
            Mock Get-ArtCraftInstallation {
                @([pscustomobject]@{
                        Name = 'SoundCraft'
                        Id = 'soundcraft'
                        Repo = 'storytold/soundcraft'
                        ProcessName = 'soundcraft'
                        Kind = 'App'
                        Version = '0.20.1'
                        Scope = 'PerMachine'
                    })
            }
            Mock Get-Process { @() }
            Mock Get-ArtCraftRelease {
                throw (New-Object System.Net.WebException('Ein Verbindungsversuch ist fehlgeschlagen, da die Gegenstelle nach einer bestimmten Zeitspanne nicht richtig reagiert hat.'))
            }
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                { Update-ArtCraftApplication -SkipElevation -LogPath $log } | Should -Not -Throw
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'Release-Abfrage wegen Netzwerkfehler uebersprungen'
                $content | Should -Match 'ArtCraft: 0 aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen, 1 Netzwerkfehler'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11105 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'behandelt einen Download-Timeout als Warnung' {
            Mock Get-ArtCraftInstallation {
                @([pscustomobject]@{
                        Name = 'SoundCraft'
                        Id = 'soundcraft'
                        Repo = 'storytold/soundcraft'
                        ProcessName = 'soundcraft'
                        Kind = 'App'
                        Version = '0.20.1'
                        Scope = 'PerMachine'
                    })
            }
            Mock Get-ArtCraftRelease {
                [pscustomobject]@{
                    Version = '0.21.0'
                    AssetName = 'soundcraft-0.21.0-windows-x64.msi'
                    AssetUrl = 'https://example.invalid/soundcraft.msi'
                    Sha256 = ('9' * 64)
                    SizeBytes = 16000000
                }
            }
            Mock Save-ArtCraftAsset { throw (New-Object System.TimeoutException('Download-Timeout')) }
            Mock Get-Process { @() }
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                { Update-ArtCraftApplication -SkipElevation -LogPath $log } | Should -Not -Throw
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'Download wegen Netzwerkfehler uebersprungen'
                $content | Should -Match 'ArtCraft: 0 aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen, 1 Netzwerkfehler'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11105 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet bereits aktuelle Anwendungen ohne Download' {
            Mock Get-ArtCraftInstallation {
                @([pscustomobject]@{
                        Name = 'SoundCraft'
                        Id = 'soundcraft'
                        Repo = 'storytold/soundcraft'
                        ProcessName = 'soundcraft'
                        Kind = 'App'
                        Version = '0.20.1'
                        Scope = 'PerMachine'
                    })
            }
            Mock Get-ArtCraftRelease {
                [pscustomobject]@{ Version = '0.20.1'; AssetName = 'soundcraft.msi'; AssetUrl = 'https://example.invalid/x'; Sha256 = ('f' * 64); SizeBytes = 1 }
            }
            Mock Save-ArtCraftAsset { throw 'Download darf nicht stattfinden' }
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-ArtCraftApplication -SkipElevation -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'SoundCraft: bereits aktuell'
                $content | Should -Match 'ArtCraft: 0 aktualisiert, 1 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
                Should -Invoke Save-ArtCraftAsset -Times 0 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'laedt, prueft und installiert ein neueres Paket' {
            $marker = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_marker_' + [guid]::NewGuid().ToString('N'))
            Mock Get-ArtCraftInstallation {
                if (Test-Path -LiteralPath $marker) {
                    @([pscustomobject]@{
                            Name = 'SoundCraft'
                            Id = 'soundcraft'
                            Repo = 'storytold/soundcraft'
                            ProcessName = 'soundcraft'
                            Kind = 'App'
                            Version = '0.21.0'
                            Scope = 'PerMachine'
                        })
                }
                else {
                    Set-Content -LiteralPath $marker -Value 'seen' -Encoding Ascii
                    @([pscustomobject]@{
                            Name = 'SoundCraft'
                            Id = 'soundcraft'
                            Repo = 'storytold/soundcraft'
                            ProcessName = 'soundcraft'
                            Kind = 'App'
                            Version = '0.20.1'
                            Scope = 'PerMachine'
                        })
                }
            }
            Mock Get-ArtCraftRelease {
                [pscustomobject]@{
                    Version = '0.21.0'
                    AssetName = 'soundcraft-0.21.0-windows-x64.msi'
                    AssetUrl = 'https://example.invalid/soundcraft.msi'
                    Sha256 = ('1' * 64)
                    SizeBytes = 16000000
                }
            }
            Mock Save-ArtCraftAsset {
                param($Uri, $OutFile)
                $null = $Uri
                Set-Content -LiteralPath $OutFile -Value 'dummy' -Encoding Ascii
            }
            Mock Get-FileHash { [pscustomobject]@{ Hash = ('1' * 64) } }
            Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'NotSigned'; SignerCertificate = $null } }
            Mock Get-Process { @() }
            Mock Invoke-ArtCraftInstallation {
                @([pscustomobject]@{ Name = 'SoundCraft'; Id = 'soundcraft'; Method = 'MSI'; ExitCode = 0; Detail = '' })
            }
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-ArtCraftApplication -SkipElevation -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'SoundCraft: aktualisiert auf 0.21.0'
                $content | Should -Match 'ArtCraft: 1 aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
                Should -Invoke Invoke-ArtCraftInstallation -Times 1 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
            }
        }

        It 'installiert Benutzer-MSI-Pakete direkt im Benutzerprofil' {
            $marker = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_user_' + [guid]::NewGuid().ToString('N'))
            Mock Get-ArtCraftInstallation {
                if (Test-Path -LiteralPath $marker) {
                    @([pscustomobject]@{
                            Name = 'BeispielCraft'
                            Id = 'beispielcraft'
                            Repo = 'storytold/beispielcraft'
                            ProcessName = 'beispielcraft'
                            Kind = 'App'
                            Version = '1.0.1'
                            Scope = 'PerUser'
                        })
                }
                else {
                    Set-Content -LiteralPath $marker -Value 'seen' -Encoding Ascii
                    @([pscustomobject]@{
                            Name = 'BeispielCraft'
                            Id = 'beispielcraft'
                            Repo = 'storytold/beispielcraft'
                            ProcessName = 'beispielcraft'
                            Kind = 'App'
                            Version = '1.0.0'
                            Scope = 'PerUser'
                        })
                }
            }
            Mock Get-ArtCraftRelease {
                [pscustomobject]@{
                    Version = '1.0.1'
                    AssetName = 'beispielcraft_1.0.1_x64_en-US.msi'
                    AssetUrl = 'https://example.invalid/beispielcraft_1.0.1_x64_en-US.msi'
                    Sha256 = ('3' * 64)
                    SizeBytes = 47058944
                }
            }
            Mock Save-ArtCraftAsset {
                param($Uri, $OutFile)
                $null = $Uri
                Set-Content -LiteralPath $OutFile -Value 'dummy' -Encoding Ascii
            }
            Mock Get-FileHash { [pscustomobject]@{ Hash = ('3' * 64) } }
            Mock Get-AuthenticodeSignature {
                [pscustomobject]@{
                    Status = 'Valid'
                    SignerCertificate = [pscustomobject]@{ Thumbprint = 'ABC123' }
                }
            }
            Mock Get-Process { @() }
            Mock Invoke-ArtCraftInstallation {
                @([pscustomobject]@{ Name = 'BeispielCraft'; Id = 'beispielcraft'; Method = 'MSI'; ExitCode = 0; Detail = '' })
            }
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-ArtCraftApplication -SkipElevation -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'BeispielCraft: Benutzerinstallation, direkte MSI-Installation im Benutzerprofil\.'
                $content | Should -Match 'BeispielCraft: aktualisiert auf 1\.0\.1'
                Should -Invoke Invoke-ArtCraftInstallation -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Package[0].UseLauncher -eq $false
                }
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
            }
        }

        It 'aktualisiert ArtCraft selbst ueber das stille NSIS-Setup' {
            $marker = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_nsis_' + [guid]::NewGuid().ToString('N'))
            Mock Get-ArtCraftInstallation {
                if (Test-Path -LiteralPath $marker) {
                    @([pscustomobject]@{
                            Name = 'ArtCraft'
                            Id = 'artcraft'
                            Repo = 'storytold/artcraft'
                            ProcessName = 'artcraft'
                            Kind = 'App'
                            Installer = 'Nsis'
                            Version = '0.41.1'
                            Scope = 'PerUser'
                        })
                }
                else {
                    Set-Content -LiteralPath $marker -Value 'seen' -Encoding Ascii
                    @([pscustomobject]@{
                            Name = 'ArtCraft'
                            Id = 'artcraft'
                            Repo = 'storytold/artcraft'
                            ProcessName = 'artcraft'
                            Kind = 'App'
                            Installer = 'Nsis'
                            Version = '0.41.0'
                            Scope = 'PerUser'
                        })
                }
            }
            Mock Get-ArtCraftRelease {
                [pscustomobject]@{
                    Version = '0.41.1'
                    AssetName = 'ArtCraft_0.41.1_x64-setup.exe'
                    AssetUrl = 'https://example.invalid/ArtCraft_0.41.1_x64-setup.exe'
                    Sha256 = ('4' * 64)
                    SizeBytes = 41991072
                }
            }
            Mock Save-ArtCraftAsset {
                param($Uri, $OutFile)
                $null = $Uri
                Set-Content -LiteralPath $OutFile -Value 'dummy' -Encoding Ascii
            }
            Mock Get-FileHash { [pscustomobject]@{ Hash = ('4' * 64) } }
            Mock Get-Process { @() }
            Mock Invoke-ArtCraftInstallation {
                @([pscustomobject]@{ Name = 'ArtCraft'; Id = 'artcraft'; Method = 'NSIS'; ExitCode = 0; Detail = '' })
            }
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-ArtCraftApplication -SkipElevation -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'ArtCraft: NSIS-Setup, stille Installation mit /S /NS\.'
                $content | Should -Match 'ArtCraft: aktualisiert auf 0\.41\.1'
                Should -Invoke Get-ArtCraftRelease -Times 1 -Exactly -Scope It -ParameterFilter {
                    $AssetPattern -match 'setup'
                }
                Should -Invoke Invoke-ArtCraftInstallation -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Package[0].Installer -eq 'Nsis'
                }
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
            }
        }

        It 'zaehlt Exit-Code 1618 als uebersprungen statt fehlgeschlagen' {
            Mock Get-ArtCraftInstallation {
                @([pscustomobject]@{
                        Name = 'SoundCraft'
                        Id = 'soundcraft'
                        Repo = 'storytold/soundcraft'
                        ProcessName = 'soundcraft'
                        Kind = 'App'
                        Version = '0.20.1'
                        Scope = 'PerMachine'
                    })
            }
            Mock Get-ArtCraftRelease {
                [pscustomobject]@{
                    Version = '0.21.0'
                    AssetName = 'soundcraft-0.21.0-windows-x64.msi'
                    AssetUrl = 'https://example.invalid/soundcraft.msi'
                    Sha256 = ('2' * 64)
                    SizeBytes = 16000000
                }
            }
            Mock Save-ArtCraftAsset {
                param($Uri, $OutFile)
                $null = $Uri
                Set-Content -LiteralPath $OutFile -Value 'dummy' -Encoding Ascii
            }
            Mock Get-FileHash { [pscustomobject]@{ Hash = ('2' * 64) } }
            Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'NotSigned'; SignerCertificate = $null } }
            Mock Get-Process { @() }
            Mock Invoke-ArtCraftInstallation {
                @([pscustomobject]@{ Name = 'SoundCraft'; Id = 'soundcraft'; Method = 'Launcher'; ExitCode = 1618; Detail = '' })
            }
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-ArtCraftApplication -SkipElevation -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'SoundCraft: uebersprungen - ein anderer Installationsvorgang laeuft \(Exit-Code 1618\)'
                $content | Should -Match 'ArtCraft: 0 aktualisiert, 0 bereits aktuell, 1 uebersprungen, 0 fehlgeschlagen'
                $content | Should -Match 'erledigt nach'
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erhoeht den gesamten Ablauf einmal statt je Programm' {
            Mock Get-ArtCraftInstallation {
                @([pscustomobject]@{
                        Name = 'SoundCraft'
                        Id = 'soundcraft'
                        Repo = 'storytold/soundcraft'
                        ProcessName = 'soundcraft'
                        Kind = 'App'
                        Version = '0.20.1'
                        Scope = 'PerMachine'
                    })
            }
            Mock Test-IsElevated { $false }
            Mock Invoke-ElevatedCommand { 0 }
            Mock Get-CurrentPowerShellExecutable { [pscustomobject]@{ Path = 'powershell.exe' } }
            Mock Write-EventLog { }
            $script:MaintenanceForceCurrentContext = $false

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-ArtCraftApplication -LogPath $log
                Should -Invoke Invoke-ElevatedCommand -Times 1 -Exactly -ParameterFilter {
                    $ArgumentList -contains '-File'
                }
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

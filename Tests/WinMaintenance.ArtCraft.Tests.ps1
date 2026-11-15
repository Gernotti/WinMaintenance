# Pester-Tests fuer die ArtCraft-Aktualisierung.
# Geschrieben fuer Pester 3.4 ("Should Be") und beide Engines (5.1 und 7).
#
# Es werden keine echten MSIs geladen oder installiert; HTTP, Signaturpruefung,
# Prozessstart und Installation sind gemockt.

$repoRoot = Split-Path -Parent $PSScriptRoot
$moduleRoot = Join-Path $repoRoot 'WinMaintenance'
$manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

Import-Module $manifest -Force

Describe 'Get-ArtCraftDefinition' {

    InModuleScope WinMaintenance {

        It 'enthaelt die installierten Apps und den Launcher' {
            $definitions = @(Get-ArtCraftDefinition)

            $definitions.Count | Should Be 20
            ($definitions | Where-Object { $_.Name -eq 'SoundCraft' }).Repo | Should Be 'storytold/soundcraft'
            ($definitions | Where-Object { $_.Name -eq 'SolidCraft' }).Repo | Should Be 'tangency-labs/solidcraft'
            ($definitions | Where-Object { $_.Name -eq 'Craft Anything' }).Id | Should Be 'craft-anything'
            ($definitions | Where-Object { $_.Name -eq 'ArtCraft Launcher' }).Kind | Should Be 'Launcher'
        }

        It 'hat eindeutige Namen und Ids' {
            $definitions = @(Get-ArtCraftDefinition)
            ($definitions | ForEach-Object { $_.Name } | Select-Object -Unique).Count | Should Be $definitions.Count
            ($definitions | ForEach-Object { $_.Id } | Select-Object -Unique).Count | Should Be $definitions.Count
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
            $installations.Count | Should Be 1
            $installations[0].Name | Should Be 'SoundCraft'
            $installations[0].Version | Should Be '0.20.1'
            $installations[0].Scope | Should Be 'PerMachine'
            $installations[0].Repo | Should Be 'storytold/soundcraft'
        }

        It 'liefert im Integrationstest eine leere Liste' {
            $previous = $env:WINMAINTENANCE_TEST_ARTCRAFT
            try {
                $env:WINMAINTENANCE_TEST_ARTCRAFT = '1'
                @(Get-ArtCraftInstallation).Count | Should Be 0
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
            $release.Version | Should Be '0.21.0'
            $release.MsiName | Should Be 'soundcraft-0.21.0-windows-x64.msi'
            $release.Sha256 | Should Be ('a' * 64)
            $release.MsiUrl | Should Be 'https://example.invalid/soundcraft.msi'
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
            $release.Sha256 | Should Be ('b' * 64)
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
            ($null -eq $release) | Should Be $true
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
                            MsiPath = $msi
                            Sha256 = ('c' * 64)
                            Scope = 'PerMachine'
                            UseLauncher = $false
                        }
                    ) -WorkDirectory $work)

                $result.Count | Should Be 1
                $result[0].Method | Should Be 'MSI'
                $result[0].ExitCode | Should Be 0
                Assert-MockCalled Start-Process -Times 1 -Exactly -ParameterFilter {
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
                            MsiPath = $msi
                            Sha256 = ('d' * 64)
                            Scope = 'PerMachine'
                            UseLauncher = $true
                        }
                    ) -LauncherPath $launcher -WorkDirectory $work)

                $result.Count | Should Be 1
                $result[0].Method | Should Be 'Launcher'
                $result[0].ExitCode | Should Be 0
                Assert-MockCalled Start-Process -Times 1 -Exactly -ParameterFilter {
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
                            MsiPath = (Join-Path $work 'x.msi')
                            Sha256 = ('e' * 64)
                            Scope = 'PerMachine'
                            UseLauncher = $true
                        }
                    ) -LauncherPath (Join-Path $work 'fehlt.exe') -WorkDirectory $work)

                $result[0].ExitCode | Should Be -1
                $result[0].Detail | Should Match 'Launcher nicht gefunden'
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-ArtCraftApplication' {

    InModuleScope WinMaintenance {

        It 'wirft bei einem unbekannten Namen' {
            $thrown = $null
            try { Update-ArtCraftApplication -Name 'GibtEsNicht' } catch { $thrown = $_.Exception.Message }
            $thrown | Should Match 'Unbekannte ArtCraft-Anwendungen'
        }

        It 'ueberspringt den Schritt ohne installierte ArtCraft-Anwendung' {
            Mock Get-ArtCraftInstallation { @() }
            Mock Write-EventLog { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-ArtCraftApplication -WarningAction SilentlyContinue -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should Match 'Keine ArtCraft-Anwendung installiert'
                $content | Should Match 'ArtCraft: 0 aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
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
                [pscustomobject]@{ Version = '0.20.1'; MsiName = 'soundcraft.msi'; MsiUrl = 'https://example.invalid/x'; Sha256 = ('f' * 64); SizeBytes = 1 }
            }
            Mock Invoke-WebRequest { throw 'Download darf nicht stattfinden' }
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-ArtCraftApplication -SkipElevation -LogPath $log
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should Match 'SoundCraft: bereits aktuell'
                $content | Should Match 'ArtCraft: 0 aktualisiert, 1 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
                Assert-MockCalled Invoke-WebRequest -Times 0 -Exactly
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
                    MsiName = 'soundcraft-0.21.0-windows-x64.msi'
                    MsiUrl = 'https://example.invalid/soundcraft.msi'
                    Sha256 = ('1' * 64)
                    SizeBytes = 16000000
                }
            }
            Mock Invoke-WebRequest {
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
                $content | Should Match 'SoundCraft: aktualisiert auf 0.21.0'
                $content | Should Match 'ArtCraft: 1 aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
                Assert-MockCalled Invoke-ArtCraftInstallation -Times 1 -Exactly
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
                    MsiName = 'soundcraft-0.21.0-windows-x64.msi'
                    MsiUrl = 'https://example.invalid/soundcraft.msi'
                    Sha256 = ('2' * 64)
                    SizeBytes = 16000000
                }
            }
            Mock Invoke-WebRequest {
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
                $content | Should Match 'SoundCraft: uebersprungen - ein anderer Installationsvorgang laeuft \(Exit-Code 1618\)'
                $content | Should Match 'ArtCraft: 0 aktualisiert, 0 bereits aktuell, 1 uebersprungen, 0 fehlgeschlagen'
                $content | Should Match 'erledigt nach'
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
            Mock Get-PreferredPowerShellExecutable { $null }
            Mock Write-EventLog { }
            $script:MaintenanceForceCurrentContext = $false

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_artcraft_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-ArtCraftApplication -LogPath $log
                Assert-MockCalled Invoke-ElevatedCommand -Times 1 -Exactly -ParameterFilter {
                    $ArgumentList -contains '-File'
                }
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

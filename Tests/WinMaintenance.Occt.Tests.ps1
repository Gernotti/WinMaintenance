# Pester-Tests fuer die OCCT-Aktualisierung in Schritt 13 (CLI-Tools).
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Es wird nichts heruntergeladen und keine echte OCCT-Installation
# veraendert; HTTP, Prozesse, Signatur und Rechte sind gemockt, Dateien
# liegen in temporaeren Ordnern.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

Describe 'Get-OcctInstallation' {

    InModuleScope WinMaintenance {

        It 'erkennt OCCT.exe und die Konfiguration im angegebenen Ordner' {
            $previous = $env:WINMAINTENANCE_TEST_OCCT
            Remove-Item Env:\WINMAINTENANCE_TEST_OCCT -ErrorAction SilentlyContinue
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_occt_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $exe = Join-Path $root 'OCCT.exe'
            Set-Content -LiteralPath $exe -Value 'dummy' -Encoding Ascii
            Set-Content -LiteralPath (Join-Path $root 'OCCT.config.json') -Value '{}' -Encoding Ascii
            try {
                $installation = Get-OcctInstallation -Path $root

                $installation.Path | Should -Be $root
                $installation.ExePath | Should -Be $exe
                $installation.ConfigPath | Should -Be (Join-Path $root 'OCCT.config.json')
                $installation.ConfigExists | Should -Be $true
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
                if ($null -ne $previous) { $env:WINMAINTENANCE_TEST_OCCT = $previous }
            }
        }

        It 'akzeptiert auch den vollstaendigen Pfad zur EXE' {
            $previous = $env:WINMAINTENANCE_TEST_OCCT
            Remove-Item Env:\WINMAINTENANCE_TEST_OCCT -ErrorAction SilentlyContinue
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_occt_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $exe = Join-Path $root 'OCCT.exe'
            Set-Content -LiteralPath $exe -Value 'dummy' -Encoding Ascii
            try {
                $installation = Get-OcctInstallation -Path $exe

                $installation.ExePath | Should -Be $exe
                $installation.ConfigExists | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
                if ($null -ne $previous) { $env:WINMAINTENANCE_TEST_OCCT = $previous }
            }
        }

        It 'liefert ohne OCCT.exe nichts' {
            $previous = $env:WINMAINTENANCE_TEST_OCCT
            Remove-Item Env:\WINMAINTENANCE_TEST_OCCT -ErrorAction SilentlyContinue
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_occt_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            try {
                (Get-OcctInstallation -Path $root) | Should -Be $null
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
                if ($null -ne $previous) { $env:WINMAINTENANCE_TEST_OCCT = $previous }
            }
        }

        It 'liefert im Integrationstest nichts' {
            $previous = $env:WINMAINTENANCE_TEST_OCCT
            $env:WINMAINTENANCE_TEST_OCCT = '1'
            try {
                Get-OcctInstallation | Should -BeNullOrEmpty
            }
            finally {
                if ($null -eq $previous) { Remove-Item Env:\WINMAINTENANCE_TEST_OCCT -ErrorAction SilentlyContinue }
                else { $env:WINMAINTENANCE_TEST_OCCT = $previous }
            }
        }
    }
}

Describe 'Get-OcctRelease' {

    InModuleScope WinMaintenance {

        It 'waehlt die hoechste Version und liest URL, SHA-256 und Datum' {
            Mock Invoke-RestMethod {
                if ([string]$Uri -like '*api.github.com*') {
                    @(
                        [pscustomobject]@{ name = 'Mono' },
                        [pscustomobject]@{ name = '17.2.7.0' },
                        [pscustomobject]@{ name = '18.0.2.0' },
                        [pscustomobject]@{ name = '18.0.10.0' }
                    )
                }
                else {
                    @'
Installers:
- Architecture: x64
  InstallerUrl: https://www.ocbase.com/download/edition:Personal/version:18.0.10/os:Windows
  InstallerSha256: AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
ReleaseDate: 2026-12-15
'@
                }
            }

            $release = Get-OcctRelease

            $release.Version | Should -Be '18.0.10.0'
            $release.DownloadUrl | Should -Be 'https://www.ocbase.com/download/edition:Personal/version:18.0.10/os:Windows'
            $release.Sha256 | Should -Be ('a' * 64)
            $release.ReleaseDate | Should -Be '2026-12-15'
            $release.ManifestUrl | Should -Match '18\.0\.10\.0/OCBase\.OCCT\.Personal\.installer\.yaml$'
        }

        It 'meldet einen Fehler, wenn keine Version gefunden wird' {
            Mock Invoke-RestMethod { @([pscustomobject]@{ name = 'Mono' }) }

            $message = ''
            try { Get-OcctRelease } catch { $message = $_.Exception.Message }
            $message | Should -Match 'keine Version'
        }

        It 'meldet einen Fehler, wenn die SHA-256 fehlt' {
            Mock Invoke-RestMethod {
                if ([string]$Uri -like '*api.github.com*') {
                    @([pscustomobject]@{ name = '18.0.2.0' })
                }
                else {
                    'InstallerUrl: https://www.ocbase.com/download/edition:Personal/version:18.0.2/os:Windows'
                }
            }

            $message = ''
            try { Get-OcctRelease } catch { $message = $_.Exception.Message }
            $message | Should -Match 'keine gueltige SHA-256'
        }
    }
}

Describe 'Update-Occt' {

    InModuleScope WinMaintenance {

        BeforeEach {
            $script:MaintenanceForceCurrentContext = $false
            Mock Write-EventLog { }
            Mock Get-MaintenanceTempRoot { [IO.Path]::GetTempPath() }
        }

        It 'ueberspringt fehlendes OCCT mit Warnung 11305' {
            Mock Get-OcctInstallation { $null }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_occt_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $result = Update-Occt -LogPath $log -WarningAction SilentlyContinue

                $result.Status | Should -Be 'uebersprungen'
                (Get-Content -LiteralPath $log -Raw) | Should -Match 'OCCT nicht gefunden - Schritt uebersprungen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11305 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt bei laufendem OCCT' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_occt_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $exe = Join-Path $root 'OCCT.exe'
            Set-Content -LiteralPath $exe -Value 'old' -Encoding Ascii
            Mock Get-OcctInstallation {
                [pscustomobject]@{ Path = $root; ExePath = $exe; ConfigPath = (Join-Path $root 'OCCT.config.json'); ConfigExists = $false; Version = '' }
            }
            Mock Get-Process { @([pscustomobject]@{ ProcessName = 'OCCT' }) }
            Mock Get-OcctRelease { throw 'darf nicht abgefragt werden' }

            $log = Join-Path $root 'occt.log'
            try {
                $result = Update-Occt -LogPath $log -WarningAction SilentlyContinue

                $result.Status | Should -Be 'uebersprungen'
                (Get-Content -LiteralPath $log -Raw) | Should -Match 'OCCT laeuft bereits - Schritt uebersprungen'
                Should -Invoke Get-OcctRelease -Times 0 -Exactly
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11305 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erkennt eine bereits aktuelle Installation am SHA-256' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_occt_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $exe = Join-Path $root 'OCCT.exe'
            Set-Content -LiteralPath $exe -Value 'old' -Encoding Ascii
            $oldHash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
            Mock Get-OcctInstallation {
                [pscustomobject]@{ Path = $root; ExePath = $exe; ConfigPath = (Join-Path $root 'OCCT.config.json'); ConfigExists = $false; Version = '' }
            }
            Mock Get-Process { @() }
            Mock Get-OcctRelease {
                [pscustomobject]@{
                    Version = '18.0.2.0'
                    DownloadUrl = 'https://example.invalid/OCCT.exe'
                    Sha256 = $oldHash
                    ReleaseDate = '2026-12-15'
                }
            }
            Mock Invoke-WebRequest { }
            Mock Test-IsElevated { $false }

            $log = Join-Path $root 'occt.log'
            try {
                $result = Update-Occt -LogPath $log

                $result.Status | Should -Be 'bereits aktuell'
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'OCCT: bereits aktuell \(18\.0\.2\.0\)'
                Should -Invoke Invoke-WebRequest -Times 0 -Exactly
                Should -Invoke Write-EventLog -Times 0 -Exactly -ParameterFilter { $EventId -in 11305, 11306 }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'laedt die neue EXE, prueft SHA-256 und Signatur und behaelt die Konfiguration' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_occt_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $exe = Join-Path $root 'OCCT.exe'
            $config = Join-Path $root 'OCCT.config.json'
            Set-Content -LiteralPath $exe -Value 'old-occt' -Encoding Ascii
            $configText = '{"Version":1210,"CheckForUpdates":"Stable"}'
            [IO.File]::WriteAllText($config, $configText, (New-Object Text.UTF8Encoding $false))
            $newBytes = [Text.Encoding]::UTF8.GetBytes('new-occt-content')
            $newHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($newBytes)).Replace('-', '').ToLowerInvariant()
            Mock Get-OcctInstallation {
                [pscustomobject]@{ Path = $root; ExePath = $exe; ConfigPath = $config; ConfigExists = $true; Version = '' }
            }
            Mock Get-Process { @() }
            Mock Get-OcctRelease {
                [pscustomobject]@{
                    Version = '18.0.2.0'
                    DownloadUrl = 'https://example.invalid/OCCT.exe'
                    Sha256 = $newHash
                    ReleaseDate = '2026-12-15'
                }
            }
            Mock Invoke-WebRequest { [IO.File]::WriteAllBytes($OutFile, $newBytes) }
            Mock Get-AuthenticodeSignature {
                [pscustomobject]@{
                    Status = 'Valid'
                    SignerCertificate = [pscustomobject]@{ Subject = 'CN=OCBASE, O=OCBASE' }
                }
            }
            Mock Test-IsElevated { $true }

            $log = Join-Path $root 'occt.log'
            try {
                $result = Update-Occt -Path $root -LogPath $log

                $result.Status | Should -Be 'aktualisiert'
                ([IO.File]::ReadAllBytes($exe) -join ',') | Should -Be ($newBytes -join ',')
                ([IO.File]::ReadAllText($config)) | Should -Be $configText
                $content = Get-Content -LiteralPath $log -Raw
                $content | Should -Match 'OCCT: Download \d+ Bytes, SHA-256 [0-9a-f]{64} geprueft\.'
                $content | Should -Match 'OCCT: Signatur gueltig \(CN=OCBASE, O=OCBASE\)'
                $content | Should -Match 'OCCT aktualisiert: unbekannt -> 18\.0\.2\.0'
                @(Get-ChildItem -LiteralPath $root -Filter '*.new' -Force).Count | Should -Be 0
                @(Get-ChildItem -LiteralPath $root -Filter '*.bak' -Force).Count | Should -Be 0
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11304 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Information
                }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'bricht bei falscher SHA-256 ab und laesst die alte EXE unveraendert' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_occt_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $exe = Join-Path $root 'OCCT.exe'
            Set-Content -LiteralPath $exe -Value 'old-occt' -Encoding Ascii
            Mock Get-OcctInstallation {
                [pscustomobject]@{ Path = $root; ExePath = $exe; ConfigPath = (Join-Path $root 'OCCT.config.json'); ConfigExists = $false; Version = '' }
            }
            Mock Get-Process { @() }
            Mock Get-OcctRelease {
                [pscustomobject]@{
                    Version = '18.0.2.0'
                    DownloadUrl = 'https://example.invalid/OCCT.exe'
                    Sha256 = ('b' * 64)
                    ReleaseDate = '2026-12-15'
                }
            }
            Mock Invoke-WebRequest { [IO.File]::WriteAllBytes($OutFile, [Text.Encoding]::UTF8.GetBytes('wrong')) }
            Mock Get-AuthenticodeSignature {
                [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'CN=OCBASE' } }
            }
            Mock Test-IsElevated { $true }

            $log = Join-Path $root 'occt.log'
            try {
                $message = ''
                try { Update-Occt -LogPath $log } catch { $message = $_.Exception.Message }

                $message | Should -Match 'SHA-256 des Downloads stimmt nicht'
                (Get-Content -LiteralPath $exe -Raw).Trim() | Should -Be 'old-occt'
                (Get-Content -LiteralPath $log -Raw) | Should -Match '=== OCCT gescheitert'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 11306 }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'bricht bei ungueltiger Signatur ab' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_occt_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $exe = Join-Path $root 'OCCT.exe'
            Set-Content -LiteralPath $exe -Value 'old-occt' -Encoding Ascii
            $newBytes = [Text.Encoding]::UTF8.GetBytes('new-occt')
            $newHash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($newBytes)).Replace('-', '').ToLowerInvariant()
            Mock Get-OcctInstallation {
                [pscustomobject]@{ Path = $root; ExePath = $exe; ConfigPath = (Join-Path $root 'OCCT.config.json'); ConfigExists = $false; Version = '' }
            }
            Mock Get-Process { @() }
            Mock Get-OcctRelease {
                [pscustomobject]@{
                    Version = '18.0.2.0'
                    DownloadUrl = 'https://example.invalid/OCCT.exe'
                    Sha256 = $newHash
                    ReleaseDate = '2026-12-15'
                }
            }
            Mock Invoke-WebRequest { [IO.File]::WriteAllBytes($OutFile, $newBytes) }
            Mock Get-AuthenticodeSignature {
                [pscustomobject]@{ Status = 'Invalid'; SignerCertificate = [pscustomobject]@{ Subject = 'CN=OCBASE' } }
            }
            Mock Test-IsElevated { $true }

            $log = Join-Path $root 'occt.log'
            try {
                $message = ''
                try { Update-Occt -LogPath $log } catch { $message = $_.Exception.Message }

                $message | Should -Match 'Signaturpruefung fehlgeschlagen'
                (Get-Content -LiteralPath $exe -Raw).Trim() | Should -Be 'old-occt'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt im eingeschraenkten Modus unter Program Files ohne Download und UAC' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_occt_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $exe = Join-Path $root 'OCCT.exe'
            Set-Content -LiteralPath $exe -Value 'old-occt' -Encoding Ascii
            Mock Get-OcctInstallation {
                [pscustomobject]@{ Path = $root; ExePath = $exe; ConfigPath = (Join-Path $root 'OCCT.config.json'); ConfigExists = $false; Version = '' }
            }
            Mock Get-Process { @() }
            Mock Get-OcctRelease {
                [pscustomobject]@{
                    Version = '18.0.2.0'
                    DownloadUrl = 'https://example.invalid/OCCT.exe'
                    Sha256 = ('c' * 64)
                    ReleaseDate = '2026-12-15'
                }
            }
            Mock Test-IsUnderProgramFilesRoot { $true }
            Mock Test-IsElevated { $false }
            Mock Invoke-ElevatedCommand { throw 'darf nicht erhoeht werden' }
            Mock Invoke-WebRequest { }

            $log = Join-Path $root 'occt.log'
            try {
                $result = Update-Occt -RestrictedMode -LogPath $log -WarningAction SilentlyContinue

                $result.Status | Should -Be 'uebersprungen'
                (Get-Content -LiteralPath $log -Raw) | Should -Match 'im eingeschraenkten Modus ohne Download uebersprungen'
                Should -Invoke Invoke-WebRequest -Times 0 -Exactly
                Should -Invoke Invoke-ElevatedCommand -Times 0 -Exactly
                (Get-Content -LiteralPath $exe -Raw).Trim() | Should -Be 'old-occt'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11305 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erhoeht einen direkten Aufruf unter Program Files einmalig ueber Invoke-ElevatedCommand' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_occt_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $exe = Join-Path $root 'OCCT.exe'
            Set-Content -LiteralPath $exe -Value 'old-occt' -Encoding Ascii
            Mock Get-OcctInstallation {
                [pscustomobject]@{ Path = $root; ExePath = $exe; ConfigPath = (Join-Path $root 'OCCT.config.json'); ConfigExists = $false; Version = '' }
            }
            Mock Get-Process { @() }
            Mock Test-IsUnderProgramFilesRoot { $true }
            Mock Test-IsElevated { $false }
            Mock Get-CurrentPowerShellExecutable { [pscustomobject]@{ Path = 'powershell.exe' } }
            Mock Invoke-ElevatedCommand {
                $childScript = $null
                for ($index = 0; $index -lt $ArgumentList.Count; $index++) {
                    if ($ArgumentList[$index] -eq '-File' -and ($index + 1) -lt $ArgumentList.Count) {
                        $childScript = $ArgumentList[$index + 1]
                    }
                }
                if ($childScript -and (Test-Path -LiteralPath $childScript)) {
                    $scriptText = [IO.File]::ReadAllText($childScript)
                    $resultMatch = [regex]::Match($scriptText, "-ResultPath '((?:[^']|'')+)'")
                    if ($resultMatch.Success) {
                        $resultFile = $resultMatch.Groups[1].Value.Replace("''", "'")
                        [IO.File]::WriteAllText($resultFile, '{"Name":"OCCT","Status":"aktualisiert","Reason":null}', (New-Object Text.UTF8Encoding $false))
                    }
                }
                0
            }
            Mock Get-OcctRelease { throw 'darf nicht im unerhoehten Prozess laufen' }

            $log = Join-Path $root 'occt.log'
            try {
                $result = Update-Occt -LogPath $log

                $result.Status | Should -Be 'aktualisiert'
                Should -Invoke Invoke-ElevatedCommand -Times 1 -Exactly
                Should -Invoke Get-OcctRelease -Times 0 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet eine fehlgeschlagene Release-Abfrage als Warnung und ueberspringt' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_occt_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $exe = Join-Path $root 'OCCT.exe'
            Set-Content -LiteralPath $exe -Value 'old-occt' -Encoding Ascii
            Mock Get-OcctInstallation {
                [pscustomobject]@{ Path = $root; ExePath = $exe; ConfigPath = (Join-Path $root 'OCCT.config.json'); ConfigExists = $false; Version = '' }
            }
            Mock Get-Process { @() }
            Mock Get-OcctRelease { throw 'kein Netz' }
            Mock Test-IsElevated { $true }

            $log = Join-Path $root 'occt.log'
            try {
                $result = Update-Occt -LogPath $log -WarningAction SilentlyContinue

                $result.Status | Should -Be 'uebersprungen'
                (Get-Content -LiteralPath $log -Raw) | Should -Match 'Release-Abfrage fehlgeschlagen - Schritt uebersprungen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11305 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

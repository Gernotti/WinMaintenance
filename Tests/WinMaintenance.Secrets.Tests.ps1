# Pester-Tests fuer die gemeinsame DPAPI-Secrets-Datei WinMaintenance.secrets.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
# Die Datei nutzt echtes DPAPI im Testprozess und temporaere Verzeichnisse.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'
    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'
    Import-Module $manifest -Force
}

BeforeAll {
    function global:New-SecretsTestSecureString {
        param([string]$Text)

        $secureString = New-Object Security.SecureString
        foreach ($character in $Text.ToCharArray()) {
            $secureString.AppendChar($character)
        }
        $secureString.MakeReadOnly()
        return $secureString
    }
}

Describe 'Format und Parser von WinMaintenance.secrets' {
    InModuleScope WinMaintenance {
        It 'liefert die Manifestversion ohne Single-File-Suffix' {
            $repoRoot = Split-Path -Parent $PSScriptRoot
            $manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1')

            $version = Get-MaintenanceModuleVersion

            $version | Should -Be ([string]$manifest.ModuleVersion)
            $version | Should -Not -Match 'sf$'
        }

        It 'erzeugt genau eine Kopfzeile und eine Zeile je Schluessel' {
            $entries = [ordered]@{
                wsl = 'AABB'
                'remote-linux-rpi5' = 'CCDD'
                leer = ''
            }

            $text = ConvertTo-MaintenanceSecretsText -CreatedVersion '0.64.0' -CreatedAt '2026-12-25 14:05:12' `
                -ModifiedVersion '0.65.0' -ModifiedAt '2026-12-26 08:30:00' -Entries $entries
            $lines = @($text -split "`r`n" | Where-Object { $_ -ne '' })

            $lines.Count | Should -Be 3
            $lines[0] | Should -Be '# WinMaintenance.secrets | Erstellt: 0.64.0, 2026-12-25 14:05:12 | Geaendert: 0.65.0, 2026-12-26 08:30:00'
            $lines[1] | Should -Be 'wsl=AABB'
            $lines[2] | Should -Be 'remote-linux-rpi5=CCDD'
        }

        It 'liest Kopfzeile und Eintraege in Reihenfolge' {
            $text = ("{0}`r`n{1}`r`n{2}`r`n" -f '# WinMaintenance.secrets | Erstellt: 0.64.0, 2026-12-25 14:05:12 | Geaendert: 0.65.0, 2026-12-26 08:30:00', 'wsl=AABB', 'remote-linux-rpi5=CCDD')

            $parsed = ConvertFrom-MaintenanceSecretsText -Text $text

            $parsed.HeaderValid | Should -Be $true
            $parsed.CreatedVersion | Should -Be '0.64.0'
            $parsed.CreatedAt | Should -Be '2026-12-25 14:05:12'
            $parsed.ModifiedVersion | Should -Be '0.65.0'
            $parsed.ModifiedAt | Should -Be '2026-12-26 08:30:00'
            @($parsed.Entries.Keys) -join ',' | Should -Be 'wsl,remote-linux-rpi5'
            $parsed.Entries['wsl'] | Should -Be 'AABB'
            $parsed.Entries['remote-linux-rpi5'] | Should -Be 'CCDD'
        }

        It 'toleriert eine fehlende oder kaputte Kopfzeile und liest die Eintraege weiter' {
            $ohneHeader = ConvertFrom-MaintenanceSecretsText -Text "wsl=AABB`r`nremote-linux-rpi5=CCDD`r`n"
            $kaputterHeader = ConvertFrom-MaintenanceSecretsText -Text "# WinMaintenance.secrets | kaputt`r`nwsl=AABB`r`n"

            $ohneHeader.HeaderValid | Should -Be $false
            $ohneHeader.CreatedVersion | Should -Be ''
            $ohneHeader.Entries['wsl'] | Should -Be 'AABB'
            $ohneHeader.Entries['remote-linux-rpi5'] | Should -Be 'CCDD'
            $kaputterHeader.HeaderValid | Should -Be $false
            $kaputterHeader.Entries['wsl'] | Should -Be 'AABB'
        }
    }
}

Describe 'Set-MaintenanceSecret und Get-MaintenanceSecret' {
    InModuleScope WinMaintenance {
        It 'legt die Datei mit Kopfzeile, DPAPI-Wert und beschraenkter ACL an' {
            $directory = Join-Path ([IO.Path]::GetTempPath()) ('wmsec_' + [guid]::NewGuid().ToString('N'))
            $path = Join-Path $directory 'WinMaintenance.secrets'
            try {
                Set-MaintenanceSecret -SecretsFile $path -Name 'wsl' -Password (New-SecretsTestSecureString 'geheim-123') `
                    -RuntimeVersion '0.64.0' -Timestamp '2026-12-25 14:05:12' -Confirm:$false | Out-Null

                (Test-Path -LiteralPath $path) | Should -Be $true
                $lines = @(Get-Content -LiteralPath $path -Encoding UTF8)
                $lines[0] | Should -Be '# WinMaintenance.secrets | Erstellt: 0.64.0, 2026-12-25 14:05:12 | Geaendert: 0.64.0, 2026-12-25 14:05:12'
                $lines.Count | Should -Be 2
                $lines[1] | Should -Match '^wsl=[0-9A-Fa-f]+$'
                $lines[1] | Should -Not -Match 'geheim-123'
                (Get-Acl -LiteralPath $path).AreAccessRulesProtected | Should -Be $true
                (Test-Path -LiteralPath ($path + '.staging')) | Should -Be $false

                $password = Get-MaintenanceSecret -SecretsFile $path -Name 'wsl'
                ($null -ne $password) | Should -Be $true
                $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($password)
                try {
                    [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) | Should -Be 'geheim-123'
                }
                finally {
                    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
                }
            }
            finally {
                Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'behaelt Erstellt bei spaeterem Schreiben und aktualisiert Geaendert und andere Schluessel' {
            $directory = Join-Path ([IO.Path]::GetTempPath()) ('wmsec_' + [guid]::NewGuid().ToString('N'))
            $path = Join-Path $directory 'WinMaintenance.secrets'
            try {
                Set-MaintenanceSecret -SecretsFile $path -Name 'wsl' -Password (New-SecretsTestSecureString 'erstes') `
                    -RuntimeVersion '0.64.0' -Timestamp '2026-12-25 14:05:12' -Confirm:$false | Out-Null
                Set-MaintenanceSecret -SecretsFile $path -Name 'remote-linux-rpi5' -Password (New-SecretsTestSecureString 'zweites') `
                    -RuntimeVersion '0.64.1' -Timestamp '2026-12-26 08:30:00' -Confirm:$false | Out-Null
                Set-MaintenanceSecret -SecretsFile $path -Name 'wsl' -Password (New-SecretsTestSecureString 'drittes') `
                    -RuntimeVersion '0.65.0' -Timestamp '2026-12-27 09:45:01' -Confirm:$false | Out-Null

                $lines = @(Get-Content -LiteralPath $path -Encoding UTF8)
                $lines[0] | Should -Be '# WinMaintenance.secrets | Erstellt: 0.64.0, 2026-12-25 14:05:12 | Geaendert: 0.65.0, 2026-12-27 09:45:01'
                @($lines | Where-Object { $_ -like 'wsl=*' }).Count | Should -Be 1
                @($lines | Where-Object { $_ -like 'remote-linux-rpi5=*' }).Count | Should -Be 1
                ($lines -join "`n") | Should -Not -Match 'erstes|zweites|drittes'

                $parsed = ConvertFrom-MaintenanceSecretsText -Text ([IO.File]::ReadAllText($path))
                $parsed.Entries.Count | Should -Be 2
                ($null -ne (Get-MaintenanceSecret -SecretsFile $path -Name 'wsl')) | Should -Be $true
                ($null -ne (Get-MaintenanceSecret -SecretsFile $path -Name 'remote-linux-rpi5')) | Should -Be $true
            }
            finally {
                Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert $null bei fehlender Datei, fehlendem Schluessel und leerem Pfad' {
            $directory = Join-Path ([IO.Path]::GetTempPath()) ('wmsec_' + [guid]::NewGuid().ToString('N'))
            $path = Join-Path $directory 'WinMaintenance.secrets'
            try {
                (Get-MaintenanceSecret -SecretsFile $path -Name 'wsl') | Should -Be $null
                (Get-MaintenanceSecret -SecretsFile $path -Name '') | Should -Be $null
                (Get-MaintenanceSecret -SecretsFile '' -Name 'wsl') | Should -Be $null
            }
            finally {
                Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'WinMaintenance.secrets: Ablage und Kindprozesse' {
    It 'reicht WINMAINTENANCE_SECRETS_FILE an erhoehte und de-elevierte Kindprozesse weiter' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        foreach ($relativePath in @(
                'WinMaintenance\Private\Invoke-ElevatedCommand.ps1',
                'WinMaintenance\Private\Invoke-UnelevatedCommand.ps1')) {
            $text = Get-Content -LiteralPath (Join-Path $repoRoot $relativePath) -Raw
            $text.Contains("'WINMAINTENANCE_SECRETS_FILE'") | Should -Be $true
            $text.Contains('WINMAINTENANCE_SECRETS_DIR') | Should -Be $false
        }
    }

    It 'verwendet kein Alt-Verzeichnis .secrets als Rueckfall' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $paths = @(
            (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psm1'),
            (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1')
        )
        $paths += @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'WinMaintenance\Private') -Filter '*.ps1' | ForEach-Object { $_.FullName })
        $paths += @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'WinMaintenance\Public') -Filter '*.ps1' | ForEach-Object { $_.FullName })
        $paths += @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'TUI') -Filter '*.ps1' | ForEach-Object { $_.FullName })
        foreach ($path in ($paths | Select-Object -Unique)) {
            $text = Get-Content -LiteralPath $path -Raw
            $text | Should -Not -Match 'WINMAINTENANCE_SECRETS_DIR'
            $text | Should -Not -Match 'wsl-sudo\.credential'
            $text | Should -Not -Match 'remote-linux-rpi[35]-sudo\.credential'
            $text | Should -Not -Match 'Get-WslSudoPassword'
            $text | Should -Not -Match 'Set-WslSudoPassword'
            $text | Should -Not -Match "'\.secrets['\\/]"
        }
    }

    It 'ignoriert Secrets-Datei und Staging-Ordner in .gitignore' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $text = Get-Content -LiteralPath (Join-Path $repoRoot '.gitignore') -Raw
        $text | Should -Match '(?m)^WinMaintenance\.secrets\s*$'
        $text | Should -Match '(?m)^WinMaintenance\.secrets\.staging/\s*$'
    }

    It 'schliesst Secrets-Datei und Staging-Ordner aus dem Deploy-Bundle aus' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $text = Get-Content -LiteralPath (Join-Path $repoRoot 'Build\Build-Deploy.ps1') -Raw
        $text.Contains('Test-DeployExcludedPath') | Should -Be $true
        $text.Contains('WinMaintenance.secrets*') | Should -Be $true
    }
}

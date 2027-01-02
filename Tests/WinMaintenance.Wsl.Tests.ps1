# Pester-Tests fuer den WSL-Schritt (Ubuntu-Update ueber apt-get).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Es wird kein echtes WSL benoetigt: Verteilung, apt-Pruefung und
# Skriptausfuehrung werden gemockt. Die Secrets-Datei nutzt echtes DPAPI im
# Testprozess.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

    function global:New-TestSecureString {
        param([string]$Text)

        $secureString = New-Object Security.SecureString
        foreach ($character in $Text.ToCharArray()) {
            $secureString.AppendChar($character)
        }
        $secureString.MakeReadOnly()
        return $secureString
    }

    function global:ConvertFrom-SecureStringToPlainText {
        param([Security.SecureString]$SecureString)

        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecureString)
        try {
            return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
        }
        finally {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
    }
}

# Erzeugt einen SecureString ohne Klartext-Konvertierung (PSScriptAnalyzer).

Describe 'Format-WslBashArgument' {

    InModuleScope WinMaintenance {

        It 'gibt einfache Namen und Pfade unveraendert aus' {
            $arguments = Format-WslBashArgument -Distribution 'Ubuntu' -ScriptPath '/mnt/c/Temp/update.sh'

            $arguments | Should -Be '-d Ubuntu -- bash /mnt/c/Temp/update.sh'
        }

        It 'quotet Leerzeichen im Distributionsnamen' {
            $arguments = Format-WslBashArgument -Distribution 'Ubuntu 22.04' -ScriptPath '/mnt/c/update.sh'

            $arguments | Should -Be '-d "Ubuntu 22.04" -- bash /mnt/c/update.sh'
        }

        It 'maskiert Anfuehrungszeichen im Distributionsnamen' {
            $arguments = Format-WslBashArgument -Distribution 'Ub"untu' -ScriptPath '/mnt/c/update.sh'

            $arguments | Should -Be '-d "Ub\"untu" -- bash /mnt/c/update.sh'
        }

        It 'quotet Leerzeichen im Skriptpfad' {
            $arguments = Format-WslBashArgument -Distribution 'Ubuntu' -ScriptPath '/mnt/c/Mein Ordner/update.sh'

            $arguments | Should -Be '-d Ubuntu -- bash "/mnt/c/Mein Ordner/update.sh"'
        }
    }
}

Describe 'WSL-Passwort in WinMaintenance.secrets (DPAPI)' {

    InModuleScope WinMaintenance {

        It 'schreibt das Passwort verschluesselt, liest es zurueck und beschraenkt die Rechte' {
            $directory = Join-Path ([IO.Path]::GetTempPath()) ('wmwsl_' + [guid]::NewGuid().ToString('N'))
            $path = Join-Path $directory 'WinMaintenance.secrets'

            try {
                Set-MaintenanceSecret -Password (New-TestSecureString 'Test-Passwort-123') -SecretsFile $path -Name 'wsl' -Confirm:$false | Out-Null

                (Test-Path -LiteralPath $path) | Should -Be $true
                (Get-Content -LiteralPath $path -Raw) | Should -Not -Match 'Test-Passwort-123'

                $readPassword = Get-MaintenanceSecret -SecretsFile $path -Name 'wsl'
                ($null -ne $readPassword) | Should -Be $true
                (ConvertFrom-SecureStringToPlainText -SecureString $readPassword) | Should -Be 'Test-Passwort-123'

                (Get-Acl -LiteralPath $path).AreAccessRulesProtected | Should -Be $true
                (Test-Path -LiteralPath ($path + '.tmp')) | Should -Be $false
                (Test-Path -LiteralPath ($path + '.staging')) | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberschreibt ein bestehendes Passwort' {
            $directory = Join-Path ([IO.Path]::GetTempPath()) ('wmwsl_' + [guid]::NewGuid().ToString('N'))
            $path = Join-Path $directory 'WinMaintenance.secrets'

            try {
                Set-MaintenanceSecret -Password (New-TestSecureString 'erstes-passwort') -SecretsFile $path -Name 'wsl' -Confirm:$false | Out-Null
                Set-MaintenanceSecret -Password (New-TestSecureString 'zweites-passwort') -SecretsFile $path -Name 'wsl' -Confirm:$false | Out-Null

                $readPassword = Get-MaintenanceSecret -SecretsFile $path -Name 'wsl'
                (ConvertFrom-SecureStringToPlainText -SecureString $readPassword) | Should -Be 'zweites-passwort'
            }
            finally {
                Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert $null, wenn die Datei fehlt, der Schluessel fehlt oder die Datei unlesbar ist' {
            $directory = Join-Path ([IO.Path]::GetTempPath()) ('wmwsl_' + [guid]::NewGuid().ToString('N'))
            $path = Join-Path $directory 'WinMaintenance.secrets'

            try {
                (Get-MaintenanceSecret -SecretsFile $path -Name 'wsl') | Should -Be $null

                New-Item -ItemType Directory -Path $directory -Force | Out-Null
                Set-Content -LiteralPath $path -Value 'kein-gueltiger-blob' -Encoding Ascii
                (Get-MaintenanceSecret -SecretsFile $path -Name 'wsl') | Should -Be $null

                Set-Content -LiteralPath $path -Value "wsl=kein-gueltiger-blob`r`nandere=wert" -Encoding Ascii
                (Get-MaintenanceSecret -SecretsFile $path -Name 'wsl') | Should -Be $null
                (Get-MaintenanceSecret -SecretsFile $path -Name 'fehlt') | Should -Be $null
            }
            finally {
                Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Confirm-WslSudoCredential' {

    InModuleScope WinMaintenance {

        It 'nutzt ein gueltiges gespeichertes Passwort ohne Nachfrage' {
            $script:WslSudoPasswordCache = $null
            $script:WslAptDistributionCache = @{}
            Mock Get-WslDistribution { @([pscustomobject]@{ Name = 'Ubuntu'; IsDefault = $true; State = 'Running'; Version = 2 }) }
            Mock Test-WslAptDistribution { throw 'separater apt-Aufruf darf nicht laufen' }
            Mock Get-MaintenanceSecret { New-TestSecureString 'gespeichert' }
            Mock Test-WslAptAndSudoPassword { [pscustomobject]@{ AptAvailable = $true; Success = $true; ExitCode = 0 } }
            Mock Test-WslSudoPassword { throw 'separater sudo-Aufruf darf nicht laufen' }

            $result = Confirm-WslSudoCredential -SecretsFile 'C:\fake\WinMaintenance.secrets'

            $result.Success | Should -Be $true
            $result.Source | Should -Be 'Stored'
            $result.Distribution | Should -Be 'Ubuntu'
            Should -Invoke Test-WslAptAndSudoPassword -Times 1 -Exactly -Scope It
            Should -Invoke Test-WslAptDistribution -Times 0 -Exactly -Scope It
            $script:WslAptDistributionCache['Ubuntu'] | Should -Be $true
        }

        It 'meldet fehlendes apt auch bei gespeichertem Passwort ueber den gemeinsamen Aufruf' {
            $script:WslSudoPasswordCache = $null
            $script:WslAptDistributionCache = @{}
            Mock Get-WslDistribution { @([pscustomobject]@{ Name = 'Alpine'; IsDefault = $true; State = 'Running'; Version = 2 }) }
            Mock Get-MaintenanceSecret { New-TestSecureString 'gespeichert' }
            Mock Test-WslAptAndSudoPassword { [pscustomobject]@{ AptAvailable = $false; Success = $false; ExitCode = 21 } }

            $result = Confirm-WslSudoCredential -SecretsFile 'C:\fake\WinMaintenance.secrets'

            $result.Success | Should -Be $false
            $result.Source | Should -Be 'NoApt'
        }

        It 'nutzt den Cache fuer die gepruefte Distribution' {
            $script:WslSudoPasswordCache = New-TestSecureString 'zwischengespeichert'
            $script:WslSudoCredentialDistribution = 'Ubuntu'
            Mock Get-WslDistribution { throw 'Get-WslDistribution darf bei passendem Cache nicht laufen.' }

            $result = Confirm-WslSudoCredential -Distribution 'Ubuntu'

            $result.Success | Should -Be $true
            $result.Source | Should -Be 'Cache'
            $result.Distribution | Should -Be 'Ubuntu'
        }

        It 'verwirft den Cache fuer eine andere Distribution' {
            $script:WslSudoPasswordCache = New-TestSecureString 'zwischengespeichert'
            $script:WslSudoCredentialDistribution = 'Ubuntu'
            Mock Get-WslDistribution {
                @(
                    [pscustomobject]@{ Name = 'Ubuntu'; IsDefault = $true; State = 'Running'; Version = 2 }
                    [pscustomobject]@{ Name = 'Debian'; IsDefault = $false; State = 'Running'; Version = 2 }
                )
            }
            Mock Test-WslAptDistribution { $false }

            $result = Confirm-WslSudoCredential -Distribution 'Debian'

            $result.Success | Should -Be $false
            $result.Source | Should -Be 'NoApt'
            $result.Distribution | Should -Be 'Debian'
        }

        It 'fragt bei falschem Passwort nach und speichert das neue' {
            $script:WslSudoPasswordCache = $null
            $script:WslAptDistributionCache = @{}
            $script:wslPasswordChecks = 0
            Mock Get-WslDistribution { @([pscustomobject]@{ Name = 'Ubuntu'; IsDefault = $true; State = 'Running'; Version = 2 }) }
            Mock Test-WslAptDistribution { $true }
            Mock Get-MaintenanceSecret { New-TestSecureString 'alt' }
            Mock Test-WslAptAndSudoPassword { [pscustomobject]@{ AptAvailable = $true; Success = $false; ExitCode = 1 } }
            Mock Test-WslSudoPassword {
                $script:wslPasswordChecks++
                return $true
            }
            Mock Read-Host { New-TestSecureString 'neu' }
            Mock Set-MaintenanceSecret { 'C:\fake\WinMaintenance.secrets' }

            $result = Confirm-WslSudoCredential -SecretsFile 'C:\fake\WinMaintenance.secrets'

            $result.Success | Should -Be $true
            $result.Source | Should -Be 'Prompted'
            $script:wslPasswordChecks | Should -Be 1
            Should -Invoke Read-Host -Times 1 -Exactly -ParameterFilter {
                $Prompt -like '*sudo-Passwort fuer WSL-Distribution*'
            }
            Should -Invoke Set-MaintenanceSecret -Times 1 -Exactly -ParameterFilter {
                $SecretsFile -eq 'C:\fake\WinMaintenance.secrets' -and $Name -eq 'wsl'
            }
        }

        It 'speichert nichts, wenn die Eingabe abgebrochen wird' {
            $script:WslSudoPasswordCache = $null
            Mock Get-WslDistribution { @([pscustomobject]@{ Name = 'Ubuntu'; IsDefault = $true; State = 'Running'; Version = 2 }) }
            Mock Test-WslAptDistribution { $true }
            Mock Get-MaintenanceSecret { $null }
            Mock Read-Host { $null }

            $result = Confirm-WslSudoCredential -SecretsFile 'C:\fake\WinMaintenance.secrets' -WarningAction SilentlyContinue

            $result.Success | Should -Be $false
            $result.Source | Should -Be 'Cancelled'
        }

        It 'speichert nichts, wenn das eingegebene Passwort ungueltig ist' {
            $script:WslSudoPasswordCache = $null
            Mock Get-WslDistribution { @([pscustomobject]@{ Name = 'Ubuntu'; IsDefault = $true; State = 'Running'; Version = 2 }) }
            Mock Test-WslAptDistribution { $true }
            Mock Get-MaintenanceSecret { $null }
            Mock Read-Host { New-TestSecureString 'falsch' }
            Mock Test-WslSudoPassword { $false }

            $result = Confirm-WslSudoCredential -SecretsFile 'C:\fake\WinMaintenance.secrets' -WarningAction SilentlyContinue

            $result.Success | Should -Be $false
            $result.Source | Should -Be 'Invalid'
        }

        It 'fragt mit -NoPasswordPrompt nicht nach einem Passwort' {
            $script:WslSudoPasswordCache = $null
            Mock Get-WslDistribution { @([pscustomobject]@{ Name = 'Ubuntu'; IsDefault = $true; State = 'Running'; Version = 2 }) }
            Mock Test-WslAptDistribution { $true }
            Mock Get-MaintenanceSecret { $null }
            Mock Read-Host { throw 'darf nicht gefragt werden' }

            $result = Confirm-WslSudoCredential -SecretsFile 'C:\fake\WinMaintenance.secrets' -NoPasswordPrompt

            $result.Success | Should -Be $false
            $result.Source | Should -Be 'NoPasswordPrompt'
            Should -Invoke Read-Host -Times 0 -Exactly -Scope It
        }

        It 'meldet WSL als nicht verfuegbar ohne Nachfrage' {
            $script:WslSudoPasswordCache = $null
            Mock Get-WslDistribution { @() }

            $result = Confirm-WslSudoCredential -SecretsFile 'C:\fake\WinMaintenance.secrets'

            $result.Success | Should -Be $false
            $result.Source | Should -Be 'Unavailable'
        }

        It 'meldet eine Distribution ohne apt' {
            $script:WslSudoPasswordCache = $null
            Mock Get-WslDistribution { @([pscustomobject]@{ Name = 'Alpine'; IsDefault = $true; State = 'Running'; Version = 2 }) }
            Mock Test-WslAptDistribution { $false }

            $result = Confirm-WslSudoCredential -SecretsFile 'C:\fake\WinMaintenance.secrets'

            $result.Success | Should -Be $false
            $result.Source | Should -Be 'NoApt'
        }
    }
}

Describe 'Test-WslAptAndSudoPassword' {

    InModuleScope WinMaintenance {

        It 'meldet apt und gueltiges sudo-Passwort bei Exit-Code 0' {
            Mock Get-NativeCommandOutput { $global:LASTEXITCODE = 0; @() }

            $result = Test-WslAptAndSudoPassword -Distribution 'Ubuntu' -Password (New-TestSecureString 'geheim')

            $result.AptAvailable | Should -Be $true
            $result.Success | Should -Be $true
            $result.ExitCode | Should -Be 0
            Should -Invoke Get-NativeCommandOutput -Times 1 -Exactly -Scope It
        }

        It 'erkennt fehlendes apt an Exit-Code 21' {
            Mock Get-NativeCommandOutput { $global:LASTEXITCODE = 21; @() }

            $result = Test-WslAptAndSudoPassword -Distribution 'Alpine' -Password (New-TestSecureString 'geheim')

            $result.AptAvailable | Should -Be $false
            $result.Success | Should -Be $false
            $result.ExitCode | Should -Be 21
        }

        It 'erkennt ein falsches Passwort bei vorhandenem apt' {
            Mock Get-NativeCommandOutput { $global:LASTEXITCODE = 1; @() }

            $result = Test-WslAptAndSudoPassword -Distribution 'Ubuntu' -Password (New-TestSecureString 'falsch')

            $result.AptAvailable | Should -Be $true
            $result.Success | Should -Be $false
            $result.ExitCode | Should -Be 1
        }
    }
}

Describe 'Test-WslAptDistribution' {

    InModuleScope WinMaintenance {

        It 'cacht das Ergebnis je Distribution' {
            $script:WslAptDistributionCache = @{}
            Mock Get-NativeCommandOutput { $global:LASTEXITCODE = 0; @('/usr/bin/apt-get') }

            (Test-WslAptDistribution -Name 'Ubuntu') | Should -Be $true
            (Test-WslAptDistribution -Name 'Ubuntu') | Should -Be $true
            Should -Invoke Get-NativeCommandOutput -Times 1 -Exactly -Scope It
        }
    }
}

Describe 'Update-WslDistribution' {

    InModuleScope WinMaintenance {

        It 'ueberspringt den Schritt, wenn WSL nicht verfuegbar ist' {
            $script:WslSudoPasswordCache = $null
            Mock Write-EventLog { }
            Mock Get-WslDistribution { @() }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmwsl_' + [guid]::NewGuid().ToString('N') + '.log')

            try {
                Update-WslDistribution -LogPath $logFile

                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'WSL nicht verfuegbar'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11305 -and $Message -like '*WSL nicht verfuegbar*'
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt den Schritt, wenn die Distribution kein apt nutzt' {
            $script:WslSudoPasswordCache = $null
            Mock Write-EventLog { }
            Mock Get-WslDistribution { @([pscustomobject]@{ Name = 'Alpine'; IsDefault = $true; State = 'Running'; Version = 2 }) }
            Mock Test-WslAptDistribution { $false }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmwsl_' + [guid]::NewGuid().ToString('N') + '.log')

            try {
                Update-WslDistribution -LogPath $logFile

                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'nutzt kein apt/apt-get'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11305 -and $Message -like '*kein apt/apt-get*'
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fragt mit -NoPasswordPrompt nicht nach einem Passwort' {
            $script:WslSudoPasswordCache = $null
            Mock Write-EventLog { }
            Mock Get-WslDistribution { @([pscustomobject]@{ Name = 'Ubuntu'; IsDefault = $true; State = 'Running'; Version = 2 }) }
            Mock Test-WslAptDistribution { $true }
            Mock Get-MaintenanceSecret { $null }
            Mock Read-Host { throw 'darf nicht gefragt werden' }
            Mock Invoke-WslBashScript { throw 'darf nicht laufen' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmwsl_' + [guid]::NewGuid().ToString('N') + '.log')

            try {
                Update-WslDistribution -LogPath $logFile -NoPasswordPrompt

                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Kein gespeichertes sudo-Passwort'
                Should -Invoke Read-Host -Times 0 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fuehrt das Update aus und protokolliert die Ausgabe ohne Passwort' {
            $script:WslSudoPasswordCache = $null
            $script:WslAptDistributionCache = @{}
            Mock Write-EventLog { }
            Mock Get-WslDistribution { @([pscustomobject]@{ Name = 'Ubuntu'; IsDefault = $true; State = 'Running'; Version = 2 }) }
            Mock Test-WslAptDistribution { $true }
            Mock Get-MaintenanceSecret { New-TestSecureString 'geheim-123' }
            Mock Test-WslAptAndSudoPassword { [pscustomobject]@{ AptAvailable = $true; Success = $true; ExitCode = 0 } }
            Mock Invoke-WslBashScript {
                [pscustomobject]@{ ExitCode = 0; Output = 'apt-get Ausgabe'; ErrorOutput = '' }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmwsl_' + [guid]::NewGuid().ToString('N') + '.log')

            try {
                Update-WslDistribution -LogPath $logFile

                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'apt-get Ausgabe'
                $content | Should -Match 'Ubuntu-Update Exit-Code: 0'
                $content | Should -Not -Match 'geheim-123'
                Should -Invoke Invoke-WslBashScript -Times 1 -Exactly -ParameterFilter {
                    $StandardInput -eq 'geheim-123' -and $Distribution -eq 'Ubuntu' -and
                    $ScriptText -like '*apt-get dist-upgrade*'
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'schlaegt fehl, wenn apt-get fehlschlaegt' {
            $script:WslSudoPasswordCache = $null
            $script:WslAptDistributionCache = @{}
            Mock Write-EventLog { }
            Mock Get-WslDistribution { @([pscustomobject]@{ Name = 'Ubuntu'; IsDefault = $true; State = 'Running'; Version = 2 }) }
            Mock Test-WslAptDistribution { $true }
            Mock Get-MaintenanceSecret { New-TestSecureString 'geheim-123' }
            Mock Test-WslAptAndSudoPassword { [pscustomobject]@{ AptAvailable = $true; Success = $true; ExitCode = 0 } }
            Mock Invoke-WslBashScript {
                [pscustomobject]@{ ExitCode = 100; Output = ''; ErrorOutput = 'E: Fehler' }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmwsl_' + [guid]::NewGuid().ToString('N') + '.log')

            try {
                $thrown = $null
                try { Update-WslDistribution -LogPath $logFile } catch { $thrown = $_.Exception.Message }
                $thrown | Should -Match 'fehlgeschlagen'

                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'E: Fehler'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11306 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Wartungsskript: WSL ohne Nachfrage' {

    It 'ruft Update-WslDistribution mit -NoPasswordPrompt auf' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $text = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $text.Contains('Update-WslDistribution -NoPasswordPrompt') | Should -Be $true
    }

    It 'nennt den Hinweis fuer fehlendes WSL/apt vor dem TUI' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $text = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $text.Contains('WSL mit einem apt-gesteuerten Unix ist nicht verfuegbar.') | Should -Be $true
    }

    It 'setzt WINMAINTENANCE_SECRETS_FILE auf WinMaintenance.secrets neben dem Skript' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $text = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $text.Contains("`$env:WINMAINTENANCE_SECRETS_FILE = Join-Path `$PSScriptRoot 'WinMaintenance.secrets'") | Should -Be $true
        $text.Contains('WINMAINTENANCE_SECRETS_DIR') | Should -Be $false
    }
}
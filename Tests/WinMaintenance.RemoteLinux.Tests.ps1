# Pester-Tests fuer die Remote-Linux-Aktualisierung (Teil von Schritt 13).
# Kein echtes SSH noetig: SSH-Aufrufe, Verbindung und Passwortpruefung werden
# gemockt. DPAPI-Tests nutzen ein temporaeres Verzeichnis.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'
    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'
    Import-Module $manifest -Force
}

BeforeAll {
    function global:New-RemoteTestSecureString {
        param([string]$Text)

        $secureString = New-Object Security.SecureString
        foreach ($character in $Text.ToCharArray()) {
            $secureString.AppendChar($character)
        }
        $secureString.MakeReadOnly()
        return $secureString
    }
}

Describe 'Remote-Linux-Geraetedefinitionen' {
    InModuleScope WinMaintenance {
        It 'kennt die beiden Geraete mit den SSH-Aliasen pi3 und docker' {
            $definitions = @(Get-RemoteLinuxDeviceDefinition)
            $definitions.Count | Should -Be 2
            ($definitions | ForEach-Object { $_.Id }) -join ',' | Should -Be 'RPi3,RPi5'
            ($definitions | ForEach-Object { $_.SshAlias }) -join ',' | Should -Be 'pi3,docker'
        }

        It 'ordnet beiden Geraeten getrennte Schluessel in der Secrets-Datei zu' {
            $definitions = @(Get-RemoteLinuxDeviceDefinition)
            ($definitions | ForEach-Object { $_.SecretName }) -join ',' | Should -Be 'remote-linux-rpi3,remote-linux-rpi5'
            @($definitions | Where-Object { $_.SecretName -like '*credential*' }).Count | Should -Be 0
        }
    }
}

Describe 'Invoke-RemoteLinuxSshScript' {
    InModuleScope WinMaintenance {
        It 'uebergibt Passwort und LF-normalisiertes Skript nur ueber die Standardeingabe' {
            $script:invocation = $null
            Mock Invoke-RemoteLinuxSshProcess {
                param($SshAlias, $RemoteCommand, $StandardInput, $TimeoutSeconds)
                $script:invocation = [pscustomobject]@{
                    SshAlias = $SshAlias
                    RemoteCommand = $RemoteCommand
                    StandardInput = $StandardInput
                    TimeoutSeconds = $TimeoutSeconds
                }
                [pscustomobject]@{ Started = $true; ExitCode = 0; Output = 'ok'; ErrorOutput = ''; TimedOut = $false; ElapsedSeconds = 0.1 }
            }

            $result = Invoke-RemoteLinuxSshScript -SshAlias 'pi3' -ScriptText "#!/usr/bin/env bash`r`necho ok`r`n" -StandardInput 'nur-test' -TimeoutSeconds 30

            $result.ExitCode | Should -Be 0
            $script:invocation.SshAlias | Should -Be 'pi3'
            $script:invocation.RemoteCommand | Should -Match 'sudo -k -S'
            $script:invocation.RemoteCommand | Should -Match 'bash -s'
            $script:invocation.RemoteCommand | Should -Not -Match 'nur-test'
            $script:invocation.RemoteCommand | Should -Not -Match 'echo ok'
            $script:invocation.StandardInput | Should -Be "nur-test`n#!/usr/bin/env bash`necho ok`n"
        }

        It 'erlaubt leeres Passwort fuer NOPASSWD' {
            $script:invocation = $null
            Mock Invoke-RemoteLinuxSshProcess {
                param($SshAlias, $RemoteCommand, $StandardInput, $TimeoutSeconds)
                $null = $SshAlias, $TimeoutSeconds
                $script:invocation = [pscustomobject]@{ RemoteCommand = $RemoteCommand; StandardInput = $StandardInput }
                [pscustomobject]@{ Started = $true; ExitCode = 0; Output = ''; ErrorOutput = ''; TimedOut = $false; ElapsedSeconds = 0.1 }
            }

            Invoke-RemoteLinuxSshScript -SshAlias 'pi3' -ScriptText 'exit 0' -StandardInput '' -TimeoutSeconds 10 | Out-Null

            $script:invocation.RemoteCommand | Should -Be 'exec sudo -n bash -s'
            $script:invocation.StandardInput | Should -Be "exit 0`n"
        }
    }
}

Describe 'Test-RemoteLinuxReachability' {
    InModuleScope WinMaintenance {
        It 'liefert bei erreichbarem Geraet Boot-ID, Uptime und Diagnosedaten ohne sudo' {
            $script:probeCall = $null
            Mock Invoke-RemoteLinuxSshProcess {
                param($SshAlias, $RemoteCommand, $StandardInput, $TimeoutSeconds)
                $script:probeCall = [pscustomobject]@{
                    SshAlias = $SshAlias
                    RemoteCommand = $RemoteCommand
                    StandardInput = $StandardInput
                    TimeoutSeconds = $TimeoutSeconds
                }
                [pscustomobject]@{
                    Started = $true
                    ExitCode = 0
                    Output = "BOOT_ID=abc-123`nUPTIME_SECONDS=3600.5`nKERNEL=6.18.65+rpt-rpi-2712`nSYSTEM_STATE=running`nTEMPERATURE=temp=47.5'C`nTHROTTLED=throttled=0x0`nFAILED_UNITS_BEGIN`nsvc foo failed`nFAILED_UNITS_END`nJOURNAL_BEGIN`nline one`nline two`nJOURNAL_END`n"
                    ErrorOutput = ''
                    TimedOut = $false
                    ElapsedSeconds = 0.5
                }
            }

            $result = @(Test-RemoteLinuxReachability -DeviceId 'RPi5' -TimeoutSeconds 15)

            $result.Count | Should -Be 1
            $result[0].DeviceId | Should -Be 'RPi5'
            $result[0].DisplayName | Should -Be 'Raspberry Pi 5 (docker)'
            $result[0].SshAlias | Should -Be 'docker'
            $result[0].Reachable | Should -Be $true
            $result[0].Status | Should -Be 'erreichbar'
            $result[0].BootId | Should -Be 'abc-123'
            $result[0].UptimeSeconds | Should -Be 3600.5
            $result[0].Kernel | Should -Be '6.18.65+rpt-rpi-2712'
            $result[0].SystemState | Should -Be 'running'
            $result[0].Temperature | Should -Be "47.5'C"
            $result[0].Throttled | Should -Be '0x0'
            $result[0].FailedUnits | Should -Be 'svc foo failed'
            $result[0].JournalErrors | Should -Be 'line one | line two'
            $script:probeCall.SshAlias | Should -Be 'docker'
            $script:probeCall.TimeoutSeconds | Should -Be 15
            $script:probeCall.RemoteCommand | Should -Match 'BOOT_ID'
            $script:probeCall.RemoteCommand | Should -Match 'journalctl'
            $script:probeCall.RemoteCommand | Should -Not -Match 'sudo'
        }

        It 'meldet ein nicht erreichbares Geraet ohne Ausnahme als nicht erreichbar' {
            Mock Invoke-RemoteLinuxSshProcess {
                [pscustomobject]@{
                    Started = $true
                    ExitCode = 255
                    Output = ''
                    ErrorOutput = 'ssh: Could not resolve hostname ras02-pi5.local: Der angegebene Host ist unbekannt.'
                    TimedOut = $false
                    ElapsedSeconds = 2.4
                }
            }

            $result = @(Test-RemoteLinuxReachability -DeviceId 'RPi5')

            $result.Count | Should -Be 1
            $result[0].Reachable | Should -Be $false
            $result[0].Status | Should -Be 'nicht erreichbar'
            $result[0].Message | Should -Match 'Could not resolve hostname'
            $result[0].BootId | Should -Be ''
            $result[0].ElapsedSeconds | Should -Be 2.4
        }

        It 'meldet ein Zeitlimit als nicht erreichbar' {
            Mock Invoke-RemoteLinuxSshProcess {
                [pscustomobject]@{ Started = $true; ExitCode = 255; Output = ''; ErrorOutput = ''; TimedOut = $true; ElapsedSeconds = 20 }
            }

            $result = @(Test-RemoteLinuxReachability -DeviceId 'RPi3' -TimeoutSeconds 20)

            $result[0].Reachable | Should -Be $false
            $result[0].Message | Should -Match 'Zeitlimit von 20 Sekunden'
        }

        It 'meldet einen nicht startbaren SSH-Prozess als nicht erreichbar' {
            Mock Invoke-RemoteLinuxSshProcess {
                [pscustomobject]@{ Started = $false; ExitCode = 127; Output = ''; ErrorOutput = 'ssh.exe wurde nicht gefunden.'; TimedOut = $false; ElapsedSeconds = 0 }
            }

            $result = @(Test-RemoteLinuxReachability -DeviceId 'RPi5')

            $result[0].Reachable | Should -Be $false
            $result[0].Message | Should -Match 'nicht startbar'
            $result[0].Message | Should -Match 'ssh.exe wurde nicht gefunden'
        }

        It 'prueft ohne DeviceId beide bekannten Geraete' {
            $script:probeAliases = @()
            Mock Invoke-RemoteLinuxSshProcess {
                param($SshAlias, $RemoteCommand, $StandardInput, $TimeoutSeconds)
                $null = $RemoteCommand, $StandardInput, $TimeoutSeconds
                $script:probeAliases += $SshAlias
                [pscustomobject]@{ Started = $true; ExitCode = 0; Output = "BOOT_ID=x`n"; ErrorOutput = ''; TimedOut = $false; ElapsedSeconds = 0.2 }
            }

            $results = @(Test-RemoteLinuxReachability)

            $results.Count | Should -Be 2
            ($results | ForEach-Object { $_.DeviceId }) -join ',' | Should -Be 'RPi3,RPi5'
            ($script:probeAliases -join ',') | Should -Be 'pi3,docker'
        }
    }
}

Describe 'Test-RemoteLinuxSudoAccess' {
    InModuleScope WinMaintenance {
        It 'liefert im Detailed-Modus Erfolg und keine Unerreichbarkeit' {
            Mock Invoke-RemoteLinuxSshScript {
                [pscustomobject]@{ Started = $true; ExitCode = 0; Output = ''; ErrorOutput = ''; TimedOut = $false }
            }

            $probe = Test-RemoteLinuxSudoAccess -SshAlias 'pi3' -Detailed

            $probe.Success | Should -Be $true
            $probe.Unreachable | Should -Be $false
        }

        It 'erkennt einen SSH-Verbindungsfehler (Exit-Code 255) als nicht erreichbar' {
            Mock Invoke-RemoteLinuxSshScript {
                [pscustomobject]@{ Started = $true; ExitCode = 255; Output = ''; ErrorOutput = 'ssh: connect to host pi3 port 22: No route to host'; TimedOut = $false }
            }

            $probe = Test-RemoteLinuxSudoAccess -SshAlias 'pi3' -Detailed

            $probe.Success | Should -Be $false
            $probe.Unreachable | Should -Be $true
            $probe.Message | Should -Match 'No route to host'
        }

        It 'erkennt ein Zeitlimit als nicht erreichbar' {
            Mock Invoke-RemoteLinuxSshScript {
                [pscustomobject]@{ Started = $true; ExitCode = 255; Output = ''; ErrorOutput = ''; TimedOut = $true }
            }

            $probe = Test-RemoteLinuxSudoAccess -SshAlias 'docker' -Detailed

            $probe.Success | Should -Be $false
            $probe.Unreachable | Should -Be $true
            $probe.Message | Should -Match 'Zeitlimit'
        }

        It 'wertet eine verweigerte sudo-Authentifizierung nicht als Verbindungsfehler' {
            Mock Invoke-RemoteLinuxSshScript {
                [pscustomobject]@{ Started = $true; ExitCode = 1; Output = ''; ErrorOutput = 'sudo: a password is required'; TimedOut = $false }
            }

            $probe = Test-RemoteLinuxSudoAccess -SshAlias 'pi3' -Detailed

            $probe.Success | Should -Be $false
            $probe.Unreachable | Should -Be $false
        }
    }
}

Describe 'Confirm-RemoteLinuxSudoCredential' {
    InModuleScope WinMaintenance {
        It 'erkennt NOPASSWD ohne Passwortdatei' {
            $script:RemoteLinuxSudoPasswordCache = @{}
            $script:RemoteLinuxPasswordlessDevices = @{}
            Mock Get-MaintenanceSecret { $null }
            Mock Test-RemoteLinuxSudoAccess {
                param($SshAlias, [AllowNull()][Security.SecureString]$Password, [switch]$Detailed)
                $null = $SshAlias, $Detailed
                [pscustomobject]@{ Success = ($null -eq $Password); Unreachable = $false; Message = ''; ExitCode = 0; TimedOut = $false }
            }

            $result = Confirm-RemoteLinuxSudoCredential -DeviceId 'RPi3' -NoPasswordPrompt

            $result.Success | Should -Be $true
            $result.Source | Should -Be 'Passwordless'
            $result.SshAlias | Should -Be 'pi3'
        }

        It 'nutzt ein gespeichertes DPAPI-Passwort ohne Nachfrage' {
            $script:RemoteLinuxSudoPasswordCache = @{}
            $script:RemoteLinuxPasswordlessDevices = @{}
            $directory = Join-Path ([IO.Path]::GetTempPath()) ('wmrl_' + [guid]::NewGuid().ToString('N'))
            $secretsFile = Join-Path $directory 'WinMaintenance.secrets'
            try {
                $null = Set-MaintenanceSecret -Password (New-RemoteTestSecureString 'test-passwort') -SecretsFile $secretsFile -Name 'remote-linux-rpi5' -Confirm:$false
                Mock Test-RemoteLinuxSudoAccess {
                    param($SshAlias, [AllowNull()][Security.SecureString]$Password, [switch]$Detailed)
                    $null = $SshAlias, $Detailed
                    [pscustomobject]@{ Success = ($null -ne $Password); Unreachable = $false; Message = ''; ExitCode = 0; TimedOut = $false }
                }
                Mock Read-Host { throw 'darf nicht gefragt werden' }

                $result = Confirm-RemoteLinuxSudoCredential -DeviceId 'RPi5' -SecretsFile $secretsFile -NoPasswordPrompt

                $result.Success | Should -Be $true
                $result.Source | Should -Be 'Stored'
                Should -Invoke Test-RemoteLinuxSudoAccess -Times 1 -Exactly -Scope It
                Should -Invoke Read-Host -Times 0 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'prueft ein gueltiges gespeichertes Passwort vor NOPASSWD' {
            $script:RemoteLinuxSudoPasswordCache = @{}
            $script:RemoteLinuxPasswordlessDevices = @{}
            $directory = Join-Path ([IO.Path]::GetTempPath()) ('wmrl_' + [guid]::NewGuid().ToString('N'))
            $secretsFile = Join-Path $directory 'WinMaintenance.secrets'
            try {
                $null = Set-MaintenanceSecret -Password (New-RemoteTestSecureString 'richtig') -SecretsFile $secretsFile -Name 'remote-linux-rpi5' -Confirm:$false
                $script:sudoCalls = @()
                Mock Test-RemoteLinuxSudoAccess {
                    param($SshAlias, [AllowNull()][Security.SecureString]$Password, [switch]$Detailed)
                    $null = $SshAlias, $Detailed
                    $script:sudoCalls += [pscustomobject]@{ HadPassword = ($null -ne $Password) }
                    [pscustomobject]@{ Success = ($null -ne $Password); Unreachable = $false; Message = ''; ExitCode = 0; TimedOut = $false }
                }

                $result = Confirm-RemoteLinuxSudoCredential -DeviceId 'RPi5' -SecretsFile $secretsFile -NoPasswordPrompt

                $result.Success | Should -Be $true
                $result.Source | Should -Be 'Stored'
                $script:sudoCalls.Count | Should -Be 1
                $script:sudoCalls[0].HadPassword | Should -Be $true
            }
            finally {
                Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'testet NOPASSWD nur, wenn das gespeicherte Passwort falsch ist' {
            $script:RemoteLinuxSudoPasswordCache = @{}
            $script:RemoteLinuxPasswordlessDevices = @{}
            $directory = Join-Path ([IO.Path]::GetTempPath()) ('wmrl_' + [guid]::NewGuid().ToString('N'))
            $secretsFile = Join-Path $directory 'WinMaintenance.secrets'
            try {
                $null = Set-MaintenanceSecret -Password (New-RemoteTestSecureString 'veraltet') -SecretsFile $secretsFile -Name 'remote-linux-rpi5' -Confirm:$false
                $script:sudoCalls = @()
                Mock Test-RemoteLinuxSudoAccess {
                    param($SshAlias, [AllowNull()][Security.SecureString]$Password, [switch]$Detailed)
                    $null = $SshAlias, $Detailed
                    $script:sudoCalls += [pscustomobject]@{ HadPassword = ($null -ne $Password) }
                    [pscustomobject]@{ Success = ($null -eq $Password); Unreachable = $false; Message = ''; ExitCode = 0; TimedOut = $false }
                }

                $result = Confirm-RemoteLinuxSudoCredential -DeviceId 'RPi5' -SecretsFile $secretsFile -NoPasswordPrompt

                $result.Success | Should -Be $true
                $result.Source | Should -Be 'Passwordless'
                $script:sudoCalls.Count | Should -Be 2
                $script:sudoCalls[0].HadPassword | Should -Be $true
                $script:sudoCalls[1].HadPassword | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'nutzt fuer ein Geraet nicht das Passwort eines anderen Geraets' {
            $script:RemoteLinuxSudoPasswordCache = @{}
            $script:RemoteLinuxPasswordlessDevices = @{}
            $directory = Join-Path ([IO.Path]::GetTempPath()) ('wmrl_' + [guid]::NewGuid().ToString('N'))
            $secretsFile = Join-Path $directory 'WinMaintenance.secrets'
            try {
                $null = Set-MaintenanceSecret -Password (New-RemoteTestSecureString 'nur-rpi3') -SecretsFile $secretsFile -Name 'remote-linux-rpi3' -Confirm:$false
                Mock Test-RemoteLinuxSudoAccess {
                    param($SshAlias, [AllowNull()][Security.SecureString]$Password, [switch]$Detailed)
                    $null = $SshAlias, $Password, $Detailed
                    [pscustomobject]@{ Success = $false; Unreachable = $false; Message = ''; ExitCode = 1; TimedOut = $false }
                }

                $result = Confirm-RemoteLinuxSudoCredential -DeviceId 'RPi5' -SecretsFile $secretsFile -NoPasswordPrompt

                $result.Success | Should -Be $false
                $result.Source | Should -Be 'NoPasswordPrompt'
            }
            finally {
                Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fragt mit -NoPasswordPrompt nicht nach einem fehlenden Passwort' {
            $script:RemoteLinuxSudoPasswordCache = @{}
            $script:RemoteLinuxPasswordlessDevices = @{}
            Mock Test-RemoteLinuxSudoAccess {
                param($SshAlias, [AllowNull()][Security.SecureString]$Password, [switch]$Detailed)
                $null = $SshAlias, $Password, $Detailed
                [pscustomobject]@{ Success = $false; Unreachable = $false; Message = ''; ExitCode = 1; TimedOut = $false }
            }
            Mock Get-MaintenanceSecret { $null }
            Mock Read-Host { throw 'darf nicht gefragt werden' }

            $result = Confirm-RemoteLinuxSudoCredential -DeviceId 'RPi5' -NoPasswordPrompt

            $result.Success | Should -Be $false
            $result.Source | Should -Be 'NoPasswordPrompt'
            Should -Invoke Read-Host -Times 0 -Exactly -Scope It
        }

        It 'meldet ein nicht erreichbares Geraet ohne Passwortabfrage' {
            $script:RemoteLinuxSudoPasswordCache = @{}
            $script:RemoteLinuxPasswordlessDevices = @{}
            Mock Test-RemoteLinuxSudoAccess {
                param($SshAlias, [AllowNull()][Security.SecureString]$Password, [switch]$Detailed)
                $null = $SshAlias, $Password, $Detailed
                [pscustomobject]@{ Success = $false; Unreachable = $true; Message = 'SSH nicht moeglich'; ExitCode = 255; TimedOut = $false }
            }
            Mock Read-Host { throw 'darf nicht gefragt werden' }

            $result = Confirm-RemoteLinuxSudoCredential -DeviceId 'RPi5'

            $result.Success | Should -Be $false
            $result.Source | Should -Be 'Unreachable'
            $result.Message | Should -Be 'SSH nicht moeglich'
        }

        It 'speichert ein einmalig abgefragtes Passwort DPAPI-verschluesselt' {
            $script:RemoteLinuxSudoPasswordCache = @{}
            $script:RemoteLinuxPasswordlessDevices = @{}
            $directory = Join-Path ([IO.Path]::GetTempPath()) ('wmrl_' + [guid]::NewGuid().ToString('N'))
            $secretsFile = Join-Path $directory 'WinMaintenance.secrets'
            try {
                Mock Test-RemoteLinuxSudoAccess {
                    param($SshAlias, [AllowNull()][Security.SecureString]$Password, [switch]$Detailed)
                    $null = $SshAlias, $Detailed
                    [pscustomobject]@{ Success = ($null -ne $Password); Unreachable = $false; Message = ''; ExitCode = 0; TimedOut = $false }
                }
                Mock Get-MaintenanceSecret { $null }
                Mock Read-Host { New-RemoteTestSecureString 'neues-passwort' }

                $result = Confirm-RemoteLinuxSudoCredential -DeviceId 'RPi5' -SecretsFile $secretsFile

                $result.Success | Should -Be $true
                $result.Source | Should -Be 'Prompted'
                (Test-Path -LiteralPath $secretsFile) | Should -Be $true
                $content = Get-Content -LiteralPath $secretsFile -Raw
                $content | Should -Not -Match 'neues-passwort'
                $content | Should -Match '(?m)^remote-linux-rpi5=.+$'
                $content | Should -Match '^# WinMaintenance\.secrets \| Erstellt: \d+\.\d+\.\d+, \d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} \| Geaendert: \d+\.\d+\.\d+, \d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}'
            }
            finally {
                Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-RemoteLinuxSystem' {
    InModuleScope WinMaintenance {
        BeforeEach {
            $script:RemoteLinuxSudoPasswordCache = @{}
            $script:RemoteLinuxPasswordlessDevices = @{}
        }

        It 'aktualisiert ein Geraet, protokolliert die Ausgabe und enthaelt die Header-Pflege' {
            Mock Write-EventLog { }
            Mock Confirm-RemoteLinuxSudoCredential {
                [pscustomobject]@{ Success = $true; Source = 'Passwordless'; DeviceId = 'RPi3'; Device = 'Raspberry Pi 3B (pi3)'; SshAlias = 'pi3'; Message = 'sudo ohne Passwort moeglich.' }
            }
            Mock Get-RemoteLinuxSudoCredentialText { '' }
            $script:capturedScript = ''
            Mock Invoke-RemoteLinuxSshScript {
                param($SshAlias, $ScriptText, $StandardInput, $TimeoutSeconds)
                $null = $SshAlias, $StandardInput, $TimeoutSeconds
                $script:capturedScript = $ScriptText
                [pscustomobject]@{
                    Started = $true
                    ExitCode = 0
                    Output = "Boot-ID: abc123`nHeader fuer 6.12.119+rpt-rpi-v8 bereits installiert; Installation der Header uebersprungen.`nNeustart erforderlich: nein`n"
                    ErrorOutput = ''
                    TimedOut = $false
                }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmrl_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-RemoteLinuxSystem -DeviceId 'RPi3' -NoPasswordPrompt -LogPath $logFile

                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'Header fuer 6.12.119\+rpt-rpi-v8 bereits installiert'
                $content | Should -Match 'Remote Linux: 1 aktualisiert, 0 uebersprungen'
                $content | Should -Not -Match 'test-passwort'
                $script:capturedScript | Should -Match 'echo "Header fuer \$\{KVER\} bereits installiert'
                $script:capturedScript | Should -Not -Match 'HEADERS_ALREADY_INSTALLED'
                $script:capturedScript | Should -Match 'linux-headers-\$\{KVER\}'
                $script:capturedScript | Should -Match 'META_PKG="linux-headers-\$\{KVER#\*\+rpt-\}"'
                $script:capturedScript | Should -Match 'apt-get install -y "\$\{INSTALL_PACKAGES\[@\]\}"'
                $script:capturedScript | Should -Match 'apt-get purge -y "\$\{OLD_HEADER_PACKAGES\[@\]\}"'
                $script:capturedScript | Should -Match 'apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold full-upgrade'
                $script:capturedScript | Should -Match 'echo "Neustart erforderlich: ja"'

                # Reihenfolge: Header-Installation/Pruefung vor dem Purge, Purge vor full-upgrade.
                $script:capturedScript.IndexOf('apt-get purge -y') | Should -BeGreaterThan $script:capturedScript.IndexOf('Header-Build-Verweis /lib/modules/${KVER}/build/Makefile fehlt.')
                $script:capturedScript.IndexOf('apt-get purge -y') | Should -BeLessThan $script:capturedScript.IndexOf('apt-get -y -o Dpkg::Options::=--force-confdef')
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 11301 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt ein nicht erreichbares Geraet mit Warnung' {
            Mock Write-EventLog { }
            Mock Confirm-RemoteLinuxSudoCredential {
                [pscustomobject]@{ Success = $false; Source = 'Unreachable'; DeviceId = 'RPi5'; Device = 'Raspberry Pi 5 (docker)'; SshAlias = 'docker'; Message = 'SSH nicht moeglich' }
            }
            Mock Invoke-RemoteLinuxSshScript { throw 'darf nicht laufen' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmrl_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-RemoteLinuxSystem -DeviceId 'RPi5' -NoPasswordPrompt -LogPath $logFile

                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'uebersprungen'
                $content | Should -Match 'nicht erreichbar'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 11305 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning }
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 11302 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'behandelt eine belegte Paketverwaltung als Warnung und ueberspringt das Geraet' {
            Mock Write-EventLog { }
            Mock Confirm-RemoteLinuxSudoCredential {
                [pscustomobject]@{ Success = $true; Source = 'Passwordless'; DeviceId = 'RPi3'; Device = 'Raspberry Pi 3B (pi3)'; SshAlias = 'pi3'; Message = 'sudo ohne Passwort moeglich.' }
            }
            Mock Get-RemoteLinuxSudoCredentialText { '' }
            Mock Invoke-RemoteLinuxSshScript {
                [pscustomobject]@{ Started = $true; ExitCode = 94; Output = 'APT_LOCKED=yes'; ErrorOutput = ''; TimedOut = $false }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmrl_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-RemoteLinuxSystem -DeviceId 'RPi3' -NoPasswordPrompt -LogPath $logFile

                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Paketverwaltung \(apt/dpkg\) ist belegt'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 11305 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet einen apt-Fehler als Schrittfehler mit EventID 11306' {
            Mock Write-EventLog { }
            Mock Confirm-RemoteLinuxSudoCredential {
                [pscustomobject]@{ Success = $true; Source = 'Passwordless'; DeviceId = 'RPi3'; Device = 'Raspberry Pi 3B (pi3)'; SshAlias = 'pi3'; Message = 'sudo ohne Passwort moeglich.' }
            }
            Mock Get-RemoteLinuxSudoCredentialText { '' }
            Mock Invoke-RemoteLinuxSshScript {
                [pscustomobject]@{ Started = $true; ExitCode = 100; Output = ''; ErrorOutput = 'E: Paketfehler'; TimedOut = $false }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmrl_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $thrown = $null
                try { Update-RemoteLinuxSystem -DeviceId 'RPi3' -NoPasswordPrompt -LogPath $logFile } catch { $thrown = $_.Exception.Message }
                $thrown | Should -Match 'fehlgeschlagen'
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'E: Paketfehler'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 11306 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet Neustartbedarf ohne Option als Hinweis und startet nicht neu' {
            Mock Write-EventLog { }
            Mock Confirm-RemoteLinuxSudoCredential {
                [pscustomobject]@{ Success = $true; Source = 'Passwordless'; DeviceId = 'RPi3'; Device = 'Raspberry Pi 3B (pi3)'; SshAlias = 'pi3'; Message = 'sudo ohne Passwort moeglich.' }
            }
            Mock Get-RemoteLinuxSudoCredentialText { '' }
            Mock Invoke-RemoteLinuxSshScript {
                [pscustomobject]@{ Started = $true; ExitCode = 0; Output = "Boot-ID: abc123`nNeustart erforderlich: ja`n"; ErrorOutput = ''; TimedOut = $false }
            }
            Mock Invoke-RemoteLinuxReboot { throw 'darf nicht laufen' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmrl_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-RemoteLinuxSystem -DeviceId 'RPi3' -NoPasswordPrompt -LogPath $logFile

                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Neustart erforderlich'
                Should -Invoke Invoke-RemoteLinuxReboot -Times 0 -Exactly -Scope It
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 11304 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'loest mit -RebootIfRequired einen Neustart aus und prueft die Boot-ID' {
            Mock Write-EventLog { }
            Mock Confirm-RemoteLinuxSudoCredential {
                [pscustomobject]@{ Success = $true; Source = 'Passwordless'; DeviceId = 'RPi3'; Device = 'Raspberry Pi 3B (pi3)'; SshAlias = 'pi3'; Message = 'sudo ohne Passwort moeglich.' }
            }
            Mock Get-RemoteLinuxSudoCredentialText { '' }
            Mock Invoke-RemoteLinuxSshScript {
                [pscustomobject]@{ Started = $true; ExitCode = 0; Output = "Boot-ID: abc123`nNeustart erforderlich: ja`n"; ErrorOutput = ''; TimedOut = $false }
            }
            Mock Invoke-RemoteLinuxReboot {
                param($SshAlias, $StandardInput, $PreviousBootId, $TimeoutSeconds)
                $null = $SshAlias, $StandardInput, $PreviousBootId, $TimeoutSeconds
                [pscustomobject]@{ Triggered = $true; Rebooted = $true; NewBootId = 'def456'; Message = 'Neustart bestaetigt (Boot-ID def456).' }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmrl_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-RemoteLinuxSystem -DeviceId 'RPi3' -RebootIfRequired -NoPasswordPrompt -LogPath $logFile

                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Neustart bestaetigt'
                Should -Invoke Invoke-RemoteLinuxReboot -Times 1 -Exactly -Scope It -ParameterFilter {
                    $SshAlias -eq 'pi3' -and $PreviousBootId -eq 'abc123'
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'startet mit -ForceReboot ein Geraet auch ohne Neustartbedarf neu' {
            Mock Write-EventLog { }
            Mock Confirm-RemoteLinuxSudoCredential {
                [pscustomobject]@{ Success = $true; Source = 'Passwordless'; DeviceId = 'RPi3'; Device = 'Raspberry Pi 3B (pi3)'; SshAlias = 'pi3'; Message = 'sudo ohne Passwort moeglich.' }
            }
            Mock Get-RemoteLinuxSudoCredentialText { '' }
            Mock Invoke-RemoteLinuxSshScript {
                [pscustomobject]@{ Started = $true; ExitCode = 0; Output = "Boot-ID: abc123`nNeustart erforderlich: nein`n"; ErrorOutput = ''; TimedOut = $false }
            }
            Mock Invoke-RemoteLinuxReboot {
                param($SshAlias, $StandardInput, $PreviousBootId, $TimeoutSeconds)
                $null = $SshAlias, $StandardInput, $PreviousBootId, $TimeoutSeconds
                [pscustomobject]@{ Triggered = $true; Rebooted = $true; NewBootId = 'def456'; Message = 'Neustart bestaetigt (Boot-ID def456).' }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmrl_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-RemoteLinuxSystem -DeviceId 'RPi3' -ForceReboot -NoPasswordPrompt -LogPath $logFile

                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'Neustart angefordert \(Option "Neustart Remote-Geraete"\), unabhaengig vom Bedarf'
                $content | Should -Match 'Neustart bestaetigt'
                Should -Invoke Invoke-RemoteLinuxReboot -Times 1 -Exactly -Scope It -ParameterFilter {
                    $SshAlias -eq 'pi3' -and $PreviousBootId -eq 'abc123'
                }
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 11304 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'startet mit -ForceReboot und -RebootIfRequired trotzdem nur einmal neu' {
            Mock Write-EventLog { }
            Mock Confirm-RemoteLinuxSudoCredential {
                [pscustomobject]@{ Success = $true; Source = 'Passwordless'; DeviceId = 'RPi3'; Device = 'Raspberry Pi 3B (pi3)'; SshAlias = 'pi3'; Message = 'sudo ohne Passwort moeglich.' }
            }
            Mock Get-RemoteLinuxSudoCredentialText { '' }
            Mock Invoke-RemoteLinuxSshScript {
                [pscustomobject]@{ Started = $true; ExitCode = 0; Output = "Boot-ID: abc123`nNeustart erforderlich: ja`n"; ErrorOutput = ''; TimedOut = $false }
            }
            Mock Invoke-RemoteLinuxReboot {
                [pscustomobject]@{ Triggered = $true; Rebooted = $true; NewBootId = 'def456'; Message = 'Neustart bestaetigt (Boot-ID def456).' }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmrl_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-RemoteLinuxSystem -DeviceId 'RPi3' -RebootIfRequired -ForceReboot -NoPasswordPrompt -LogPath $logFile

                Should -Invoke Invoke-RemoteLinuxReboot -Times 1 -Exactly -Scope It
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'unabhaengig vom Bedarf'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Wartungsskript: Remote-Linux-Verdrahtung' {
    It 'fuehrt Remote Linux zusammen mit VirtualBox und WSL als Schritt 13 aus' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptPath = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
        $text = Get-Content -LiteralPath $scriptPath -Raw

        $text.Contains("Invoke-MaintenanceStep -DisplayName 'Linux-Systeme aktualisieren' -StepExitCode 13") | Should -Be $true
        $text.IndexOf("# 13. Linux-Systeme aktualisieren") | Should -BeGreaterThan $text.IndexOf('# 12. DISM WinSxS-Bereinigung')
        $text.IndexOf("# 13. Linux-Systeme aktualisieren") | Should -BeLessThan $text.IndexOf('# 14. Defragmentierung')
        $text.Contains('Update-VirtualBox') | Should -Be $true
        $text.Contains('Update-WslDistribution -NoPasswordPrompt') | Should -Be $true
        $text.Contains('Update-RemoteLinuxSystem -DeviceId @($script:linuxRemoteDeviceIds)') | Should -Be $true
        $text.Contains('-ForceReboot:$script:remoteLinuxRebootForce') | Should -Be $true
        $text.Contains('-SkipRemoteLinuxUpdate') | Should -Be $true
    }

    It 'prueft am Laufende die Remote-Linux-Erreichbarkeit als Debug ohne Exit-Code-Aenderung' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptPath = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
        $text = Get-Content -LiteralPath $scriptPath -Raw

        $debugCall = $text.IndexOf('Test-RemoteLinuxReachability -TimeoutSeconds 20')
        $debugCall | Should -BeGreaterThan $text.IndexOf('Write-Host "`n=== $summary ==="')
        $debugCall | Should -BeLessThan $text.IndexOf('# Shutdown oder Neustart nach der Vollwartung')
        $text.Contains('Write-MaintenanceStepEvent -Message ($debugLines -join '' | '') -EventID 2020 -Type Information') | Should -Be $true
        $text.Contains("`$remoteLinuxSkipRequested -and `$env:WINMAINTENANCE_TEST_NO_REMOTE -ne '1'") | Should -Be $true
        $text.Contains('Kein Fehler - Geraet ggf. ausgeschaltet.') | Should -Be $true
    }

    It 'enthaelt die Konfigurationsschluessel remoteLinuxRPi3, remoteLinuxRPi5, remoteLinuxReboot und remoteLinuxRebootForce' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $stateText = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.State.ps1') -Raw
        $stateText | Should -Match "ConfigKey = 'remoteLinuxRPi3'"
        $stateText | Should -Match "ConfigKey = 'remoteLinuxRPi5'"
        $stateText | Should -Match "ConfigKey = 'remoteLinuxReboot'"
        $stateText | Should -Match "ConfigKey = 'remoteLinuxRebootForce'"
        $stateText | Should -Match "Flag = 'remoteLinuxRebootForce'; Label = 'Neustart Remote-Geräte'"
    }
}

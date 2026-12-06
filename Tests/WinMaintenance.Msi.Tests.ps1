# Pester-Tests fuer Windows-Installer-Erkennung, Warteschleife,
# Neustart-Erkennung und die Store-Abschlusspruefung.
# Geschrieben fuer Pester 6 und beide Engines (5.1 und 7).

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

Describe 'Test-MsiInstallInProgress' {
    InModuleScope WinMaintenance {
        It 'meldet keinen Installer, wenn Mutex und msiexec fehlen' {
            Mock Get-CimInstance { @() }
            $mutexName = 'WinMaintenanceTest_' + [guid]::NewGuid().ToString('N')

            $state = Test-MsiInstallInProgress -MutexName $mutexName

            $state.InProgress | Should -Be $false
            [string]::IsNullOrWhiteSpace($state.Reason) | Should -Be $true
        }

        It 'erkennt eine laufende msiexec-Installation' {
            Mock Get-CimInstance {
                [pscustomobject]@{ CommandLine = '"C:\Windows\System32\msiexec.exe" /i "C:\test.msi" /qn' }
            }
            $mutexName = 'WinMaintenanceTest_' + [guid]::NewGuid().ToString('N')

            $state = Test-MsiInstallInProgress -MutexName $mutexName

            $state.InProgress | Should -Be $true
            $state.Reason | Should -Match 'msiexec'
        }

        It 'zaehlt den Installer-Dienst (msiexec /V) nicht als laufende Installation' {
            Mock Get-CimInstance {
                [pscustomobject]@{ CommandLine = '"C:\Windows\System32\msiexec.exe" /V' }
            }
            $mutexName = 'WinMaintenanceTest_' + [guid]::NewGuid().ToString('N')

            (Test-MsiInstallInProgress -MutexName $mutexName).InProgress | Should -Be $false
        }
    }
}

Describe 'Wait-MsiInstallIdle' {
    InModuleScope WinMaintenance {
        BeforeAll {
            $env:WINMAINTENANCE_TEST_NO_MSI_WAIT = '0'
        }

        It 'kehrt sofort zurueck, wenn kein Installer laeuft' {
            Mock Write-MaintenanceLogOutput { }
            Mock Test-MsiInstallInProgress { [pscustomobject]@{ InProgress = $false; Reason = '' } }

            (Wait-MsiInstallIdle -TimeoutSeconds 1 -PollSeconds 1 -Context 'Test') | Should -Be $true
            Should -Invoke Test-MsiInstallInProgress -Times 1 -Exactly
        }

        It 'wartet und kehrt zurueck, sobald der Installer endet' {
            Mock Write-MaintenanceLogOutput { }
            $script:msiCalls = 0
            Mock Test-MsiInstallInProgress {
                $script:msiCalls++
                if ($script:msiCalls -eq 1) {
                    [pscustomobject]@{ InProgress = $true; Reason = 'Test-Installer' }
                }
                else {
                    [pscustomobject]@{ InProgress = $false; Reason = '' }
                }
            }

            (Wait-MsiInstallIdle -TimeoutSeconds 5 -PollSeconds 1 -Context 'Test') | Should -Be $true
            Should -Invoke Test-MsiInstallInProgress -Times 2 -Exactly
        }

        It 'liefert false, wenn der Installer das Zeitlimit ueberschreitet' {
            Mock Write-MaintenanceLogOutput { }
            Mock Test-MsiInstallInProgress { [pscustomobject]@{ InProgress = $true; Reason = 'Test-Installer' } }

            (Wait-MsiInstallIdle -TimeoutSeconds 1 -PollSeconds 1 -Context 'Test') | Should -Be $false
        }
    }
}

Describe 'Test-PendingReboot' {
    InModuleScope WinMaintenance {
        It 'erkennt Component Based Servicing als ausstehenden Neustart' {
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like '*Component Based Servicing\RebootPending' }
            Mock Test-Path { $false } -ParameterFilter { $LiteralPath -like '*WindowsUpdate*' }
            Mock Get-ItemProperty { throw 'nicht vorhanden' }

            $state = Test-PendingReboot

            $state.Pending | Should -Be $true
            ($state.Reasons -join ',') | Should -Match 'Component Based Servicing'
        }

        It 'meldet keinen Neustart ohne Registry-Marker' {
            Mock Test-Path { $false }
            Mock Get-ItemProperty { [pscustomobject]@{ PendingFileRenameOperations = $null } }

            (Test-PendingReboot).Pending | Should -Be $false
        }

        It 'erkennt PendingFileRenameOperations als Umbenennung' {
            Mock Test-Path { $false }
            Mock Get-ItemProperty { [pscustomobject]@{ PendingFileRenameOperations = @('\??\C:\a.tmp', '\??\C:\b.tmp') } }

            $state = Test-PendingReboot

            $state.Pending | Should -Be $true
            ($state.Reasons -join ',') | Should -Match 'PendingFileRenameOperations'
            ($state.Details -join ';') | Should -Match 'a.tmp -> .*b.tmp'
        }

        It 'ignoriert reine Loeschvormerkungen ohne Zielpfad' {
            Mock Test-Path { $false }
            Mock Get-ItemProperty {
                [pscustomobject]@{
                    PendingFileRenameOperations = @('*1\??\C:\Windows\System32\gamingservicesproxy_17.dll.0', '')
                }
            }

            (Test-PendingReboot).Pending | Should -Be $false
        }

        It 'wertet auch bei gemischten Paaren nur Umbenennungen als Neustart' {
            Mock Test-Path { $false }
            Mock Get-ItemProperty {
                [pscustomobject]@{
                    PendingFileRenameOperations = @(
                        '\??\C:\Windows\Temp\alt.dll', '',
                        '\??\C:\Program Files\App\app.exe', '\??\C:\Program Files\App\app.exe.old'
                    )
                }
            }

            $state = Test-PendingReboot

            $state.Pending | Should -Be $true
            @($state.Details).Count | Should -Be 1
            $state.Details[0] | Should -Match 'app.exe.old'
        }
    }
}

Describe 'Test-StoreUpdatesComplete' {
    InModuleScope WinMaintenance {
        BeforeAll {
            function Get-StoreTestOfferOutput {
                param([string]$Version = '3.0.0.0')
                $bar = [char]0x2502
                return @(
                    'Checking for updates.'
                    'Updates available (1 found)'
                    'Store-managed update available'
                    "$bar Test.App $bar Microsoft Corporation $bar $Version $bar 2026-11-10 $bar"
                    'Would you like to install the 1 Store update(s) now? [y/n] (y): '
                ) -join "`r`n"
            }
        }

        It 'bestaetigt keine Updates' {
            (Test-StoreUpdatesComplete -Output 'No updates found.') | Should -Be $true
        }

        It 'bestaetigt nur externe Anwendungen' {
            $output = @(
                'Updates available (1 found)'
                'External application updates available'
                '| KeePassXC | Team | 2.7.12 | 2026-11-10 |'
            ) -join "`r`n"

            (Test-StoreUpdatesComplete -Output $output) | Should -Be $true
        }

        It 'bestaetigt veraltete Angebote' {
            Mock Get-AppxPackage { [pscustomobject]@{ Name = 'Test.App'; Version = '3.0.0.0' } }

            (Test-StoreUpdatesComplete -Output (Get-StoreTestOfferOutput -Version '3.0.0.0')) | Should -Be $true
        }

        It 'bestaetigt echte Angebote nicht' {
            Mock Get-AppxPackage { [pscustomobject]@{ Name = 'Test.App'; Version = '2.0.0.0' } }

            (Test-StoreUpdatesComplete -Output (Get-StoreTestOfferOutput -Version '3.0.0.0')) | Should -Be $false
        }

        It 'bestaetigt unbekannte Antworten nicht' {
            (Test-StoreUpdatesComplete -Output 'Operation completed successfully.') | Should -Be $false
            (Test-StoreUpdatesComplete -Output '') | Should -Be $false
        }
    }
}

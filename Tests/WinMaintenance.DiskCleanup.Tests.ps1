# Pester-Tests fuer Invoke-DiskCleanup (VolumeCaches/StateFlags0001).
# Geschrieben fuer Pester 3.4. Bei Umstieg auf Pester 5 muss die
# Assertion-Syntax auf "Should -Be" angepasst werden.
#
# Registry und cleanmgr werden gemockt; es werden keine echten
# StateFlags geschrieben und keine echte Bereinigung gestartet.

$repoRoot = Split-Path -Parent $PSScriptRoot
$manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

Import-Module $manifest -Force

Describe 'Invoke-DiskCleanup (VolumeCaches)' {

    InModuleScope WinMaintenance {

        It 'aktiviert alle Handler ausser DownloadsFolder und setzt dessen Flag zurueck' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like '*DownloadsFolder' }
            Mock Get-ChildItem {
                @(
                    [pscustomobject]@{
                        PSChildName = 'Temporary Files'
                        PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Temporary Files'
                    },
                    [pscustomobject]@{
                        PSChildName = 'DownloadsFolder'
                        PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\DownloadsFolder'
                    }
                )
            } -ParameterFilter { $Path -like '*VolumeCaches*' }

            Invoke-DiskCleanup

            Assert-MockCalled New-ItemProperty -Times 1 -Exactly -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq -1 -and $Path -like '*Temporary Files'
            }
            Assert-MockCalled New-ItemProperty -Times 0 -Exactly -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq -1 -and $Path -like '*DownloadsFolder'
            }
            Assert-MockCalled New-ItemProperty -Times 1 -Exactly -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq 0 -and $Path -like '*DownloadsFolder'
            }
            Assert-MockCalled cleanmgr.exe -Times 1 -Exactly
        }
    }
}

# Pester-Tests fuer Invoke-DiskCleanup (VolumeCaches/StateFlags0001).
# Geschrieben fuer Pester 3.4. Bei Umstieg auf Pester 5 muss die
# Assertion-Syntax auf "Should -Be" angepasst werden.
#
# Registry, cleanmgr und der Papierkorb-Kindprozess werden gemockt; es werden
# keine echten StateFlags geschrieben und keine echte Bereinigung gestartet.

$repoRoot = Split-Path -Parent $PSScriptRoot
$manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

Import-Module $manifest -Force

Describe 'Invoke-DiskCleanup (VolumeCaches)' {

    InModuleScope WinMaintenance {

        It 'aktiviert alle Handler ausser DownloadsFolder und Recycle Bin' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-RecycleBinSize { 0 }
            $fakeProcess = [pscustomobject]@{ ExitCode = 0; Id = 4711; HasExited = $true }
            $fakeProcess | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($milliseconds) return [bool]($milliseconds -ge 0) }
            Mock Start-Process { $fakeProcess }
            Mock Test-Path { $true } -ParameterFilter { $LiteralPath -like '*DownloadsFolder' -or $LiteralPath -like '*Recycle Bin' }
            Mock Get-ChildItem {
                @(
                    [pscustomobject]@{
                        PSChildName = 'Temporary Files'
                        PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Temporary Files'
                    },
                    [pscustomobject]@{
                        PSChildName = 'DownloadsFolder'
                        PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\DownloadsFolder'
                    },
                    [pscustomobject]@{
                        PSChildName = 'Recycle Bin'
                        PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Recycle Bin'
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
            Assert-MockCalled New-ItemProperty -Times 0 -Exactly -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq -1 -and $Path -like '*Recycle Bin'
            }
            Assert-MockCalled New-ItemProperty -Times 1 -Exactly -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq 0 -and $Path -like '*DownloadsFolder'
            }
            Assert-MockCalled New-ItemProperty -Times 1 -Exactly -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq 0 -and $Path -like '*Recycle Bin'
            }
            Assert-MockCalled cleanmgr.exe -Times 1 -Exactly
        }

        It 'startet bei bereits leerem Papierkorb keinen Prozess' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-RecycleBinSize { 0 }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }
            Mock Start-Process { throw 'Clear-RecycleBin darf bei leerem Korb nicht starten.' }

            Invoke-DiskCleanup

            Assert-MockCalled Start-Process -Times 0 -Exactly -Scope It
            Assert-MockCalled Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'Papierkorb: bereits leer*'
            }
        }

        It 'leert den Papierkorb in einem eigenen PowerShell-Prozess' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-RecycleBinSize { 104857600 }
            $fakeProcess = [pscustomobject]@{ ExitCode = 0; Id = 4711; HasExited = $true }
            $fakeProcess | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($milliseconds) return [bool]($milliseconds -ge 0) }
            Mock Start-Process { $fakeProcess }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }

            Invoke-DiskCleanup

            Assert-MockCalled Start-Process -Times 1 -Exactly -Scope It -ParameterFilter {
                $FilePath -like '*powershell.exe' -and $ArgumentList -like '*Clear-RecycleBin*'
            }
            Assert-MockCalled Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'Papierkorb:*MB freigegeben*Exit-Code 0*'
            }
        }
    }
}

Describe 'Get-RecycleBinSize' {

    InModuleScope WinMaintenance {

        It 'summiert die Dateien unter $Recycle.Bin' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bin_' + [guid]::NewGuid().ToString('N'))
            $bin = Join-Path $root '$Recycle.Bin'
            New-Item -ItemType Directory -Path (Join-Path $bin 'S-1-5-21') -Force | Out-Null
            try {
                [IO.File]::WriteAllBytes((Join-Path $bin 'S-1-5-21\a.bin'), (New-Object byte[] 1024))
                [IO.File]::WriteAllBytes((Join-Path $bin 'S-1-5-21\b.bin'), (New-Object byte[] 512))

                (Get-RecycleBinSize -DriveRoot @($root)) | Should Be 1536
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ignoriert Laufwerke ohne Papierkorb' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bin_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            try {
                (Get-RecycleBinSize -DriveRoot @($root)) | Should Be 0
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

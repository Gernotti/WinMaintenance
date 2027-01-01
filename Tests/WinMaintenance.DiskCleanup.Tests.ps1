# Pester-Tests fuer Invoke-DiskCleanup (VolumeCaches/StateFlags0001).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Registry, cleanmgr und der Papierkorb-Kindprozess werden gemockt; es werden
# keine echten StateFlags geschrieben und keine echte Bereinigung gestartet.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Invoke-DiskCleanup (VolumeCaches)' {

    InModuleScope WinMaintenance {

        It 'aktiviert nur Handler aus der Allowlist und deaktiviert unbekannte' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-RecycleBinState { [pscustomobject]@{ ItemCount = 0; SizeBytes = 0 } }
            $fakeProcess = [pscustomobject]@{ ExitCode = 0; Id = 4711; HasExited = $true }
            $fakeProcess | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($Milliseconds) return [bool]($Milliseconds -ge 0) }
            Mock Start-Process { $fakeProcess }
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
                    },
                    [pscustomobject]@{
                        PSChildName = 'ThirdParty Cache'
                        PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\ThirdParty Cache'
                    }
                )
            } -ParameterFilter { $Path -like '*VolumeCaches*' }

            Invoke-DiskCleanup

            Should -Invoke New-ItemProperty -Times 1 -Exactly -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq -1 -and $Path -like '*Temporary Files'
            }
            Should -Invoke New-ItemProperty -Times 0 -Exactly -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq -1 -and $Path -like '*DownloadsFolder'
            }
            Should -Invoke New-ItemProperty -Times 0 -Exactly -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq -1 -and $Path -like '*Recycle Bin'
            }
            Should -Invoke New-ItemProperty -Times 0 -Exactly -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq -1 -and $Path -like '*ThirdParty Cache'
            }
            Should -Invoke New-ItemProperty -Times 1 -Exactly -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq 0 -and $Path -like '*DownloadsFolder'
            }
            Should -Invoke New-ItemProperty -Times 1 -Exactly -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq 0 -and $Path -like '*Recycle Bin'
            }
            Should -Invoke New-ItemProperty -Times 1 -Exactly -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq 0 -and $Path -like '*ThirdParty Cache'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -ParameterFilter {
                $InputObject -like 'VolumeCaches: 1 Handler aktiv, 3 abgewaehlt (Allowlist).*'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -ParameterFilter {
                $InputObject -like '*Temporary Files*'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -ParameterFilter {
                $InputObject -like 'Abgewaehlt (nicht in Allowlist):*'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -ParameterFilter {
                $InputObject -like '*DownloadsFolder, Recycle Bin, ThirdParty Cache*'
            }
            Should -Invoke cleanmgr.exe -Times 1 -Exactly
        }

        It 'stoesst waehrend cleanmgr das Fenster-Neuzeichnen an und protokolliert die Impulse' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-RecycleBinState { [pscustomobject]@{ ItemCount = 0; SizeBytes = 0 } }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }
            Mock Start-CleanmgrWindowKeepAlive { [pscustomobject]@{ Refresher = $null; ProcessName = 'cleanmgr'; IntervalMilliseconds = 2000 } }
            Mock Stop-CleanmgrWindowKeepAlive { [pscustomobject]@{ ImpulseCount = 3; WindowTouchCount = 5; LastWindowCount = 1; LastError = '' } }

            Invoke-DiskCleanup

            Should -Invoke Start-CleanmgrWindowKeepAlive -Times 1 -Exactly
            Should -Invoke Stop-CleanmgrWindowKeepAlive -Times 1 -Exactly
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'cleanmgr-Fenster: 3 Neuzeichnen-Impuls(e) an 5 Fensteraufruf(en).*'
            }
        }

        It 'protokolliert aktive und abgewaehlte Handler sortiert' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-RecycleBinState { [pscustomobject]@{ ItemCount = 0; SizeBytes = 0 } }
            Mock Get-ChildItem {
                @(
                    [pscustomobject]@{ PSChildName = 'Thumbnail Cache'; PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Thumbnail Cache' },
                    [pscustomobject]@{ PSChildName = 'Temporary Files'; PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Temporary Files' },
                    [pscustomobject]@{ PSChildName = 'Zeta'; PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Zeta' },
                    [pscustomobject]@{ PSChildName = 'Alpha'; PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Alpha' },
                    [pscustomobject]@{ PSChildName = 'Recycle Bin'; PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\Recycle Bin' }
                )
            } -ParameterFilter { $Path -like '*VolumeCaches*' }

            Invoke-DiskCleanup

            Should -Invoke New-ItemProperty -Times 2 -Exactly -Scope It -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq -1
            }
            Should -Invoke New-ItemProperty -Times 3 -Exactly -Scope It -ParameterFilter {
                $Name -eq 'StateFlags0001' -and $Value -eq 0
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'VolumeCaches: 2 Handler aktiv, 3 abgewaehlt (Allowlist).*'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like '*Temporary Files, Thumbnail Cache*'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like '*Alpha, Recycle Bin, Zeta*'
            }
        }

        It 'startet bei bereits leerem Papierkorb keinen Prozess' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-RecycleBinState { [pscustomobject]@{ ItemCount = 0; SizeBytes = 0 } }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }
            Mock Start-Process { throw 'Clear-RecycleBin darf bei leerem Korb nicht starten.' }

            Invoke-DiskCleanup

            Should -Invoke Start-Process -Times 0 -Exactly -Scope It
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'Papierkorb: bereits leer*'
            }
        }

        It 'loescht mit -DeleteOldLogs alte Logs und protokolliert die Bilanz' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-RecycleBinState { [pscustomobject]@{ ItemCount = 0; SizeBytes = 0 } }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }
            Mock Remove-MaintenanceLogArchive {
                [pscustomobject]@{ RemovedLog = 3; RemovedZip = 2; RemovedRecording = 1; Skipped = 0; Failed = 0; FreedBytes = [long]1048576; FreedMegabytes = 1.0 }
            }

            Invoke-DiskCleanup -DeleteOldLogs

            Should -Invoke Remove-MaintenanceLogArchive -Times 1 -Exactly
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -ParameterFilter {
                $InputObject -like 'Alte WinMaintenance-Dateien: 3 LOG-, 2 ZIP- und 1 Aufzeichnungsdatei(en) geloescht, 1 MB freigegeben.*'
            }
            Should -Invoke cleanmgr.exe -Times 1 -Exactly
        }

        It 'ruft die Log-Bereinigung ohne -DeleteOldLogs nicht auf' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-RecycleBinState { [pscustomobject]@{ ItemCount = 0; SizeBytes = 0 } }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }
            Mock Remove-MaintenanceLogArchive { throw 'darf ohne Schalter nicht laufen' }

            Invoke-DiskCleanup

            Should -Invoke Remove-MaintenanceLogArchive -Times 0 -Exactly
        }

        It 'ueberspringt Papierkorb und cleanmgr samt VolumeCaches bei beiden Skip-Schaltern' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-RecycleBinState { [pscustomobject]@{ ItemCount = 0; SizeBytes = 0 } }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }
            Mock Start-Process { throw 'Papierkorb darf nicht laufen.' }

            Invoke-DiskCleanup -SkipRecycleBin -SkipCleanMgr

            Should -Invoke New-ItemProperty -Times 0 -Exactly -Scope It
            Should -Invoke cleanmgr.exe -Times 0 -Exactly -Scope It
            Should -Invoke Get-RecycleBinState -Times 0 -Exactly -Scope It
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'Papierkorb: in den Detaileinstellungen abgewaehlt.*'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'cleanmgr: in den Detaileinstellungen abgewaehlt.*'
            }
        }

        It 'leert den Papierkorb auch bei abgewaehltem cleanmgr, ohne VolumeCaches zu aendern' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-RecycleBinState { [pscustomobject]@{ ItemCount = 0; SizeBytes = 0 } }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }
            Mock Start-Process { throw 'Papierkorb ist leer.' }

            Invoke-DiskCleanup -SkipCleanMgr

            Should -Invoke New-ItemProperty -Times 0 -Exactly -Scope It
            Should -Invoke cleanmgr.exe -Times 0 -Exactly -Scope It
            Should -Invoke Get-RecycleBinState -Times 1 -Exactly -Scope It
        }

        It 'wertet Exit-Code 1 als Erfolg, wenn die Shell-Sicht danach leer ist' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            # Erster Aufruf: fuenf Eintraege, danach leer. Clear-RecycleBin
            # endet trotzdem mit 1 ('Datei nicht gefunden').
            $marker = Join-Path ([IO.Path]::GetTempPath()) ('wmint_recycle_' + [guid]::NewGuid().ToString('N'))
            Mock Get-RecycleBinState {
                if (Test-Path -LiteralPath $marker) {
                    [pscustomobject]@{ ItemCount = 0; SizeBytes = 0 }
                }
                else {
                    New-Item -ItemType File -Path $marker -Force | Out-Null
                    [pscustomobject]@{ ItemCount = 5; SizeBytes = 104857 }
                }
            }
            $fakeProcess = [pscustomobject]@{ ExitCode = 1; Id = 4711; HasExited = $true }
            $fakeProcess | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($Milliseconds) return [bool]($Milliseconds -ge 0) }
            Mock Start-Process { $fakeProcess }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }

            try {
                Invoke-DiskCleanup

                Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                    $InputObject -like 'Papierkorb ist danach leer; Exit-Code 1 wird als Erfolg gewertet.*'
                }
                Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                    $InputObject -like 'Papierkorb: Versuch 1 von 2 (Zeitlimit 120 s): Exit-Code 1, 0 Eintraege verbleiben.*'
                }
                Should -Invoke Write-MaintenanceLogOutput -Times 0 -Exactly -Scope It -ParameterFilter {
                    $InputObject -match 'nach 120 s'
                }
                Should -Invoke Write-EventLog -Times 0 -Exactly -Scope It -ParameterFilter { $EventId -eq 11105 }
            }
            finally {
                Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet Exit-Code 1 als Schrittfehler, wenn Eintraege verbleiben' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-RecycleBinState { [pscustomobject]@{ ItemCount = 2; SizeBytes = 104857 } }
            $fakeProcess = [pscustomobject]@{ ExitCode = 1; Id = 4711; HasExited = $true }
            $fakeProcess | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($Milliseconds) return [bool]($Milliseconds -ge 0) }
            Mock Start-Process { $fakeProcess }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }

            $thrown = $null
            try { Invoke-DiskCleanup } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Match 'Papierkorb konnte nicht vollstaendig geleert werden: 2 Eintraege verbleiben'
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'Papierkorb konnte nicht vollstaendig geleert werden: 2 Eintraege verbleiben nach 1 Versuch (Exit-Code 1).*'
            }
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11105 }
            Should -Invoke cleanmgr.exe -Times 1 -Exactly
        }

        It 'wiederholt die Papierkorb-Leerung nach einem Timeout genau einmal' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }

            $script:recycleClearCalls = 0
            Mock Invoke-RecycleBinClear {
                $script:recycleClearCalls++
                if ($script:recycleClearCalls -eq 1) {
                    [pscustomobject]@{ ExitCode = -1; TimedOut = $true; ErrorText = ''; Simulated = $false }
                }
                else {
                    [pscustomobject]@{ ExitCode = 0; TimedOut = $false; ErrorText = ''; Simulated = $false }
                }
            }

            $script:recycleStateCalls = 0
            Mock Get-RecycleBinState {
                $script:recycleStateCalls++
                switch ($script:recycleStateCalls) {
                    1 { [pscustomobject]@{ ItemCount = 10; SizeBytes = 10485760 } }
                    2 { [pscustomobject]@{ ItemCount = 5; SizeBytes = 5242880 } }
                    default { [pscustomobject]@{ ItemCount = 0; SizeBytes = 0 } }
                }
            }

            Invoke-DiskCleanup

            Should -Invoke Invoke-RecycleBinClear -Times 2 -Exactly
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'Papierkorb: Zeitlimit ueberschritten - Startet einen zweiten Versuch.*'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'Papierkorb: 10 Eintraege vorgefunden, 10 MB freigegeben*2 Versuche*Exit-Code 0*'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'Papierkorb: Versuch 1 von 2 (Zeitlimit 120 s): Exit-Code -1, 5 Eintraege verbleiben.*'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'Papierkorb: Versuch 2 von 2 (Zeitlimit 120 s): Exit-Code 0, 0 Eintraege verbleiben.*'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 0 -Exactly -Scope It -ParameterFilter {
                $InputObject -match 'nach 120 s'
            }
        }

        It 'scheitert sichtbar, wenn auch der zweite Papierkorb-Versuch das Zeitlimit reisst' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }
            Mock Get-RecycleBinState { [pscustomobject]@{ ItemCount = 2; SizeBytes = 104857 } }
            Mock Invoke-RecycleBinClear {
                [pscustomobject]@{ ExitCode = -1; TimedOut = $true; ErrorText = ''; Simulated = $false }
            }

            $thrown = $null
            try { Invoke-DiskCleanup } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Match '2 Eintraege verbleiben nach 2 Versuche'
            $thrown | Should -Match 'Zeitlimit von 120 s ueberschritten'
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'Papierkorb: Versuch 1 von 2 (Zeitlimit 120 s): Exit-Code -1, 2 Eintraege verbleiben.*'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'Papierkorb: Versuch 2 von 2 (Zeitlimit 120 s): Exit-Code -1, 2 Eintraege verbleiben.*'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 0 -Exactly -Scope It -ParameterFilter {
                $InputObject -match 'nach 120 s'
            }
            Should -Invoke Invoke-RecycleBinClear -Times 2 -Exactly
            Should -Invoke cleanmgr.exe -Times 1 -Exactly
        }

        It 'leert den Papierkorb in einem eigenen PowerShell-Prozess' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            # Erster Aufruf: zwei Eintraege mit 100 MB, danach leer.
            $marker = Join-Path ([IO.Path]::GetTempPath()) ('wmint_recycle_' + [guid]::NewGuid().ToString('N'))
            Mock Get-RecycleBinState {
                if (Test-Path -LiteralPath $marker) {
                    [pscustomobject]@{ ItemCount = 0; SizeBytes = 0 }
                }
                else {
                    New-Item -ItemType File -Path $marker -Force | Out-Null
                    [pscustomobject]@{ ItemCount = 2; SizeBytes = 104857600 }
                }
            }
            $fakeProcess = [pscustomobject]@{ ExitCode = 0; Id = 4711; HasExited = $true }
            $fakeProcess | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($Milliseconds) return [bool]($Milliseconds -ge 0) }
            Mock Start-Process { $fakeProcess }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }

            try {
                Invoke-DiskCleanup

                Should -Invoke Start-Process -Times 1 -Exactly -Scope It -ParameterFilter {
                    $FilePath -match '(?i)(powershell|pwsh)\.exe$' -and $ArgumentList -like '*Clear-RecycleBin*'
                }
                Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                    $InputObject -like 'Papierkorb: 2 Eintraege vorgefunden, 100 MB freigegeben*Exit-Code 0*'
                }
            }
            finally {
                Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Invoke-RecycleBinClear' {

    InModuleScope WinMaintenance {

        It 'liest den ExitCode auch dann, wenn er unter PS 5.1 erst nach Handle-Zugriff verfuegbar ist' {
            $script:recycleHandleRead = $false
            $fakeProcess = [pscustomobject]@{ Id = 4711; HasExited = $true }
            $fakeProcess | Add-Member -MemberType ScriptProperty -Name ExitCode -Value {
                if ($script:recycleHandleRead) { 0 } else { $null }
            }
            $fakeProcess | Add-Member -MemberType ScriptProperty -Name Handle -Value {
                $script:recycleHandleRead = $true
                [IntPtr]::Zero
            }
            $fakeProcess | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($Milliseconds) return [bool]($Milliseconds -ge 0) }
            Mock Start-Process { $fakeProcess }
            Mock Get-CurrentPowerShellExecutable { [pscustomobject]@{ Path = 'powershell.exe' } }

            $result = Invoke-RecycleBinClear -TimeoutSeconds 5

            $script:recycleHandleRead | Should -Be $true
            $result.ExitCode | Should -Be 0
            $result.TimedOut | Should -Be $false
            Remove-Variable -Name recycleHandleRead -Scope Script -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Get-RecycleBinState' {

    InModuleScope WinMaintenance {

        It 'liefert Anzahl und Groesse als Zahlen' {
            $state = Get-RecycleBinState -DriveRoot @($env:SystemDrive + '\')

            ($state.ItemCount -is [long]) | Should -Be $true
            ($state.SizeBytes -is [long]) | Should -Be $true
            ($state.ItemCount -ge 0) | Should -Be $true
            ($state.SizeBytes -ge 0) | Should -Be $true
        }

        It 'ueberspringt ein nicht vorhandenes Laufwerk' {
            # Ein Verzeichnis ist kein Laufwerk ohne Papierkorb: SHQueryRecycleBin
            # liefert dafuer den Papierkorb des zugehoerigen Volumes. Der Test
            # braucht deshalb einen Laufwerksbuchstaben, den es nicht gibt.
            $usedLetters = @([System.IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name.Substring(0, 1).ToUpperInvariant() })
            $freeLetter = @('Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z') |
                Where-Object { $usedLetters -notcontains $_ } |
                Select-Object -First 1
            ($null -ne $freeLetter) | Should -Be $true

            $state = Get-RecycleBinState -DriveRoot @("${freeLetter}:\")
            $state.ItemCount | Should -Be 0
            $state.SizeBytes | Should -Be 0
        }
    }
}

Describe 'Invoke-DiskCleanup: Papierkorb ueber 2 GB' {

    InModuleScope WinMaintenance {

        It 'rechnet eine freigegebene Groesse ueber 2 GB ohne Int32-Ueberlauf' {
            Mock Write-EventLog { }
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock New-ItemProperty { }
            Mock cleanmgr.exe { }
            # Live-Fall 19.11.2026: 2577949128 Byte im Papierkorb.
            $marker = Join-Path ([IO.Path]::GetTempPath()) ('wmint_recycle_' + [guid]::NewGuid().ToString('N'))
            Mock Get-RecycleBinState {
                if (Test-Path -LiteralPath $marker) {
                    [pscustomobject]@{ ItemCount = 0; SizeBytes = [long]0 }
                }
                else {
                    New-Item -ItemType File -Path $marker -Force | Out-Null
                    [pscustomobject]@{ ItemCount = 2; SizeBytes = [long]2577949128 }
                }
            }
            $fakeProcess = [pscustomobject]@{ ExitCode = 0; Id = 4711; HasExited = $true }
            $fakeProcess | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($Milliseconds) return [bool]($Milliseconds -ge 0) }
            Mock Start-Process { $fakeProcess }
            Mock Get-ChildItem { @() } -ParameterFilter { $Path -like '*VolumeCaches*' }

            try {
                { Invoke-DiskCleanup } | Should -Not -Throw
                Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                    $InputObject -like 'Papierkorb: 2 Eintraege vorgefunden, 2458*MB freigegeben*Exit-Code 0*'
                }
            }
            finally {
                Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
            }
        }
    }
}
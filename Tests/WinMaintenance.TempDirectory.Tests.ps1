# Pester-Tests fuer Clear-TempDirectory (Leeren temporaerer Verzeichnisse).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Die Definitionen werden auf einen Sandkasten unter %TEMP% gemockt, damit
# keine echten Systemverzeichnisse geleert werden.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Get-TempDirectoryDefinition' {

    InModuleScope WinMaintenance {

        It 'enthaelt die vereinbarten temporaeren Verzeichnisse' {
            $env:WINMAINTENANCE_TEST_TEMP_ROOT = $null
            $definitions = @(Get-TempDirectoryDefinition)
            $names = @($definitions.Name)

            foreach ($expected in @(
                    'Benutzer-Temp',
                    'Windows-Temp',
                    'Windows-SystemTemp',
                    'LocalService-Temp',
                    'NetworkService-Temp',
                    'UWP-TempStates',
                    'Windows-Update-Cache',
                    'CrashDumps')) {
                ($names -contains $expected) | Should -Be $true
            }

            ($definitions | Where-Object { $_.Name -eq 'Benutzer-Temp' }).Path |
                Should -Be '%TEMP%'
            ($definitions | Where-Object { $_.Name -eq 'Windows-Temp' }).Path |
                Should -Be '%SystemRoot%\Temp'
            ($definitions | Where-Object { $_.Name -eq 'Windows-SystemTemp' }).Path |
                Should -Be '%SystemRoot%\SystemTemp'
            ($definitions | Where-Object { $_.Name -eq 'LocalService-Temp' }).Path |
                Should -Be '%SystemRoot%\ServiceProfiles\LocalService\AppData\Local\Temp'
            ($definitions | Where-Object { $_.Name -eq 'UWP-TempStates' }).Path |
                Should -Be '%LOCALAPPDATA%\Packages\*\LocalCache\TempState'
        }

        It 'ueberlaesst WER- und Speicherabbild-Pfade weiterhin cleanmgr' {
            $env:WINMAINTENANCE_TEST_TEMP_ROOT = $null
            $definitions = @(Get-TempDirectoryDefinition)

            foreach ($covered in @(
                    'WER-ReportQueue',
                    'WER-ReportArchive',
                    'Minidump',
                    'Speicherabbild')) {
                ($definitions.Name -contains $covered) | Should -Be $false
            }

            @($definitions.Path | Where-Object { $_ -like '*\WER\*' }).Count | Should -Be 0
            @($definitions.Path | Where-Object { $_ -like '*MEMORY.DMP' }).Count | Should -Be 0
            @($definitions.Path | Where-Object { $_ -like '*\Minidump*' }).Count | Should -Be 0
        }
    }
}

Describe 'Clear-TempDirectory (temporaere Verzeichnisse)' {

    InModuleScope WinMaintenance {

        BeforeEach {
            # Die Tests laufen nicht waehrend einer echten MSI-Installation.
            Mock Wait-MsiInstallIdle { $true }
        }

        It 'leert Verzeichnisse inklusive Platzhaltertreffern und protokolliert die Zusammenfassung' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            $script:MaintenanceForceCurrentContext = $true

            $sandbox = Join-Path ([IO.Path]::GetTempPath()) ('wmint_temproot_' + [guid]::NewGuid().ToString('N'))
            $userTemp = Join-Path $sandbox 'user-temp'
            $packageRoot = Join-Path $sandbox 'packages'
            $appOneTemp = Join-Path $packageRoot 'AppOne\LocalCache\TempState'
            $appTwoTemp = Join-Path $packageRoot 'AppTwo\LocalCache\TempState'
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_templog_' + [guid]::NewGuid().ToString('N') + '.log')

            New-Item -ItemType Directory -Path (Join-Path $userTemp 'sub') -Force | Out-Null
            New-Item -ItemType Directory -Path $appOneTemp -Force | Out-Null
            New-Item -ItemType Directory -Path $appTwoTemp -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $userTemp 'a.tmp') -Value 'aaaa'
            Set-Content -LiteralPath (Join-Path $userTemp 'sub\b.tmp') -Value 'bb'
            Set-Content -LiteralPath (Join-Path $appOneTemp 'c.tmp') -Value 'c'
            Set-Content -LiteralPath (Join-Path $appTwoTemp 'd.tmp') -Value 'd'

            Mock Get-TempDirectoryDefinition {
                @(
                    [pscustomobject]@{ Name = 'Benutzer-Temp'; Path = $userTemp; Description = 'Test' },
                    [pscustomobject]@{ Name = 'UWP-TempStates'; Path = (Join-Path $packageRoot '*\LocalCache\TempState'); Description = 'Test' }
                )
            }
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-TempDirectory

                (Test-Path -LiteralPath $userTemp) | Should -Be $true
                (Test-Path -LiteralPath (Join-Path $userTemp 'a.tmp')) | Should -Be $false
                (Test-Path -LiteralPath (Join-Path $userTemp 'sub')) | Should -Be $false
                (Test-Path -LiteralPath (Join-Path $appOneTemp 'c.tmp')) | Should -Be $false
                (Test-Path -LiteralPath (Join-Path $appTwoTemp 'd.tmp')) | Should -Be $false

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Temporaere Verzeichnisse leeren'
                $log | Should -Match 'Temporaere Verzeichnisse: 4 Dateien und 1 Verzeichnisse geloescht, es verbleiben 0 Eintraege in Benutzung'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 10100 }
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 10101 }
            }
            finally {
                Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'laesst die Kompatibilitaets-Proxy-Ordner von PowerShell 7 im Benutzer-Temp stehen' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            $script:MaintenanceForceCurrentContext = $true

            $sandbox = Join-Path ([IO.Path]::GetTempPath()) ('wmint_temproot_' + [guid]::NewGuid().ToString('N'))
            $userTemp = Join-Path $sandbox 'user-temp'
            $proxyName = 'remoteIpMoProxy_MicrosoftPowerShellManagement_3.1.0.0_localhost_1234'
            $proxyDirectory = Join-Path $userTemp $proxyName
            $proxyFile = Join-Path $proxyDirectory 'Microsoft.PowerShell.Management.format.ps1xml'
            $normalFile = Join-Path $userTemp 'normal.tmp'
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_templog_' + [guid]::NewGuid().ToString('N') + '.log')

            New-Item -ItemType Directory -Path $proxyDirectory -Force | Out-Null
            Set-Content -LiteralPath $proxyFile -Value '<Configuration/>'
            Set-Content -LiteralPath $normalFile -Value 'x'

            Mock Get-TempDirectoryDefinition {
                @([pscustomobject]@{ Name = 'Benutzer-Temp'; Path = $userTemp; Description = 'Test' })
            }
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-TempDirectory

                (Test-Path -LiteralPath $proxyDirectory) | Should -Be $true
                (Test-Path -LiteralPath $proxyFile) | Should -Be $true
                (Test-Path -LiteralPath $normalFile) | Should -Be $false
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match '1 Dateien und 0 Verzeichnisse geloescht'
            }
            finally {
                Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'entfernt nur Proxy-Ordner frueherer Sitzungen' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            $script:MaintenanceForceCurrentContext = $true

            $sandbox = Join-Path ([IO.Path]::GetTempPath()) ('wmint_temproot_' + [guid]::NewGuid().ToString('N'))
            $userTemp = Join-Path $sandbox 'user-temp'
            $recentProxy = Join-Path $userTemp 'remoteIpMoProxy_MicrosoftPowerShellManagement_3.1.0.0_localhost_recent'
            $staleProxy = Join-Path $userTemp 'remoteIpMoProxy_MicrosoftPowerShellManagement_3.1.0.0_localhost_stale'
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_templog_' + [guid]::NewGuid().ToString('N') + '.log')

            foreach ($proxy in @($recentProxy, $staleProxy)) {
                New-Item -ItemType Directory -Path $proxy -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $proxy 'format.ps1xml') -Value '<Configuration/>'
            }
            (Get-Item -LiteralPath $recentProxy).LastWriteTime = (Get-Date).AddHours(-19)
            (Get-Item -LiteralPath $staleProxy).LastWriteTime = (Get-Date).AddHours(-21)

            Mock Get-TempDirectoryDefinition {
                @([pscustomobject]@{ Name = 'Benutzer-Temp'; Path = $userTemp; Description = 'Test' })
            }
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-TempDirectory

                (Test-Path -LiteralPath $recentProxy) | Should -Be $true
                (Test-Path -LiteralPath $staleProxy) | Should -Be $false
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match '1 Dateien und 1 Verzeichnisse geloescht'
            }
            finally {
                Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'folgt keiner Verknuepfung im Zielverzeichnis' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            $script:MaintenanceForceCurrentContext = $true

            $sandbox = Join-Path ([IO.Path]::GetTempPath()) ('wmint_temproot_' + [guid]::NewGuid().ToString('N'))
            $packageRoot = Join-Path $sandbox 'Packages'
            $stateParent = Join-Path $packageRoot 'App\LocalCache'
            $target = Join-Path $sandbox 'ziel'
            $junction = Join-Path $stateParent 'TempState'
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_templog_' + [guid]::NewGuid().ToString('N') + '.log')

            New-Item -ItemType Directory -Path $stateParent, $target -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $target 'wichtig.txt') -Value 'bleibt'
            New-Item -ItemType Junction -Path $junction -Target $target | Out-Null

            Mock Get-TempDirectoryDefinition {
                @([pscustomobject]@{ Name = 'UWP-TempStates'; Path = (Join-Path $packageRoot '*\LocalCache\TempState'); Description = 'Test' })
            }
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-TempDirectory

                (Test-Path -LiteralPath (Join-Path $target 'wichtig.txt')) | Should -Be $true
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Verknuepfung \(Reparse-Point\)'
            }
            finally {
                Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'entfernt einen Proxy-Ordner, der eine Verknuepfung ist, ohne das Ziel zu leeren' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            $script:MaintenanceForceCurrentContext = $true

            $sandbox = Join-Path ([IO.Path]::GetTempPath()) ('wmint_temproot_' + [guid]::NewGuid().ToString('N'))
            $userTemp = Join-Path $sandbox 'user-temp'
            $target = Join-Path $sandbox 'ziel'
            $staleProxy = Join-Path $userTemp 'remoteIpMoProxy_MicrosoftPowerShellManagement_3.1.0.0_localhost_stale'
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_templog_' + [guid]::NewGuid().ToString('N') + '.log')

            New-Item -ItemType Directory -Path $userTemp, $target -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $target 'wichtig.txt') -Value 'bleibt'
            New-Item -ItemType Junction -Path $staleProxy -Target $target | Out-Null
            (Get-Item -LiteralPath $staleProxy).LastWriteTime = (Get-Date).AddHours(-21)

            Mock Get-TempDirectoryDefinition {
                @([pscustomobject]@{ Name = 'Benutzer-Temp'; Path = $userTemp; Description = 'Test' })
            }
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-TempDirectory

                (Test-Path -LiteralPath (Join-Path $target 'wichtig.txt')) | Should -Be $true
                (Test-Path -LiteralPath $staleProxy) | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'sperrt das erhoehte Kindskript gegen Ersetzen' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $sandbox = Join-Path ([IO.Path]::GetTempPath()) ('wmint_temproot_' + [guid]::NewGuid().ToString('N'))
            $userTemp = Join-Path $sandbox 'user-temp'
            New-Item -ItemType Directory -Path $userTemp -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $userTemp 'a.tmp') -Value 'x'
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_templog_' + [guid]::NewGuid().ToString('N') + '.log')

            Mock Get-TempDirectoryDefinition {
                @([pscustomobject]@{ Name = 'Benutzer-Temp'; Path = $userTemp; Description = 'Test' })
            }
            $script:childScriptWriteBlocked = $false
            Mock Invoke-ElevatedCommand {
                $childScript = $null
                for ($i = 0; $i -lt ($ArgumentList.Count - 1); $i++) {
                    if ($ArgumentList[$i] -eq '-File') {
                        $childScript = $ArgumentList[$i + 1]
                    }
                }
                if ($childScript) {
                    try {
                        $handle = [IO.File]::Open($childScript, 'Open', 'Write', 'None')
                        $handle.Dispose()
                    }
                    catch {
                        $script:childScriptWriteBlocked = $true
                    }
                }
                return 0
            }
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-TempDirectory

                $script:childScriptWriteBlocked | Should -Be $true
            }
            finally {
                Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Variable -Name childScriptWriteBlocked -Scope Script -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt gesperrte Dateien ohne Fehler und ohne Fehler-EventID' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            $script:MaintenanceForceCurrentContext = $true

            $sandbox = Join-Path ([IO.Path]::GetTempPath()) ('wmint_temproot_' + [guid]::NewGuid().ToString('N'))
            $lockedFile = Join-Path $sandbox 'in-use.tmp'
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_templog_' + [guid]::NewGuid().ToString('N') + '.log')
            New-Item -ItemType Directory -Path $sandbox -Force | Out-Null
            Set-Content -LiteralPath $lockedFile -Value 'gesperrt'

            $handle = [IO.File]::Open($lockedFile, 'Open', 'Read', 'None')
            try {
                Mock Get-TempDirectoryDefinition {
                    @([pscustomobject]@{ Name = 'Test'; Path = $sandbox; Description = 'Test' })
                }
                $script:MaintenanceLogFile = $logFile

                { Clear-TempDirectory } | Should -Not -Throw

                (Test-Path -LiteralPath $lockedFile) | Should -Be $true
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'es verbleiben 1 Eintraege in Benutzung'
                Should -Invoke Write-EventLog -Times 0 -Exactly -ParameterFilter {
                    $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error
                }
            }
            finally {
                $handle.Dispose()
                Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet nicht vorhandene Verzeichnisse als uebersprungen' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            $script:MaintenanceForceCurrentContext = $true

            $missingPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_missing_' + [guid]::NewGuid().ToString('N'))
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_templog_' + [guid]::NewGuid().ToString('N') + '.log')

            Mock Get-TempDirectoryDefinition {
                @([pscustomobject]@{ Name = 'Fehlt'; Path = $missingPath; Description = 'Test' })
            }
            $script:MaintenanceLogFile = $logFile

            try {
                { Clear-TempDirectory } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'nicht vorhanden - uebersprungen'
                $log | Should -Match '1 nicht vorhanden'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wirft bei einem unbekannten -Name' {
            Mock Write-EventLog { }
            Mock Get-TempDirectoryDefinition {
                @([pscustomobject]@{ Name = 'LocalService-Temp'; Path = '%SystemRoot%\Temp'; Description = 'Test' })
            }
            $script:MaintenanceForceCurrentContext = $true
            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_templog_' + [guid]::NewGuid().ToString('N') + '.log')

            $thrown = $null

            try { Clear-TempDirectory -Name 'gibt-es-nicht' } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Match 'Unbekannte\ Temp-Namen'
        }

        It 'ueberspringt die Bereinigung, solange der Windows Installer laeuft' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            Mock Wait-MsiInstallIdle { $false }
            $script:MaintenanceForceCurrentContext = $true

            $sandbox = Join-Path ([IO.Path]::GetTempPath()) ('wmint_msi_' + [guid]::NewGuid().ToString('N'))
            $userTemp = Join-Path $sandbox 'user-temp'
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_templog_' + [guid]::NewGuid().ToString('N') + '.log')
            New-Item -ItemType Directory -Path $userTemp -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $userTemp 'keep.tmp') -Value 'bleibt'

            Mock Get-TempDirectoryDefinition {
                @([pscustomobject]@{ Name = 'Benutzer-Temp'; Path = $userTemp; Description = 'Test' })
            }
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-TempDirectory

                (Test-Path -LiteralPath (Join-Path $userTemp 'keep.tmp')) | Should -Be $true
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Temp-Bereinigung uebersprungen'
                $log | Should -Match '=== Temporaere Verzeichnisse leeren uebersprungen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 10102 }
            }
            finally {
                Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erhoeht sich per UAC, wenn der Prozess nicht erhoeht ist' {
            Mock Write-EventLog { }
            Mock Get-TempDirectoryDefinition { @() }
            Mock Test-IsElevated { $false }
            Mock Invoke-ElevatedCommand { 0 }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_templog_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-TempDirectory

                Should -Invoke Invoke-ElevatedCommand -Times 1 -Exactly -Scope It -ParameterFilter {
                    $FilePath -match '(?i)(powershell|pwsh)\.exe$' -and ($ArgumentList -contains '-File')
                }
                (Test-Path -LiteralPath $logFile) | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'nimmt ein im Benutzer-Temp liegendes Arbeitsverzeichnis temp_WinMaintenance aus' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            $script:MaintenanceForceCurrentContext = $true

            $sandbox = Join-Path ([IO.Path]::GetTempPath()) ('wmint_temproot_' + [guid]::NewGuid().ToString('N'))
            $userTemp = Join-Path $sandbox 'user-temp'
            $fallbackRoot = Join-Path $userTemp 'temp_WinMaintenance'
            $protectedFile = Join-Path $fallbackRoot 'WinMaintenance_Abort_test.txt'
            $normalFile = Join-Path $userTemp 'normal.tmp'
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_templog_' + [guid]::NewGuid().ToString('N') + '.log')

            New-Item -ItemType Directory -Path $fallbackRoot -Force | Out-Null
            Set-Content -LiteralPath $protectedFile -Value '0'
            Set-Content -LiteralPath $normalFile -Value 'x'

            Mock Get-TempDirectoryDefinition {
                @([pscustomobject]@{ Name = 'Benutzer-Temp'; Path = $userTemp; Description = 'Test' })
            }
            Mock Get-MaintenanceTempRoot { $fallbackRoot }
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-TempDirectory

                (Test-Path -LiteralPath $fallbackRoot) | Should -Be $true
                (Test-Path -LiteralPath $protectedFile) | Should -Be $true
                (Test-Path -LiteralPath $normalFile) | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

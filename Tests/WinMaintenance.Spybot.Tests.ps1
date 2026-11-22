# Pester-Tests fuer Update-Spybot und die Installationserkennung.
# Geschrieben fuer Pester 6 ("Should -Be", "Should -Invoke ... -Scope It").
#
# Geprueft wird:
# - Erkennung ueber die Deinstallationseintraege bzw. Standardverzeichnisse
# - Skip ohne Installation (EventID 11905)
# - Standardlauf: nur Signatur-/Programmupdate, kein Scan
# - -Scan: System-Scan und Bereinigung in einem Aufruf
#   (SDScan.exe /scan /autoclean ...); kein SDScanCmd.exe, kein SDCleaner.exe
# - Zusammenfassung mit Fundzahl, Bereinigungsstatus und Dauer
# - Wirkungskontrolle: ohne neue Bereinigungsdatei gilt die Bereinigung als
#   wirkungslos (Warnung 11905), auch wenn der Scan Exit-Code 0 meldet
# - Fehler des Scans (Exit-Code) und Zeitlimit fuehren zum Abbruch (11906);
#   die Spybot-Codes 2, 4 und 6 bedeuten Funde und sind Erfolg
# - -SkipSignatureUpdate und -DeepScan wirken auf die Argumente
# - -WhatIf fuehrt keine Aktionen aus

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Spybot-Installationserkennung' {

    InModuleScope WinMaintenance {

        It 'erkennt Spybot ueber den Deinstallationseintrag' {
            Mock Test-Path {
                param($LiteralPath)
                return $LiteralPath -like '*SpybotSD2\SDUpdateCmd.exe' -or $LiteralPath -like '*SpybotSD2\SDScan.exe'
            }
            Mock Get-ItemProperty {
                [pscustomobject]@{
                    DisplayName = 'Spybot - Search & Destroy'
                    DisplayVersion = '2.9.85.5'
                    InstallLocation = 'C:\Program Files (x86)\SpybotSD2\'
                }
            }

            $installation = Get-SpybotInstallation
            $installation.Version | Should -Be '2.9.85.5'
            $installation.InstallDir | Should -Be 'C:\Program Files (x86)\SpybotSD2'
            $installation.UpdateCommand | Should -Match 'SDUpdateCmd\.exe$'
            $installation.ScanCommand | Should -Match 'SDScan\.exe$'
            $installation.ScanCommand | Should -Not -Match 'SDScanCmd'
        }

        It 'liefert nur die Werkzeuge fuer Update und Scan' {
            Mock Test-Path {
                param($LiteralPath)
                return $LiteralPath -like '*SpybotSD2\SDUpdateCmd.exe' -or $LiteralPath -like '*SpybotSD2\SDScan.exe'
            }
            Mock Get-ItemProperty {
                [pscustomobject]@{
                    DisplayName = 'Spybot - Search & Destroy'
                    DisplayVersion = '2.9.85.5'
                    InstallLocation = 'C:\Program Files (x86)\SpybotSD2'
                }
            }

            $installation = Get-SpybotInstallation
            @($installation.PSObject.Properties.Name) | Should -Be @('Version', 'InstallDir', 'UpdateCommand', 'ScanCommand')
        }

        It 'liefert nichts, wenn keine Spybot-Dateien vorhanden sind' {
            Mock Test-Path { $false }
            Mock Get-ItemProperty { [pscustomobject]@{ DisplayName = 'Anderes Programm' } }

            $installation = Get-SpybotInstallation
            $installation | Should -Be $null
        }
    }
}

Describe 'Update-Spybot' {

    InModuleScope WinMaintenance {

        # Verfuegbarkeitspruefung des Scanners neutral beantworten, damit die
        # Tests unabhaengig von der installierten Spybot-Version sind.
        BeforeAll {
            Mock Get-Command {
                [pscustomobject]@{ Name = 'stub'; CommandType = 'Application'; Source = 'stub'; Path = 'stub' }
            } -ParameterFilter { $Name -like '*SDScan.exe' }

            function New-TestSpybotInstallation {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
                    Justification = 'Testdaten-Factory; veraendert keinen Systemzustand.')]
                param()
                [pscustomobject]@{
                    Version = '2.9.85.5'
                    InstallDir = 'C:\Program Files (x86)\SpybotSD2'
                    UpdateCommand = 'C:\Program Files (x86)\SpybotSD2\SDUpdateCmd.exe'
                    ScanCommand = 'C:\Program Files (x86)\SpybotSD2\SDScan.exe'
                }
            }

            function New-TestExternalResult {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
                    Justification = 'Testdaten-Factory; veraendert keinen Systemzustand.')]
                param(
                    [object]$ExitCode = 0,
                    [bool]$Killed = $false,
                    [bool]$TimedOut = $false,
                    [double]$ElapsedSeconds = 1.0
                )
                [pscustomobject]@{
                    Completed = (-not $Killed)
                    TimedOut = $TimedOut
                    Killed = $Killed
                    ExitCode = $ExitCode
                    ElapsedSeconds = $ElapsedSeconds
                }
            }

            function New-TestScanReport {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
                    Justification = 'Testdaten-Factory; veraendert keinen Systemzustand.')]
                param(
                    [int]$Found = 0,
                    [int]$Cleaned = 0,
                    [int]$Errors = 0,
                    [string]$Kind = 'cleaning'
                )
                $items = @()
                for ($i = 1; $i -le $Found; $i++) {
                    $items += [pscustomobject]@{
                        Product = 'Windows'
                        Kind = 'registrykey'
                        Item = "Punkt$i"
                        Path = 'HKCU\Software'
                        Found = $true
                        Cleaned = ($i -le $Cleaned)
                        Error = ($i -gt ($Found - $Errors))
                    }
                }
                [pscustomobject]@{
                    Source = 'C:\ProgramData\Spybot - Search & Destroy\Cleaning\261113-1010.xml'
                    Kind = $Kind
                    Items = $items
                    Found = $Found
                    Cleaned = $Cleaned
                    Errors = $Errors
                }
            }

            $script:updateCommand = 'C:\Program Files (x86)\SpybotSD2\SDUpdateCmd.exe'

            $script:scanCommand = 'C:\Program Files (x86)\SpybotSD2\SDScan.exe'
        }

        It 'ueberspringt den Schritt ohne Spybot-Installation' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { $null }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Spybot - Search & Destroy ist nicht installiert'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11905 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'aktualisiert im Standardlauf nur Signaturen und Programm' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout { New-TestExternalResult -ExitCode 0 }
            Mock Get-SpybotScanReport { $null }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile } | Should -Not -Throw

                Should -Invoke Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -Scope It -ParameterFilter { $FilePath -eq $updateCommand }
                Should -Invoke Invoke-ExternalCommandWithTimeout -Times 0 -Exactly -Scope It -ParameterFilter { $FilePath -eq $scanCommand }

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Spybot: Signaturen aktualisiert, kein System-Scan \(Unteroption aus\)\.'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erhoeht ohne -Scan nicht, wenn der Prozess nicht erhoeht ist' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Test-IsElevated { $false }
            Mock Invoke-ElevatedCommand { throw 'Ohne -Scan darf keine Erhoehung starten.' }
            Mock Invoke-ExternalCommandWithTimeout { New-TestExternalResult -ExitCode 0 }
            Mock Get-SpybotScanReport { $null }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-Spybot -LogPath $logFile } | Should -Not -Throw
                Should -Invoke Invoke-ElevatedCommand -Times 0 -Exactly -Scope It
                Should -Invoke Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -Scope It -ParameterFilter { $FilePath -eq $updateCommand }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erhoeht fuer den System-Scan, wenn der Prozess nicht erhoeht ist' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Test-IsElevated { $false }
            Mock Get-PreferredPowerShellExecutable {
                [pscustomobject]@{ Path = 'C:\fake\powershell.exe'; Engine = 'Windows PowerShell'; IsPowerShell7 = $false }
            }
            Mock Invoke-ElevatedCommand { 0 }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-Spybot -LogPath $logFile -Scan } | Should -Not -Throw
                Should -Invoke Invoke-ElevatedCommand -Times 1 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'scannt und bereinigt in einem Aufruf ueber SDScan.exe' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout {
                param($FilePath)
                if ($FilePath -eq $scanCommand) { return (New-TestExternalResult -ExitCode 0 -ElapsedSeconds 921) }
                return (New-TestExternalResult -ExitCode 0)
            }
            Mock Get-SpybotScanReport { New-TestScanReport -Found 7 -Cleaned 7 }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should -Not -Throw

                Should -Invoke Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -Scope It -ParameterFilter {
                    $FilePath -eq $scanCommand -and
                    ($ArgumentList -contains '/scan') -and
                    ($ArgumentList -contains '/autoclean') -and
                    ($ArgumentList -contains '/autoclose') -and
                    $NoOutputRedirect
                }
                Should -Invoke Invoke-ExternalCommandWithTimeout -Times 2 -Exactly -Scope It

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match '--- SDScan\.exe /scan /autoclean /silent /taskbarhide /autoclose ---'
                $log | Should -Not -Match 'SDScanCmd'
                $log | Should -Not -Match 'SDCleaner'
                $log | Should -Match 'System-Scan abgeschlossen \(Dauer 00:15:21\)\.'
                $log | Should -Match 'Spybot: Signaturen aktualisiert, Scan: 7 Funde, 7 bereinigt \(Bereinigung ausgefuehrt, Dauer 00:15:21\)\.'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet eine wirkungslose Bereinigung trotz Exit-Code 0' {
            # SDScan.exe meldet auch dann 0, wenn es nichts geloest hat. Ohne
            # neue Bereinigungsdatei bleibt es beim Textbericht - das ist eine
            # Warnung, kein Erfolg.
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout { New-TestExternalResult -ExitCode 0 }
            Mock Get-SpybotScanReport { New-TestScanReport -Found 3 -Cleaned 0 -Kind 'checks' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Bereinigung ohne Wirkung: keine neue Bereinigungsdatei unter Cleaning\.'
                $log | Should -Match 'Scan: 3 Funde, 0 bereinigt \(Bereinigung ohne Wirkung, Dauer'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11905 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet ohne Funde keine Warnung' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout { New-TestExternalResult -ExitCode 0 }
            Mock Get-SpybotScanReport { New-TestScanReport -Found 0 -Cleaned 0 -Kind 'checks' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'keine Funde zu loesen'
                Should -Invoke Write-EventLog -Times 0 -Exactly -Scope It -ParameterFilter { $EventId -eq 11905 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'protokolliert die Funde einzeln' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout { New-TestExternalResult -ExitCode 0 }
            Mock Get-SpybotScanReport { New-TestScanReport -Found 2 -Cleaned 2 }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Funde: 2 \(bereinigt 2, Fehler 0\)'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11904 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet keine Funde ohne Informationsereignis' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout { New-TestExternalResult -ExitCode 0 }
            Mock Get-SpybotScanReport { New-TestScanReport -Found 0 -Cleaned 0 }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Scan: 0 Funde, 0 bereinigt'
                Should -Invoke Write-EventLog -Times 0 -Exactly -Scope It -ParameterFilter { $EventId -eq 11904 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wertet die Spybot-Exit-Codes 2, 4 und 6 als Scan mit Funden' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout {
                param($FilePath)
                if ($FilePath -eq $scanCommand) { return (New-TestExternalResult -ExitCode 4) }
                return (New-TestExternalResult -ExitCode 0)
            }
            Mock Get-SpybotScanReport { New-TestScanReport -Found 3 -Cleaned 0 }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'System-Scan abgeschlossen'
                $log | Should -Match 'Scan: 3 Funde'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wertet den Absturz nach belegter Bereinigung nicht als Fehler' {
            # Auf dem Referenzsystem stuerzt SDScan.exe nach dem Loesen in
            # BrowsAlyzer3Lib.dll ab (0xc0000005). Die Bereinigung ist dann
            # bereits geschrieben - der Exit-Code darf sie nicht entwerten.
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout {
                param($FilePath)
                if ($FilePath -eq $scanCommand) { return (New-TestExternalResult -ExitCode -1073741819) }
                return (New-TestExternalResult -ExitCode 0)
            }
            Mock Get-SpybotScanReport { New-TestScanReport -Found 7 -Cleaned 7 }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'meldet Exit-Code -1073741819, die Bereinigung ist aber belegt'
                $log | Should -Match 'Scan: 7 Funde, 7 bereinigt \(Bereinigung ausgefuehrt'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11905 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'protokolliert einen Scan-Fehler mit EventID 11906' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout {
                param($FilePath)
                if ($FilePath -eq $scanCommand) { return (New-TestExternalResult -ExitCode 1) }
                return (New-TestExternalResult -ExitCode 0)
            }
            Mock Get-SpybotScanReport { $null }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                $thrown = $null
                try { Update-Spybot -SkipElevation -LogPath $logFile -Scan }
                catch { $thrown = $_.Exception.Message }
                $thrown | Should -Not -BeNullOrEmpty
                $thrown | Should -Match 'Exit-Code 1'

                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11906 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'bricht ab, wenn der Scan das Zeitlimit ueberschreitet' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout {
                param($FilePath)
                if ($FilePath -eq $scanCommand) {
                    return (New-TestExternalResult -ExitCode $null -Killed $true -TimedOut $true)
                }
                return (New-TestExternalResult -ExitCode 0)
            }
            Mock Get-SpybotScanReport { $null }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                $thrown = $null
                try { Update-Spybot -SkipElevation -LogPath $logFile -Scan -ScanTimeoutMinutes 1 }
                catch { $thrown = $_.Exception.Message }
                $thrown | Should -Not -BeNullOrEmpty
                $thrown | Should -Match 'Zeitlimit'

                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11906 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt das Signaturupdate mit -SkipSignatureUpdate' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout { New-TestExternalResult -ExitCode 0 }
            Mock Get-SpybotScanReport { $null }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-Spybot -SkipElevation -LogPath $logFile -SkipSignatureUpdate

                Should -Invoke Invoke-ExternalCommandWithTimeout -Times 0 -Exactly -Scope It -ParameterFilter { $FilePath -eq $updateCommand }
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Signaturupdate uebersprungen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ergaenzt mit -DeepScan den Schalter /deepscan' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout { New-TestExternalResult -ExitCode 0 }
            Mock Get-SpybotScanReport { New-TestScanReport }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-Spybot -SkipElevation -LogPath $logFile -Scan -DeepScan

                Should -Invoke Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -Scope It -ParameterFilter {
                    $FilePath -eq $scanCommand -and ($ArgumentList -contains '/deepscan') -and ($ArgumentList -contains '/autoclean')
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'aendert mit -WhatIf nichts' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout { New-TestExternalResult -ExitCode 0 }
            Mock Get-SpybotScanReport { $null }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-Spybot -SkipElevation -LogPath $logFile -WhatIf

                Should -Invoke Invoke-ExternalCommandWithTimeout -Times 0 -Exactly -Scope It
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'abgebrochen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

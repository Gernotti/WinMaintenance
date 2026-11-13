# Pester-Tests fuer Update-Spybot und die Installationserkennung.
# Geschrieben fuer Pester 3.4 ("Should Be", "Assert-MockCalled ... -Scope It").
#
# Geprueft wird:
# - Erkennung ueber die Deinstallationseintraege bzw. Standardverzeichnisse
# - Skip ohne Installation (EventID 9651)
# - Standardlauf: nur Signatur-/Programmupdate, kein Scan
# - -Scan: System-Scan ueber SDScan.exe, Bereinigungsauftrag ueber SDScanCmd.exe,
#   Bereinigung ueber SDCleaner.exe mit der Auftragsdatei
# - Zusammenfassung mit Fundzahl, Bereinigungsstatus und Dauer
# - Fehler des Scans (Exit-Code) und Zeitlimit fuehren zum Abbruch (9650);
#   die Spybot-Codes 2, 4 und 6 bedeuten Funde und sind Erfolg
# - Fehlende SDCleaner.exe ist eine Warnung, kein Schrittabbruch
# - -SkipSignatureUpdate und -DeepScan wirken auf die Argumente
# - -WhatIf fuehrt keine Aktionen aus

$repoRoot = Split-Path -Parent $PSScriptRoot
$manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

Import-Module $manifest -Force

Describe 'Spybot-Installationserkennung' {

    InModuleScope WinMaintenance {

        It 'erkennt Spybot ueber den Deinstallationseintrag' {
            Mock Test-Path {
                param($LiteralPath)
                return $LiteralPath -like '*SpybotSD2\SD*Cmd.exe' -or $LiteralPath -like '*SpybotSD2\SDScan.exe' -or $LiteralPath -like '*SpybotSD2\SDCleaner.exe'
            }
            Mock Get-ItemProperty {
                [pscustomobject]@{
                    DisplayName = 'Spybot - Search & Destroy'
                    DisplayVersion = '2.9.85.5'
                    InstallLocation = 'C:\Program Files (x86)\SpybotSD2\'
                }
            }

            $installation = Get-SpybotInstallation
            $installation.Version | Should Be '2.9.85.5'
            $installation.InstallDir | Should Be 'C:\Program Files (x86)\SpybotSD2'
            $installation.UpdateCommand | Should Match 'SDUpdateCmd\.exe$'
            $installation.ScanCommand | Should Match 'SDScan\.exe$'
            $installation.ScanCommand | Should Not Match 'SDScanCmd'
            $installation.ScanCmdCommand | Should Match 'SDScanCmd\.exe$'
            $installation.CleanerCommand | Should Match 'SDCleaner\.exe$'
            $installation.CleaningInstructionsFile | Should Match 'cleaningInstructions\.xml$'
        }

        It 'liefert nichts, wenn keine Spybot-Dateien vorhanden sind' {
            Mock Test-Path { $false }
            Mock Get-ItemProperty { [pscustomobject]@{ DisplayName = 'Anderes Programm' } }

            $installation = Get-SpybotInstallation
            $installation | Should Be $null
        }
    }
}

Describe 'Update-Spybot' {

    InModuleScope WinMaintenance {

        # Verfuegbarkeitspruefung von Scan und Reiniger neutral beantworten,
        # damit die Tests unabhaengig von der installierten Spybot-Version sind.
        Mock Get-Command {
            [pscustomobject]@{ Name = 'stub'; CommandType = 'Application'; Source = 'stub'; Path = 'stub' }
        } -ParameterFilter { $Name -like '*SDScan.exe' -or $Name -like '*SDScanCmd.exe' -or $Name -like '*SDCleaner.exe' }
        function New-TestSpybotInstallation {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
                Justification = 'Testdaten-Factory; veraendert keinen Systemzustand.')]
            param()
            [pscustomobject]@{
                Version = '2.9.85.5'
                InstallDir = 'C:\Program Files (x86)\SpybotSD2'
                UpdateCommand = 'C:\Program Files (x86)\SpybotSD2\SDUpdateCmd.exe'
                ScanCommand = 'C:\Program Files (x86)\SpybotSD2\SDScan.exe'
                ScanCmdCommand = 'C:\Program Files (x86)\SpybotSD2\SDScanCmd.exe'
                CleanerCommand = 'C:\Program Files (x86)\SpybotSD2\SDCleaner.exe'
                CleaningInstructionsFile = $script:spybotCleaningFile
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
                [int]$Errors = 0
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
                Kind = 'cleaning'
                Items = $items
                Found = $Found
                Cleaned = $Cleaned
                Errors = $Errors
            }
        }

        $updateCommand = 'C:\Program Files (x86)\SpybotSD2\SDUpdateCmd.exe'
        $scanCommand = 'C:\Program Files (x86)\SpybotSD2\SDScan.exe'
        $prepareCommand = 'C:\Program Files (x86)\SpybotSD2\SDScanCmd.exe'
        $cleanerCommand = 'C:\Program Files (x86)\SpybotSD2\SDCleaner.exe'
        $script:spybotCleaningFile = Join-Path ([IO.Path]::GetTempPath()) 'wmint_spybot_cleaning.xml'

        It 'ueberspringt den Schritt ohne Spybot-Installation' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { $null }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile } | Should Not Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match 'Spybot - Search & Destroy ist nicht installiert'
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9651 }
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
                { Update-Spybot -SkipElevation -LogPath $logFile } | Should Not Throw

                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -Scope It -ParameterFilter { $FilePath -eq $updateCommand }
                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 0 -Exactly -Scope It -ParameterFilter { $FilePath -eq $scanCommand }
                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 0 -Exactly -Scope It -ParameterFilter { $FilePath -eq $cleanerCommand }

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match 'Spybot: Signaturen aktualisiert, kein System-Scan \(Unteroption aus\)\.'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'scannt ueber SDScan.exe und bereinigt ueber SDCleaner.exe' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Remove-Item -LiteralPath $script:spybotCleaningFile -Force -ErrorAction SilentlyContinue
            Mock Invoke-ExternalCommandWithTimeout {
                param($FilePath)
                if ($FilePath -eq $scanCommand) { return (New-TestExternalResult -ExitCode 0 -ElapsedSeconds 921) }
                if ($FilePath -eq $prepareCommand) {
                    Set-Content -LiteralPath $script:spybotCleaningFile -Value '<cleaningInstructions />' -Encoding UTF8
                    return (New-TestExternalResult -ExitCode 0)
                }
                return (New-TestExternalResult -ExitCode 0)
            }
            Mock Get-SpybotScanReport { New-TestScanReport -Found 7 -Cleaned 7 }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should Not Throw

                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -Scope It -ParameterFilter {
                    $FilePath -eq $scanCommand -and ($ArgumentList -contains '/scan') -and ($ArgumentList -contains '/autoclose')
                }
                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -Scope It -ParameterFilter {
                    $FilePath -eq $prepareCommand -and ($ArgumentList -contains '/scan') -and ($ArgumentList -contains '/fixnone') -and ($ArgumentList -contains '/createtxtreport') -and $NoOutputRedirect
                }
                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -Scope It -ParameterFilter {
                    $FilePath -eq $cleanerCommand -and ($ArgumentList -contains '/autoclean') -and ($ArgumentList -contains $script:spybotCleaningFile)
                }

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match '--- SDScan\.exe /scan /silent /taskbarhide /autoclose ---'
                $log | Should Match '--- SDScanCmd\.exe /scan /fixnone /createtxtreport /silent /taskbarhide ---'
                $log | Should Match 'Bereinigungsauftrag: '
                $log | Should Match '--- SDCleaner\.exe <Bereinigungsauftrag> /autoclean /silent /taskbarhide /autoclose ---'
                $log | Should Match 'Bereinigung aktiv: Spybot loest die Funde des Bereinigungsauftrags \(/autoclean\)\.'
                $log | Should Match 'System-Scan abgeschlossen \(Dauer 00:15:21\)\.'
                $log | Should Match 'Spybot: Signaturen aktualisiert, Scan: 7 Funde, 7 bereinigt \(Bereinigung ausgefuehrt, Dauer 00:15:21\)\.'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $script:spybotCleaningFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt die Bereinigung ohne Bereinigungsauftrag' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Remove-Item -LiteralPath $script:spybotCleaningFile -Force -ErrorAction SilentlyContinue
            Mock Invoke-ExternalCommandWithTimeout { New-TestExternalResult -ExitCode 0 }
            Mock Get-SpybotScanReport { New-TestScanReport -Found 3 -Cleaned 0 }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should Not Throw

                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 0 -Exactly -Scope It -ParameterFilter { $FilePath -eq $cleanerCommand }
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match 'Kein Bereinigungsauftrag erstellt \(Datei fehlt\)'
                $log | Should Match 'Bereinigung uebersprungen \(kein Bereinigungsauftrag\)'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $script:spybotCleaningFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet einen abgebrochenen Bereinigungsauftrag in der Zusammenfassung' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Remove-Item -LiteralPath $script:spybotCleaningFile -Force -ErrorAction SilentlyContinue
            Mock Invoke-ExternalCommandWithTimeout {
                param($FilePath)
                if ($FilePath -eq $prepareCommand) {
                    return (New-TestExternalResult -ExitCode $null -Killed $true -TimedOut $true)
                }
                return (New-TestExternalResult -ExitCode 0)
            }
            Mock Get-SpybotScanReport { New-TestScanReport -Found 3 -Cleaned 0 }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan -PrepareTimeoutMinutes 1 } | Should Not Throw

                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 0 -Exactly -Scope It -ParameterFilter { $FilePath -eq $cleanerCommand }
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match 'Bereinigungsauftrag nach 1 Minuten abgebrochen \(Zeitlimit\)'
                $log | Should Match 'Bereinigung uebersprungen \(Auftrag abgebrochen\)'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $script:spybotCleaningFile -Force -ErrorAction SilentlyContinue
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
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should Not Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match 'Funde: 2 \(bereinigt 2, Fehler 0\)'
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9652 }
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
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should Not Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match 'Scan: 0 Funde, 0 bereinigt'
                Assert-MockCalled Write-EventLog -Times 0 -Exactly -Scope It -ParameterFilter { $EventId -eq 9652 }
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
            Remove-Item -LiteralPath $script:spybotCleaningFile -Force -ErrorAction SilentlyContinue

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should Not Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match 'System-Scan abgeschlossen'
                $log | Should Match 'Scan: 3 Funde'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $script:spybotCleaningFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'protokolliert einen Scan-Fehler mit EventID 9650' {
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
                $thrown | Should Not BeNullOrEmpty
                $thrown | Should Match 'Exit-Code 1'

                Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9650 }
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
                $thrown | Should Not BeNullOrEmpty
                $thrown | Should Match 'Zeitlimit'

                Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9650 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wertet eine abgebrochene Bereinigung als Warnung' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Remove-Item -LiteralPath $script:spybotCleaningFile -Force -ErrorAction SilentlyContinue
            Mock Invoke-ExternalCommandWithTimeout {
                param($FilePath)
                if ($FilePath -eq $prepareCommand) {
                    Set-Content -LiteralPath $script:spybotCleaningFile -Value '<cleaningInstructions />' -Encoding UTF8
                    return (New-TestExternalResult -ExitCode 0)
                }
                if ($FilePath -eq $cleanerCommand) {
                    return (New-TestExternalResult -ExitCode $null -Killed $true -TimedOut $true)
                }
                return (New-TestExternalResult -ExitCode 0)
            }
            Mock Get-SpybotScanReport { New-TestScanReport -Found 3 -Cleaned 1 }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan -CleanTimeoutMinutes 1 } | Should Not Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match 'Bereinigung abgebrochen \(Zeitlimit\)'
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9651 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $script:spybotCleaningFile -Force -ErrorAction SilentlyContinue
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

                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 0 -Exactly -Scope It -ParameterFilter { $FilePath -eq $updateCommand }
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match 'Signaturupdate uebersprungen'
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

                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -Scope It -ParameterFilter {
                    $FilePath -eq $scanCommand -and ($ArgumentList -contains '/deepscan')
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

                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 0 -Exactly -Scope It
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match 'abgebrochen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

# Pester-Tests fuer Update-Spybot und die Installationserkennung.
# Geschrieben fuer Pester 3.4 ("Should Be", "Assert-MockCalled ... -Scope It").
#
# Geprueft wird:
# - Erkennung ueber die Deinstallationseintraege bzw. Standardverzeichnisse
# - Skip ohne Installation (EventID 9651)
# - Standardlauf: nur Signatur-/Programmupdate, kein Scan
# - -Scan: Scan mit /fixall, Auswertung der Exit-Codes 0/2/4/6
# - Funde: zusaetzliche Info-EventID 9652, Schritt bleibt erfolgreich
# - Scan-Fehler (Exit-Code 1): EventID 9650
# - Zeitlimit des Scans fuehrt zum Abbruch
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
                return $LiteralPath -like '*SpybotSD2\SD*Cmd.exe'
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
            $installation.ScanCommand | Should Match 'SDScanCmd\.exe$'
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

        function New-TestSpybotInstallation {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
                Justification = 'Testdaten-Factory; veraendert keinen Systemzustand.')]
            param()
            [pscustomobject]@{
                Version = '2.9.85.5'
                InstallDir = 'C:\Program Files (x86)\SpybotSD2'
                UpdateCommand = 'C:\Program Files (x86)\SpybotSD2\SDUpdateCmd.exe'
                ScanCommand = 'C:\Program Files (x86)\SpybotSD2\SDScanCmd.exe'
            }
        }

        function New-TestExternalResult {
            [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
                Justification = 'Testdaten-Factory; veraendert keinen Systemzustand.')]
            param(
                [object]$ExitCode = 0,
                [bool]$Killed = $false,
                [bool]$TimedOut = $false
            )
            [pscustomobject]@{
                Completed = (-not $Killed)
                TimedOut = $TimedOut
                Killed = $Killed
                ExitCode = $ExitCode
                ElapsedSeconds = 1.0
            }
        }

        $updateCommand = 'C:\Program Files (x86)\SpybotSD2\SDUpdateCmd.exe'
        $scanCommand = 'C:\Program Files (x86)\SpybotSD2\SDScanCmd.exe'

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

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile } | Should Not Throw

                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -Scope It -ParameterFilter { $FilePath -eq $updateCommand }
                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 0 -Exactly -Scope It -ParameterFilter { $FilePath -eq $scanCommand }

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match 'Spybot: Signaturen aktualisiert, kein System-Scan \(Unteroption aus\)\.'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'scannt mit -Scan und bereinigt ueber /fixall' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout { New-TestExternalResult -ExitCode 0 }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should Not Throw

                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -Scope It -ParameterFilter {
                    $FilePath -eq $scanCommand -and ($ArgumentList -contains '/fixall')
                }

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match 'Bereinigung aktiv: Spybot entfernt gefundene Punkte nach dem Scan selbst \(/fixall\)\.'
                $log | Should Match 'Spybot: Signaturen aktualisiert, Scan: keine Funde \(Exit-Code 0\)\.'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wertet bereinigte Funde aus (Exit-Code 6)' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout {
                param($FilePath)
                if ($FilePath -eq 'C:\Program Files (x86)\SpybotSD2\SDScanCmd.exe') {
                    return (New-TestExternalResult -ExitCode 6)
                }
                return (New-TestExternalResult -ExitCode 0)
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should Not Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should Match 'Spybot: Signaturen aktualisiert, Scan: Spyware und Usage Tracks bereinigt \(Exit-Code 6\)\.'
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9652 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'protokolliert einen Scan-Fehler mit EventID 9650' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout {
                param($FilePath)
                if ($FilePath -eq 'C:\Program Files (x86)\SpybotSD2\SDScanCmd.exe') {
                    return (New-TestExternalResult -ExitCode 1)
                }
                return (New-TestExternalResult -ExitCode 0)
            }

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
                if ($FilePath -eq 'C:\Program Files (x86)\SpybotSD2\SDScanCmd.exe') {
                    return (New-TestExternalResult -ExitCode $null -Killed $true -TimedOut $true)
                }
                return (New-TestExternalResult -ExitCode 0)
            }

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

        It 'ueberspringt das Signaturupdate mit -SkipSignatureUpdate' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout { New-TestExternalResult -ExitCode 0 }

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

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-Spybot -SkipElevation -LogPath $logFile -Scan -DeepScan

                Assert-MockCalled Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -Scope It -ParameterFilter { $ArgumentList -contains '/deepscan' }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'aendert mit -WhatIf nichts' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation { New-TestSpybotInstallation }
            Mock Invoke-ExternalCommandWithTimeout { New-TestExternalResult -ExitCode 0 }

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

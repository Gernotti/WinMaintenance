# Pester-Tests fuer die Auswertung der Spybot-Reportdateien.
# Geschrieben fuer Pester 6 ("Should -Be", "Should -Invoke ... -Scope It").
#
# Geprueft wird:
# - Funde landen einzeln im Log und in der Zusammenfassung von Update-Spybot
# - Loesefehler werden als solche ausgewiesen
# - Lesen der Bereinigungsdatei (Cleaning\*.xml) mit found/cleaned/error
# - Dateien aus einem frueheren Lauf werden ignoriert
# - Rueckfall auf den Textbericht (Logs\Checks.*.txt)
# - Begrenzung langer Fundlisten in Write-SpybotScanReport

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Spybot-Report im Log' {

    InModuleScope WinMaintenance {

        # Verfuegbarkeitspruefung von Scan und Reiniger neutral beantworten,
        # damit die Tests unabhaengig von der installierten Spybot-Version sind.
        BeforeAll {
            Mock Get-Command {
                [pscustomobject]@{ Name = 'stub'; CommandType = 'Application'; Source = 'stub'; Path = 'stub' }
            } -ParameterFilter { $Name -like '*SDScan.exe' }
        }

        It 'schreibt die bereinigten Funde ins Log und in die Zusammenfassung' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation {
                [pscustomobject]@{
                    Version = '2.9.85.5'
                    InstallDir = 'C:\Program Files (x86)\SpybotSD2'
                    UpdateCommand = 'C:\Program Files (x86)\SpybotSD2\SDUpdateCmd.exe'
                    ScanCommand = 'C:\Program Files (x86)\SpybotSD2\SDScan.exe'
                }
            }
            Mock Invoke-ExternalCommandWithTimeout {
                param($FilePath)
                if ($FilePath -eq 'C:\Program Files (x86)\SpybotSD2\SDScan.exe') {
                    return [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = 0; ElapsedSeconds = 60.0 }
                }
                return [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = 0; ElapsedSeconds = 5.0 }
            }
            Mock Get-SpybotScanReport {
                [pscustomobject]@{
                    Source = 'C:\ProgramData\Spybot - Search & Destroy\Cleaning\261113-0813.xml'
                    Kind = 'cleaning'
                    Items = @(
                        [pscustomobject]@{ Product = '7-Zip'; Kind = 'registryvalue'; Item = 'Folder history'; Path = 'HKCU\Software\7-ZIP\FM'; Found = $true; Cleaned = $true; Error = $false }
                        [pscustomobject]@{ Product = 'Log'; Kind = 'file'; Item = 'setupact.log'; Path = 'C:\WINDOWS\'; Found = $true; Cleaned = $true; Error = $false }
                    )
                    Found = 2
                    Cleaned = 2
                    Errors = 0
                }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Funde: 2 \(bereinigt 2, Fehler 0\) - Quelle: Cleaning\\261113-0813\.xml'
                $log | Should -Match '- 7-Zip: Folder history \(Registrierungswert, bereinigt\)'
                $log | Should -Match 'Spybot: Signaturen aktualisiert, Scan: 2 Funde, 2 bereinigt \(Bereinigung ausgefuehrt, Dauer 00:01:00\)\.'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath (Join-Path ([IO.Path]::GetTempPath()) 'wmint_spybot_report_cleaning.xml') -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet Loesefehler in der Zusammenfassung' {
            Mock Write-EventLog { }
            Mock Get-SpybotInstallation {
                [pscustomobject]@{
                    Version = '2.9.85.5'
                    InstallDir = 'C:\Program Files (x86)\SpybotSD2'
                    UpdateCommand = 'C:\Program Files (x86)\SpybotSD2\SDUpdateCmd.exe'
                    ScanCommand = 'C:\Program Files (x86)\SpybotSD2\SDScan.exe'
                }
            }
            Mock Invoke-ExternalCommandWithTimeout {
                param($FilePath)
                if ($FilePath -eq 'C:\Program Files (x86)\SpybotSD2\SDScan.exe') {
                    return [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = 0; ElapsedSeconds = 60.0 }
                }
                return [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = 0; ElapsedSeconds = 5.0 }
            }
            Mock Get-SpybotScanReport {
                [pscustomobject]@{
                    Source = 'C:\ProgramData\Spybot - Search & Destroy\Cleaning\261113-0813.xml'
                    Kind = 'cleaning'
                    Items = @(
                        [pscustomobject]@{ Product = 'Browser'; Kind = 'registrykey'; Item = 'Startseite'; Path = 'HKCU\Software'; Found = $true; Cleaned = $false; Error = $true }
                    )
                    Found = 1
                    Cleaned = 0
                    Errors = 1
                }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-Spybot -SkipElevation -LogPath $logFile -Scan } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Scan: 1 Funde, 0 bereinigt, 1 Loesefehler'
                $log | Should -Match 'Fehler beim Loesen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath (Join-Path ([IO.Path]::GetTempPath()) 'wmint_spybot_report_cleaning.xml') -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Get-SpybotScanReport' {

    InModuleScope WinMaintenance {

        It 'liest die Bereinigungsdatei des Laufs' {
            $daten = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path (Join-Path $daten 'Cleaning') -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $daten 'Logs') -Force | Out-Null
            $xmlPath = Join-Path $daten 'Cleaning\261113-0813.xml'

            $xmlText = @'
<?xml version="1.0" encoding="utf-8" ?>
<cleaningInstructions source="SDScan" closeInternet="0" attempts="1" cleaned="1">
  <product name="7-Zip">
    <registryvalue found="1" cleaned="1" error="0" item="FolderHistory" path="HKEY_USERS\S-1-5-21\Software\7-ZIP\FM\" action="delete" />
  </product>
  <product name="Log">
    <file found="1" cleaned="0" error="1" item="setupact.log" path="C:\WINDOWS\" action="delete" />
    <file found="0" cleaned="1" error="0" item="leer.log" path="C:\" action="delete" />
  </product>
</cleaningInstructions>
'@

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Set-Content -LiteralPath $xmlPath -Value $xmlText -Encoding UTF8

                $report = Get-SpybotScanReport -Since (Get-Date).AddMinutes(-5) -DataDirectory $daten -LogPath $logFile

                $report | Should -Not -Be $null
                $report.Kind | Should -Be 'cleaning'
                $report.Items.Count | Should -Be 3
                # Alle drei Punkte gelten als Fund; 'found=0' bedeutet nur,
                # dass der Punkt beim Loesen schon weg war.
                $report.Found | Should -Be 3
                $report.Cleaned | Should -Be 2
                $report.Errors | Should -Be 1
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $daten -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'zaehlt Spybots Pruefvermerk ftStatus nicht als Fund' {
            $daten = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path (Join-Path $daten 'Cleaning') -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $daten 'Logs') -Force | Out-Null
            $xmlPath = Join-Path $daten 'Cleaning\261113-2149.xml'

            $xmlText = @'
<?xml version="1.0" encoding="utf-8" ?>
<cleaningInstructions source="SDScanCmd" closeInternet="0">
  <product name="Log">
    <file found="1" cleaned="1" error="0" item="setupact.log" path="C:\WINDOWS\" action="delete" />
  </product>
  <product name="Fehler bei &#220;berpr&#252;fung!">
    <ftStatus found="1" cleaned="0" error="0" tempItemIndex="1" />
  </product>
</cleaningInstructions>
'@

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Set-Content -LiteralPath $xmlPath -Value $xmlText -Encoding UTF8

                $report = Get-SpybotScanReport -Since (Get-Date).AddMinutes(-5) -DataDirectory $daten -LogPath $logFile

                $report | Should -Not -Be $null
                $report.Kind | Should -Be 'cleaning'
                $report.Items.Count | Should -Be 1
                $report.Found | Should -Be 1
                $report.Cleaned | Should -Be 1
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $daten -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ignoriert Dateien aus einem frueheren Lauf' {
            $daten = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path (Join-Path $daten 'Cleaning') -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $daten 'Logs') -Force | Out-Null
            $xmlPath = Join-Path $daten 'Cleaning\260101-0000.xml'

            try {
                '<cleaningInstructions><product name="Alt"><file found="1" cleaned="1" error="0" item="x" path="C:\" /></product></cleaningInstructions>' |
                    Set-Content -LiteralPath $xmlPath -Encoding UTF8
                (Get-Item -LiteralPath $xmlPath).LastWriteTime = (Get-Date).AddHours(-3)

                $report = Get-SpybotScanReport -Since (Get-Date).AddMinutes(-5) -DataDirectory $daten
                $report | Should -Be $null
            }
            finally {
                Remove-Item -LiteralPath $daten -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'faellt auf den Textbericht zurueck' {
            $daten = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path (Join-Path $daten 'Cleaning') -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $daten 'Logs') -Force | Out-Null
            $txtPath = Join-Path $daten 'Logs\Checks.261113-0813.txt'

            $txtText = @'
Search results from Spybot - Search & Destroy

13.11.2026 08:13:15
Scan took 00:14:11.
9 items found.

7-Zip: [SBI $12C3A52C] Folder history (Registry Value, nothing done)
  HKEY_USERS\S-1-5-21\Software\7-ZIP\FM\FolderHistory
'@

            try {
                Set-Content -LiteralPath $txtPath -Value $txtText -Encoding UTF8

                $report = Get-SpybotScanReport -Since (Get-Date).AddMinutes(-5) -DataDirectory $daten

                $report | Should -Not -Be $null
                $report.Kind | Should -Be 'checks'
                $report.Found | Should -Be 1
                $report.Cleaned | Should -Be 0
                $report.Items[0].Product | Should -Be '7-Zip'
                $report.Items[0].Item | Should -Be 'Folder history'
            }
            finally {
                Remove-Item -LiteralPath $daten -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Write-SpybotScanReport' {

    InModuleScope WinMaintenance {

        It 'begrenzt lange Fundlisten und nennt den Rest' {
            $items = @()
            for ($i = 1; $i -le 20; $i++) {
                $items += [pscustomobject]@{
                    Product = 'Windows'
                    Kind = 'registryvalue'
                    Item = "Punkt$i"
                    Path = 'HKCU\Software'
                    Found = $true
                    Cleaned = $true
                    Error = $false
                }
            }
            $report = [pscustomobject]@{
                Source = 'C:\ProgramData\Spybot - Search & Destroy\Cleaning\261113-0813.xml'
                Kind = 'cleaning'
                Items = $items
                Found = 20
                Cleaned = 20
                Errors = 0
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Write-SpybotScanReport -Report $report -LogPath $logFile -MaxItems 5

                $log = Get-Content -LiteralPath $logFile -Raw
                ([regex]::Matches($log, '  - Windows: Punkt')).Count | Should -Be 5
                $log | Should -Match '\.\.\. und 15 weitere Funde'
                $log | Should -Match 'Funde: 20 \(bereinigt 20, Fehler 0\)'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath (Join-Path ([IO.Path]::GetTempPath()) 'wmint_spybot_report_cleaning.xml') -Force -ErrorAction SilentlyContinue
            }
        }

        It 'listet auch Punkte, die beim Loesen nicht mehr vorhanden waren' {
            # Live-Fall 14.11.2026: Spybot meldet vier Punkte, zwei davon mit
            # found=0 (MS DirectInput). Ohne sie fehlten der Kopfzeile Zeilen.
            $report = [pscustomobject]@{
                Source = 'C:\ProgramData\Spybot - Search & Destroy\Cleaning\261114-140731.xml'
                Kind = 'cleaning'
                Items = @(
                    [pscustomobject]@{
                        Product = 'MS DirectInput'
                        Kind = 'registryvalue'
                        Item = 'Name'
                        Path = 'HKEY_USERS\S-1-5-21\Software\Microsoft\DirectInput\'
                        Found = $false
                        Cleaned = $true
                        Error = $false
                    }
                    [pscustomobject]@{
                        Product = 'Windows'
                        Kind = 'registryvalue'
                        Item = 'Installation Sources'
                        Path = 'HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\Setup\'
                        Found = $true
                        Cleaned = $true
                        Error = $false
                    }
                )
                Found = 2
                Cleaned = 2
                Errors = 0
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Write-SpybotScanReport -Report $report -LogPath $logFile

                $log = Get-Content -LiteralPath $logFile -Raw
                ([regex]::Matches($log, '(?m)^  - ')).Count | Should -Be 2
                $log | Should -Match 'MS DirectInput: Name \(Registrierungswert, bereinigt, beim Loesen nicht mehr vorhanden\)'
                $log | Should -Match 'Windows: Installation Sources \(Registrierungswert, bereinigt\)'
                $log | Should -Match 'Funde: 2 \(bereinigt 2, Fehler 0\)'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'tut nichts ohne Report' {
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_spybot_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                { Write-SpybotScanReport -Report $null -LogPath $logFile } | Should -Not -Throw
                Test-Path -LiteralPath $logFile | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath (Join-Path ([IO.Path]::GetTempPath()) 'wmint_spybot_report_cleaning.xml') -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

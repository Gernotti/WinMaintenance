# Pester-Tests fuer die privaten Hilfsfunktionen des Moduls WinMaintenance.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Die Hilfsfunktionen Write-MaintenanceEvent, Start-MaintenanceStep und
# Complete-MaintenanceStep sind Private-Funktionen des Moduls. Sie werden
# ueber InModuleScope im Modulkontext getestet; das Modul wird zuvor geladen.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Private Hilfsfunktionen des Moduls WinMaintenance' {

    InModuleScope WinMaintenance {

        It 'Write-MaintenanceEvent schreibt mit standardmaessigem EventID 1000 als Information' {
            Mock Write-EventLog { }

            Write-MaintenanceEvent -Message 'Standardtestmeldung'

            Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                $LogName -eq 'Application' -and
                $Source -eq 'FullMaintenanceScript' -and
                $EventId -eq 1000 -and
                $EntryType -eq [System.Diagnostics.EventLogEntryType]::Information -and
                $Message -eq 'Standardtestmeldung'
            }
        }

        It 'Write-MaintenanceEvent setzt explizit EventID und Typ' {
            Mock Write-EventLog { }

            Write-MaintenanceEvent -Message 'Fehlermeldung' -EventID 42 -Type Error

            Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                $EventId -eq 42 -and
                $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -and
                $Message -eq 'Fehlermeldung'
            }
        }

        It 'Start-MaintenanceStep liefert eine laufende Stopwatch und loggt die Start-EventID des Schritts' {
            Mock Write-EventLog { }

            $sw = Start-MaintenanceStep -Name 'SFC' -StepId 2

            ($sw -is [System.Diagnostics.Stopwatch]) | Should -Be $true
            $sw.IsRunning | Should -Be $true
            Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                $EventId -eq 10200 -and $Message -eq 'SFC gestartet.'
            }
        }

        It 'Complete-MaintenanceStep stoppt die Uhr, loggt die Abschluss-EventID und die Abschlusszeile' {
            Mock Write-EventLog { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $originalLog = $script:MaintenanceLogFile
            $script:MaintenanceLogFile = $logFile

            try {
                $sw = [System.Diagnostics.Stopwatch]::StartNew()
                Complete-MaintenanceStep -Name 'Defragmentierung' -StepId 5 -Stopwatch $sw

                $sw.IsRunning | Should -Be $false
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 10501 -and $Message -like 'Defragmentierung abgeschlossen in *'
                }
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match '=== Defragmentierung erledigt nach \d{2}:\d{2}:\d{2}\.\d \|'
            }
            finally {
                $script:MaintenanceLogFile = $originalLog
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Complete-MaintenanceStep protokolliert abgebrochene Schritte mit Grund' {
            Mock Write-EventLog { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $originalLog = $script:MaintenanceLogFile
            $script:MaintenanceLogFile = $logFile

            try {
                $sw = [System.Diagnostics.Stopwatch]::StartNew()
                Complete-MaintenanceStep -Name 'SFC' -StepId 2 -Stopwatch $sw -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen.'

                $sw.IsRunning | Should -Be $false
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 10202 -and $Message -eq 'SFC abgebrochen.'
                }
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'Grund: Vom Benutzer abgebrochen\.'
                $content | Should -Match '=== SFC abgebrochen \| \d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} ==='
            }
            finally {
                $script:MaintenanceLogFile = $originalLog
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Write-MaintenanceLogOutput entfernt NULs, Fortschrittsbalken und doppelte Leerzeilen' {
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')

            try {
                "A`0B" | Write-MaintenanceLogOutput -LogPath $logFile | Out-Null
                "`n[== 10% ==]`n`n`nC" | Write-MaintenanceLogOutput -LogPath $logFile | Out-Null

                $content = [IO.File]::ReadAllText($logFile)
                $content.Contains([char]0) | Should -Be $false
                $content | Should -Not -Match '\[== 10% ==\]'
                $content | Should -Match 'AB'
                $content | Should -Match 'C'
                $content | Should -Not -Match "`r`n`r`n`r`n"
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Write-MaintenanceLogOutput entfernt ANSI/OSC-Sequenzen und fasst Chocolatey-Fortschritt zusammen' {
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $esc = [char]27

            try {
                # Realistischer Choco-Block: mehrere Progress-Zeilen, danach die
                # Abschlusszeile; nur die letzte Progress-Zeile je Block bleibt.
                "A`n${esc}[90mT${esc}[39m  Upgrade`n${esc}]8;;https://example.invalid${esc}\Klink${esc}]8;;${esc}\`nProgress: 26% - Downloading 2/78`nProgress: 78% - Downloading 50/78`nProgress: 100% - Saving 6.17 MB of 6.17 MB`nB" |
                    Write-MaintenanceLogOutput -LogPath $logFile | Out-Null

                "Completed download of C:\temp\pkg.zip" |
                    Write-MaintenanceLogOutput -LogPath $logFile | Out-Null

                $content = [IO.File]::ReadAllText($logFile)
                $content.Contains([char]27) | Should -Be $false
                $content | Should -Match 'T  Upgrade'
                $content | Should -Match 'link'
                $content | Should -Match 'Progress: 100% - Saving 6.17 MB of 6.17 MB'
                $content | Should -Not -Match 'Progress: 26%'
                $content | Should -Not -Match 'Progress: 78%'
                ([regex]::Matches($content, 'Progress:')).Count | Should -Be 1
                $content | Should -Match 'Completed download of'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'behaelt bei Cursor-Frames nur den letzten sichtbaren Stand' {
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $esc = [char]27

            try {
                # Fortschritts-Spinner, der die Zeile per Cursorsteuerung
                # ueberschreibt: nur der letzte Frame darf im Log stehen.
                "${esc}[2KFrame 1${esc}[1G${esc}[2KFrame 2${esc}[1G${esc}[2KFrame 3" |
                    Write-MaintenanceLogOutput -LogPath $logFile | Out-Null

                $content = [IO.File]::ReadAllText($logFile)
                $content | Should -Match 'Frame 3'
                $content | Should -Not -Match 'Frame 1'
                $content | Should -Not -Match 'Frame 2'
                ([regex]::Matches($content, 'Frame')).Count | Should -Be 1
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'behaelt bei Wagenruecklauf-Frames nur den letzten sichtbaren Stand' {
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')

            try {
                "Alt`rMittel`rNeu" | Write-MaintenanceLogOutput -LogPath $logFile | Out-Null

                $content = [IO.File]::ReadAllText($logFile)
                $content | Should -Match 'Neu'
                $content | Should -Not -Match 'Alt'
                $content | Should -Not -Match 'Mittel'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'laesst doppelte Zeilen ohne -CollapseConsecutiveDuplicates unveraendert' {
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')

            try {
                "WARNUNG: bits wartet`nWARNUNG: bits wartet`nEnde" |
                    Write-MaintenanceLogOutput -LogPath $logFile | Out-Null

                ([regex]::Matches([IO.File]::ReadAllText($logFile), 'WARNUNG: bits wartet')).Count | Should -Be 2
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fasst mit -CollapseConsecutiveDuplicates nur direkt aufeinanderfolgende gleiche Zeilen zusammen' {
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')

            try {
                # Zweimal dieselbe Warnung, zwei gleiche Funde, dazwischen
                # anderer Text und am Ende erneut zwei gleiche Zeilen.
                "WARNUNG: bits wartet`nWARNUNG: bits wartet`nFund A`nFund A`nFund B`nFund A`nFund A" |
                    Write-MaintenanceLogOutput -LogPath $logFile -CollapseConsecutiveDuplicates | Out-Null

                $lines = @(Get-Content -LiteralPath $logFile | Where-Object { $_ -ne '' })
                ($lines -join '|') | Should -Be 'WARNUNG: bits wartet|Fund A|Fund B|Fund A'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'New-MaintenanceLogPath nutzt Jahr-Monat-Tag_Stunde-Minute' {
            $logDir = Join-Path ([IO.Path]::GetTempPath()) ('wmlog_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $logDir | Out-Null

            try {
                $timestamp = Get-Date '2026-11-28 23:58:12'
                (New-MaintenanceLogPath -Directory $logDir -Timestamp $timestamp) |
                    Should -Be (Join-Path $logDir 'WinMaintenance_2026-11-28_23-58.log')
            }
            finally {
                Remove-Item -LiteralPath $logDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'New-MaintenanceLogPath ergaenzt bei Kollision die Sekunde, ohne Dateien umzubenennen' {
            $logDir = Join-Path ([IO.Path]::GetTempPath()) ('wmlog_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $logDir | Out-Null

            try {
                $timestamp = Get-Date '2026-11-28 23:58:12'
                $minuteLog = Join-Path $logDir 'WinMaintenance_2026-11-28_23-58.log'
                Set-Content -LiteralPath $minuteLog -Value 'lauf 1' -Encoding UTF8

                $secondLog = New-MaintenanceLogPath -Directory $logDir -Timestamp $timestamp
                $secondLog | Should -Be (Join-Path $logDir 'WinMaintenance_2026-11-28_23-58-12.log')

                # Die bestehende Datei bleibt unveraendert; der naechste Name
                # weicht auf den Zaehler aus, auch wenn nur die ZIP belegt ist.
                (Get-Content -LiteralPath $minuteLog -Raw).Trim() | Should -Be 'lauf 1'
                Set-Content -LiteralPath $secondLog -Value 'lauf 2' -Encoding UTF8
                Set-Content -LiteralPath ([IO.Path]::ChangeExtension($secondLog, '.zip')) -Value 'zip' -Encoding Ascii

                (New-MaintenanceLogPath -Directory $logDir -Timestamp $timestamp) |
                    Should -Be (Join-Path $logDir 'WinMaintenance_2026-11-28_23-58-12_2.log')
                (Test-Path -LiteralPath (Join-Path $logDir 'WinMaintenance_2026-11-28_23-58a.log')) | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $logDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Remove-MaintenanceStackTrace entfernt Aufrufspuren und behaelt die Meldung' {
            $text = @'
Mindestens ein Laufwerk wurde durch den Watchdog abgebrochen (E:).
bei Optimize-Drive, C:\repo\Optimize-Drive.ps1: Zeile 188
bei <ScriptBlock>, C:\Temp\WinMaintenanceStep_1234.ps1: Zeile 8
    + CategoryInfo          : NotSpecified: (:) [], Exception
    + FullyQualifiedErrorId : ScriptFailed
'@

            $filtered = Remove-MaintenanceStackTrace -Text $text
            $filtered | Should -Match 'Mindestens ein Laufwerk wurde durch den Watchdog abgebrochen \(E:\)\.'
            $filtered | Should -Not -Match 'Optimize-Drive'
            $filtered | Should -Not -Match 'WinMaintenanceStep_1234'
            $filtered | Should -Not -Match 'CategoryInfo'
            $filtered | Should -Not -Match 'FullyQualifiedErrorId'

            # Ohne Aufrufspur bleibt der Text unveraendert.
            (Remove-MaintenanceStackTrace -Text 'Nur eine Meldung.') | Should -Be 'Nur eine Meldung.'
            (Remove-MaintenanceStackTrace -Text '') | Should -Be ''
        }

        It 'Get-MaintenanceProcessSnapshot nennt Phase, PID und markiert den Schritt-Prozess' {
            $text = Get-MaintenanceProcessSnapshot -Phase 'Testaufnahme' -RootProcessId $PID

            $text | Should -Match '# Prozessaufnahme: \d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}'
            $text | Should -Match '# Phase: Testaufnahme'
            $text | Should -Match "# Schritt-Prozess \(PID\): $PID"
            $text | Should -Match ([regex]::Escape("PID $PID,"))
            $text | Should -Match '\[Schritt\]'
        }

        It 'Wait-StoreScanCacheRefresh wartet standardmaessig 15 Sekunden und bei Seconds 0 nicht' {
            Mock Start-Sleep { }
            Mock Write-MaintenanceLogOutput { }

            Wait-StoreScanCacheRefresh
            Wait-StoreScanCacheRefresh -Seconds 0

            # Genau ein Sleep, und zwar mit dem Standardwert 15.
            Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 15 }
            Should -Invoke Write-MaintenanceLogOutput -Times 2 -Exactly
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -ParameterFilter {
                $InputObject -like 'Store-Scan-Task (ScanForUpdatesAsUser) gestartet; 15 Sekunden Wartezeit*'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -ParameterFilter {
                $InputObject -like 'Store-Scan-Task (ScanForUpdatesAsUser) gestartet; 0 Sekunden Wartezeit*'
            }
        }

        It 'ConvertTo-ProcessArgumentString laesst Argumente ohne Sonderzeichen unveraendert' {
            (ConvertTo-ProcessArgumentString -Argument 'C:\Windows\System32') | Should -Be 'C:\Windows\System32'
            (ConvertTo-ProcessArgumentString -Argument '/autoclean') | Should -Be '/autoclean'
        }

        It 'ConvertTo-ProcessArgumentString quotet Leerzeichen und leere Argumente' {
            (ConvertTo-ProcessArgumentString -Argument 'C:\Program Files (x86)\SpybotSD2\cleaningInstructions.xml') |
                Should -Be '"C:\Program Files (x86)\SpybotSD2\cleaningInstructions.xml"'
            (ConvertTo-ProcessArgumentString -Argument '') | Should -Be '""'
        }

        It 'ConvertTo-ProcessArgumentString maskiert Anfuehrungszeichen und Backslashes' {
            (ConvertTo-ProcessArgumentString -Argument 'a"b') | Should -Be '"a\"b"'
            (ConvertTo-ProcessArgumentString -Argument 'C:\Ordner mit Leerzeichen\') |
                Should -Be '"C:\Ordner mit Leerzeichen\\"'
        }

        It 'Get-MaintenanceBuildSuffix laesst die Repository-Version ohne Endung' {
            (Get-MaintenanceBuildSuffix -ModuleRoot 'C:\repo\WinMaintenance') | Should -Be ''
        }

        It 'Get-MaintenanceBuildSuffix kennzeichnet das Deploy-Bundle mit sf' {
            (Get-MaintenanceBuildSuffix -ModuleRoot 'C:\app\Deploy\.module') | Should -Be 'sf'
            (Get-MaintenanceBuildSuffix -ModuleRoot 'C:\app\Deploy\.module\') | Should -Be 'sf'
        }

        It 'Compare-ApplicationVersion vergleicht numerisch und ignoriert Zusatzzeichen' {
            (Compare-ApplicationVersion -Left '0.19.2' -Right '0.20.3') | Should -Be -1
            (Compare-ApplicationVersion -Left '0.20.3' -Right '0.19.2') | Should -Be 1
            (Compare-ApplicationVersion -Left '1.8.0_513' -Right '1.8.0.513') | Should -Be 0
            (Compare-ApplicationVersion -Left '2.0' -Right '2.0.0.0') | Should -Be 0
            (Compare-ApplicationVersion -Left '7.2.22' -Right '7.2.9') | Should -Be 1
            (Compare-ApplicationVersion -Left '' -Right '1.0') | Should -Be -1
        }

        It 'Write-MaintenanceStartFailureLog nutzt die neue Logdatei' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_start_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null

            try {
                $path = Write-MaintenanceStartFailureLog -Reason 'Die UAC-Abfrage wurde abgebrochen.' -Directory $root

                [IO.Path]::GetDirectoryName($path) | Should -Be $root
                [IO.Path]::GetFileName($path) | Should -Match '^WinMaintenance_\d{4}-\d{2}-\d{2}_\d{2}-\d{2}\.log$'
                (Get-Content -LiteralPath $path -Raw) | Should -Match 'nicht gestartet: Die UAC-Abfrage wurde abgebrochen\. \(Exit-Code 99\)'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Write-MaintenanceStartFailureLog laesst vorhandene Logs unveraendert' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_start_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $oldLog = Join-Path $root 'WinMaintenance_2000-01-01_00-00.log'
            $oldZip = Join-Path $root 'WinMaintenance_2000-01-01_00-00.zip'
            Set-Content -LiteralPath $oldLog -Value '=== frueherer Lauf ===' -Encoding UTF8
            Set-Content -LiteralPath $oldZip -Value 'zip' -Encoding Ascii

            try {
                $path = Write-MaintenanceStartFailureLog -Reason 'Die Erhoehung ist fehlgeschlagen.' -Directory $root

                $path | Should -Not -Be $oldLog
                (Test-Path -LiteralPath $oldLog) | Should -Be $true
                (Test-Path -LiteralPath $oldZip) | Should -Be $true
                (Get-Content -LiteralPath $oldLog -Raw) | Should -Match 'frueherer Lauf'
                (Get-Content -LiteralPath $path -Raw) | Should -Match 'nicht gestartet: Die Erhoehung ist fehlgeschlagen\.'
                (Get-Content -LiteralPath $path -Raw) | Should -Not -Match 'frueherer Lauf'
                (@(Get-ChildItem -LiteralPath $root -Filter 'WinMaintenance_*a.log' -File).Count) | Should -Be 0
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ConvertFrom-EscapedUnicodeText loest \uXXXX auf und laesst anderen Text stehen' {
            $decoded = ConvertFrom-EscapedUnicodeText -Text 'x \u2514\u2500 y'

            ([int]$decoded[2]) | Should -Be 9492
            ([int]$decoded[3]) | Should -Be 9472
            (ConvertFrom-EscapedUnicodeText -Text 'C:\Users\test\unzip') | Should -Be 'C:\Users\test\unzip'
            (ConvertFrom-EscapedUnicodeText -Text '') | Should -Be ''
            (ConvertFrom-EscapedUnicodeText -Text $null) | Should -BeNullOrEmpty
        }

        It 'ConvertTo-MaintenanceLogText liefert fuer leere stderr-Records keinen Typnamen' {
            $emptyException = New-Object System.Management.Automation.RemoteException -ArgumentList @('')
            $blankRecord = New-Object System.Management.Automation.ErrorRecord -ArgumentList @(
                $emptyException,
                'NativeCommandErrorMessage',
                [System.Management.Automation.ErrorCategory]::NotSpecified,
                $null
            )
            (ConvertTo-MaintenanceLogText -InputObject $blankRecord) | Should -Be ''

            $filledException = New-Object System.Management.Automation.RemoteException -ArgumentList @('RattlerUnsatisfiableError: kein git')
            $filledRecord = New-Object System.Management.Automation.ErrorRecord -ArgumentList @(
                $filledException,
                'NativeCommandErrorMessage',
                [System.Management.Automation.ErrorCategory]::NotSpecified,
                'RattlerUnsatisfiableError: kein git'
            )
            (ConvertTo-MaintenanceLogText -InputObject $filledRecord) | Should -Be 'RattlerUnsatisfiableError: kein git'

            (ConvertTo-MaintenanceLogText -InputObject 'x \u2514 y') | Should -Match ([string][char]0x2514)
            (ConvertTo-MaintenanceLogText -InputObject $null) | Should -Be ''
        }

        It 'Get-NativeCommandOutput meldet leere stderr-Zeilen ohne Typnamen' {
            $lines = @(Get-NativeCommandOutput -FilePath 'cmd.exe' -ArgumentList @('/c', 'echo normal& echo. 1>&2& echo fehlertext 1>&2'))

            ($lines -join '|') | Should -Not -Match 'RemoteException'
            ($lines -join '|') | Should -Match 'fehlertext'
        }

        It 'Add-MaintenanceStepCompletionMarker und Test-MaintenanceStepCompletionMarker arbeiten zusammen' {
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_marker_' + [guid]::NewGuid().ToString('N') + '.txt')

            try {
                (Test-MaintenanceStepCompletionMarker -Path $path -Name 'SFC') | Should -Be $false

                Add-MaintenanceStepCompletionMarker -Path $path -Name 'SFC'
                Add-MaintenanceStepCompletionMarker -Path $path -Name 'Spiele aktualisieren'
                Add-MaintenanceStepCompletionMarker -Path $path -Name 'Defragmentierung' -SkipActive

                (Test-MaintenanceStepCompletionMarker -Path $path -Name 'SFC') | Should -Be $true
                (Test-MaintenanceStepCompletionMarker -Path $path -Name 'Spiele aktualisieren') | Should -Be $true
                (Test-MaintenanceStepCompletionMarker -Path $path -Name 'DISM') | Should -Be $false
                # Ueberspringen/Abbruch beim Abschluss: kein regulaerer Abschluss.
                (Test-MaintenanceStepCompletionMarker -Path $path -Name 'Defragmentierung') | Should -Be $false
                (Get-Content -LiteralPath $path -Raw) | Should -Match 'Spiele aktualisieren'
                (Get-Content -LiteralPath $path -Raw) | Should -Match 'Defragmentierung\s+skip'
            }
            finally {
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }

            # Ohne Markerdatei bleibt beides wirkungslos.
            Add-MaintenanceStepCompletionMarker -Path '' -Name 'SFC'
            (Test-MaintenanceStepCompletionMarker -Path '' -Name 'SFC') | Should -Be $false
        }

        It 'vermerkt eine Teilueberspringung mit Grund und liefert ihn zurueck' {
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_marker_' + [guid]::NewGuid().ToString('N') + '.txt')

            try {
                Add-MaintenanceStepCompletionMarker -Path $path -Name 'Windows Update' -Partial -Reason "Windows-Updates uebersprungen: PSWindowsUpdate fehlt`r`n"
                Add-MaintenanceStepCompletionMarker -Path $path -Name 'Windows Update' -Partial -Reason 'Zweiter Grund'

                (Test-MaintenanceStepCompletionMarker -Path $path -Name 'Windows Update') | Should -Be $false
                (Get-MaintenanceStepPartialSkip -Path $path -Name 'Windows Update') | Should -Be 'Zweiter Grund'
                (Get-MaintenanceStepPartialSkip -Path $path -Name 'SFC') | Should -Be ''
                $content = Get-Content -LiteralPath $path -Raw
                $content | Should -Match "Windows Update`tpartial`tWindows-Updates uebersprungen: PSWindowsUpdate fehlt"
                @(Get-Content -LiteralPath $path).Count | Should -Be 2
            }
            finally {
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }

            (Get-MaintenanceStepPartialSkip -Path '' -Name 'Windows Update') | Should -Be ''
        }

        It 'Complete-MaintenanceStep vermerkt den Abschluss in der Markerdatei' {
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_marker_' + [guid]::NewGuid().ToString('N') + '.txt')
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $previous = $env:WINMAINTENANCE_STEP_DONE_MARKER
            Mock Write-EventLog { }
            $env:WINMAINTENANCE_STEP_DONE_MARKER = $path
            $script:MaintenanceLogFile = $logFile

            try {
                $stopwatch = Start-MaintenanceStep -StepId 2 -Name 'SFC'
                Complete-MaintenanceStep -StepId 2 -Name 'SFC' -Stopwatch $stopwatch

                (Test-MaintenanceStepCompletionMarker -Path $path -Name 'SFC') | Should -Be $true
            }
            finally {
                if ($null -eq $previous) { Remove-Item Env:\WINMAINTENANCE_STEP_DONE_MARKER -ErrorAction SilentlyContinue }
                else { $env:WINMAINTENANCE_STEP_DONE_MARKER = $previous }
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Save-MaintenanceDiagnosticCapture kopiert Kindprotokolle in den Aufnahmeordner' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_capture_' + [guid]::NewGuid().ToString('N'))
            $source = Join-Path $work 'quelle'
            $target = Join-Path $work 'aufnahme'
            New-Item -ItemType Directory -Path $source -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $source 'output.log') -Value 'kind-ausgabe' -Encoding UTF8

            try {
                Save-MaintenanceDiagnosticCapture -SourcePath $source -TargetRoot $target -Label 'benutzerkontext'

                $folders = @(Get-ChildItem -LiteralPath $target -Directory)
                $folders.Count | Should -Be 1
                (Get-Content -LiteralPath (Join-Path $folders[0].FullName 'output.log') -Raw).Trim() | Should -Be 'kind-ausgabe'

                # Ohne Aufnahmeordner passiert nichts.
                Save-MaintenanceDiagnosticCapture -SourcePath $source -TargetRoot ''
                (Test-Path -LiteralPath $target) | Should -Be $true
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

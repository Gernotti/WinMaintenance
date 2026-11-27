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

        It 'Get-MaintenanceLogArchivePath liefert a, b und aa als naechsten freien Suffix' {
            $archiveDir = Join-Path ([IO.Path]::GetTempPath()) ('wmarc_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $archiveDir | Out-Null

            try {
                $basePath = Join-Path $archiveDir 'WinMaintenance_2026-10-26.log'

                (Get-MaintenanceLogArchivePath -LogPath $basePath) |
                    Should -Be (Join-Path $archiveDir 'WinMaintenance_2026-10-26a.log')

                Set-Content -LiteralPath (Join-Path $archiveDir 'WinMaintenance_2026-10-26a.log') -Value 'belegt' -Encoding Ascii
                (Get-MaintenanceLogArchivePath -LogPath $basePath) |
                    Should -Be (Join-Path $archiveDir 'WinMaintenance_2026-10-26b.log')

                foreach ($letter in [char[]]'abcdefghijklmnopqrstuvwxyz') {
                    $occupied = Join-Path $archiveDir ("WinMaintenance_2026-10-26{0}.log" -f $letter)
                    if (-not (Test-Path -LiteralPath $occupied)) {
                        Set-Content -LiteralPath $occupied -Value 'belegt' -Encoding Ascii
                    }
                }

                (Get-MaintenanceLogArchivePath -LogPath $basePath) |
                    Should -Be (Join-Path $archiveDir 'WinMaintenance_2026-10-26aa.log')

                # Andere Tagesdateien belegen keinen Suffix der aktuellen Datei.
                (Get-MaintenanceLogArchivePath -LogPath (Join-Path $archiveDir 'WinMaintenance_2026-10-27.log')) |
                    Should -Be (Join-Path $archiveDir 'WinMaintenance_2026-10-27a.log')
            }
            finally {
                Remove-Item -LiteralPath $archiveDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Get-MaintenanceLogArchivePath meidet auch belegte Begleit-ZIPs' {
            $archiveDir = Join-Path ([IO.Path]::GetTempPath()) ('wmarc_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $archiveDir | Out-Null

            try {
                $basePath = Join-Path $archiveDir 'WinMaintenance_2026-11-17.log'

                # Ohne Begleitendung ist 'a.log' frei, obwohl 'a.zip' belegt ist.
                Set-Content -LiteralPath (Join-Path $archiveDir 'WinMaintenance_2026-11-17a.zip') -Value 'zip' -Encoding Ascii
                (Get-MaintenanceLogArchivePath -LogPath $basePath) |
                    Should -Be (Join-Path $archiveDir 'WinMaintenance_2026-11-17a.log')

                # Mit Begleitendung muss das Paar a.log/a.zip frei sein.
                (Get-MaintenanceLogArchivePath -LogPath $basePath -CompanionExtension '.zip') |
                    Should -Be (Join-Path $archiveDir 'WinMaintenance_2026-11-17b.log')

                # Belegt auch b.zip, wandert die Paarung weiter.
                Set-Content -LiteralPath (Join-Path $archiveDir 'WinMaintenance_2026-11-17b.zip') -Value 'zip' -Encoding Ascii
                (Get-MaintenanceLogArchivePath -LogPath $basePath -CompanionExtension '.zip') |
                    Should -Be (Join-Path $archiveDir 'WinMaintenance_2026-11-17c.log')
            }
            finally {
                Remove-Item -LiteralPath $archiveDir -Recurse -Force -ErrorAction SilentlyContinue
            }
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

        It 'Write-MaintenanceStartFailureLog nutzt die freie Tageslogdatei' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_start_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null

            try {
                $path = Write-MaintenanceStartFailureLog -Reason 'Die UAC-Abfrage wurde abgebrochen.' -Directory $root

                [IO.Path]::GetDirectoryName($path) | Should -Be $root
                [IO.Path]::GetFileName($path) | Should -Match '^WinMaintenance_\d{4}-\d{2}-\d{2}\.log$'
                (Get-Content -LiteralPath $path -Raw) | Should -Match 'nicht gestartet: Die UAC-Abfrage wurde abgebrochen\. \(Exit-Code 99\)'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Write-MaintenanceStartFailureLog archiviert ein vorhandenes Tageslog nach dem ueblichen Schema' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_start_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            $dateSuffix = Get-Date -Format 'yyyy-MM-dd'
            $daily = Join-Path $root ("WinMaintenance_{0}.log" -f $dateSuffix)
            $dailyZip = Join-Path $root ("WinMaintenance_{0}.zip" -f $dateSuffix)
            Set-Content -LiteralPath $daily -Value '=== abgeschlossener Lauf ===' -Encoding UTF8
            Set-Content -LiteralPath $dailyZip -Value 'zip' -Encoding Ascii

            try {
                $path = Write-MaintenanceStartFailureLog -Reason 'Die Erhoehung ist fehlgeschlagen.' -Directory $root

                $path | Should -Be $daily
                $archiveLog = Join-Path $root ("WinMaintenance_{0}a.log" -f $dateSuffix)
                $archiveZip = Join-Path $root ("WinMaintenance_{0}a.zip" -f $dateSuffix)
                (Test-Path -LiteralPath $archiveLog) | Should -Be $true
                (Test-Path -LiteralPath $archiveZip) | Should -Be $true
                (Test-Path -LiteralPath $dailyZip) | Should -Be $false
                (Get-Content -LiteralPath $archiveLog -Raw) | Should -Match 'abgeschlossener Lauf'
                (Get-Content -LiteralPath $daily -Raw) | Should -Match 'nicht gestartet: Die Erhoehung ist fehlgeschlagen\.'
                (Get-Content -LiteralPath $daily -Raw) | Should -Not -Match 'abgeschlossener Lauf'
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

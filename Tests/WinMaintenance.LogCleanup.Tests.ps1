# Pester-Tests fuer Remove-MaintenanceLogArchive (Unteroption der
# Datentraegerbereinigung).
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Geprueft wird: alte LOG-, ZIP- und Aufzeichnungsdateien werden geloescht, die
# Logdatei des laufenden Laufs und ihre Begleit-ZIP bleiben erhalten. Eine noch
# geoeffnete Aufzeichnung (laufender Lauf) zaehlt als uebersprungen statt als
# Fehler. Fremde Dateien, Unterordner und nicht passende Namen bleiben
# unberuehrt.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

Describe 'Remove-MaintenanceLogArchive' {

    InModuleScope WinMaintenance {

        BeforeEach {
            $script:logDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_logcleanup_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $script:logDir -Force | Out-Null
            $script:keepLog = Join-Path $script:logDir 'WinMaintenance_2026-11-22.log'
            $script:keepZip = Join-Path $script:logDir 'WinMaintenance_2026-11-22.zip'
            Set-Content -LiteralPath $script:keepLog -Value ('x' * 200) -Encoding Ascii
            Set-Content -LiteralPath $script:keepZip -Value ('z' * 100) -Encoding Ascii
        }

        AfterEach {
            Remove-Item -LiteralPath $script:logDir -Recurse -Force -ErrorAction SilentlyContinue
        }

        It 'loescht alte LOG- und ZIP-Dateien und behaelt den laufenden Lauf' {
            $oldLog = Join-Path $script:logDir 'WinMaintenance_2026-11-21.log'
            $oldArchive = Join-Path $script:logDir 'WinMaintenance_2026-11-21a.log'
            $oldZip = Join-Path $script:logDir 'WinMaintenance_2026-11-21b.zip'
            $legacyStartFailure = Join-Path $script:logDir 'WinMaintenance_2026-11-21_090000_Startfehler.log'
            foreach ($path in @($oldLog, $oldArchive, $legacyStartFailure)) {
                Set-Content -LiteralPath $path -Value ('x' * 500) -Encoding Ascii
            }
            Set-Content -LiteralPath $oldZip -Value ('z' * 500) -Encoding Ascii

            $result = Remove-MaintenanceLogArchive -Directory $script:logDir -KeepPath $script:keepLog

            (Test-Path -LiteralPath $script:keepLog) | Should -Be $true
            (Test-Path -LiteralPath $script:keepZip) | Should -Be $true
            (Test-Path -LiteralPath $oldLog) | Should -Be $false
            (Test-Path -LiteralPath $oldArchive) | Should -Be $false
            (Test-Path -LiteralPath $oldZip) | Should -Be $false
            (Test-Path -LiteralPath $legacyStartFailure) | Should -Be $false

            $result.RemovedLog | Should -Be 3
            $result.RemovedZip | Should -Be 1
            $result.Failed | Should -Be 0
            ($result.FreedBytes -ge 1500) | Should -Be $true
            ($result.FreedMegabytes -ge 0) | Should -Be $true
        }

        It 'laesst fremde Dateien und Unterordner unberuehrt' {
            $foreign = Join-Path $script:logDir 'notes.txt'
            $otherLog = Join-Path $script:logDir 'Andere_Anwendung.log'
            $subDir = Join-Path $script:logDir 'WinMaintenance_Unterordner'
            New-Item -ItemType Directory -Path $subDir -Force | Out-Null
            $nested = Join-Path $subDir 'WinMaintenance_2026-11-20.log'
            Set-Content -LiteralPath $foreign -Value 'fremd' -Encoding Ascii
            Set-Content -LiteralPath $otherLog -Value 'fremd' -Encoding Ascii
            Set-Content -LiteralPath $nested -Value 'verschachtelt' -Encoding Ascii
            $oldLog = Join-Path $script:logDir 'WinMaintenance_2026-11-21.log'
            Set-Content -LiteralPath $oldLog -Value 'alt' -Encoding Ascii

            $result = Remove-MaintenanceLogArchive -Directory $script:logDir -KeepPath $script:keepLog

            (Test-Path -LiteralPath $foreign) | Should -Be $true
            (Test-Path -LiteralPath $otherLog) | Should -Be $true
            (Test-Path -LiteralPath $nested) | Should -Be $true
            (Test-Path -LiteralPath $oldLog) | Should -Be $false
            $result.RemovedLog | Should -Be 1
            $result.RemovedZip | Should -Be 0
        }

        It 'meldet im leeren Verzeichnis Nullen ohne Fehler' {
            $emptyDir = Join-Path $script:logDir 'leer'
            New-Item -ItemType Directory -Path $emptyDir -Force | Out-Null

            $result = Remove-MaintenanceLogArchive -Directory $emptyDir -KeepPath $script:keepLog

            $result.RemovedLog | Should -Be 0
            $result.RemovedZip | Should -Be 0
            $result.Failed | Should -Be 0
            $result.FreedMegabytes | Should -Be 0
        }

        It 'loescht alte Aufzeichnungen und laesst die laufende Aufzeichnung stehen' {
            $stamp = '2026-11-21_10-15'
            $recordingTimeline = Join-Path $script:logDir "WinMaintenance-ConPTY_$stamp.log"
            $recordingRaw = Join-Path $script:logDir "WinMaintenance-ConPTY-RawANSI_$stamp.log"
            $recordingConsole = Join-Path $script:logDir "WinMaintenance-Mitschnitt-Console_$stamp.log"
            $recordingMeta = Join-Path $script:logDir "WinMaintenance-Mitschnitt-Metadaten_$stamp.log"
            $activeRecording = Join-Path $script:logDir 'WinMaintenance-ConPTY_2026-11-22_08-00.log'
            $freshRecording = Join-Path $script:logDir 'WinMaintenance-Mitschnitt-StdOut_frisch.log'
            $foreign = Join-Path $script:logDir 'WinMaintenance-Notiz.log'
            foreach ($path in @($recordingTimeline, $recordingRaw, $recordingConsole, $recordingMeta, $foreign)) {
                Set-Content -LiteralPath $path -Value ('x' * 100) -Encoding Ascii
            }
            foreach ($path in @($recordingTimeline, $recordingRaw, $recordingConsole, $recordingMeta)) {
                [IO.File]::SetLastWriteTime($path, (Get-Date).AddHours(-2))
            }
            Set-Content -LiteralPath $freshRecording -Value 'frisch' -Encoding Ascii

            $stream = [IO.File]::Open($activeRecording, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::Read)
            try {
                $result = Remove-MaintenanceLogArchive -Directory $script:logDir -KeepPath $script:keepLog

                (Test-Path -LiteralPath $recordingTimeline) | Should -Be $false
                (Test-Path -LiteralPath $recordingRaw) | Should -Be $false
                (Test-Path -LiteralPath $recordingConsole) | Should -Be $false
                (Test-Path -LiteralPath $recordingMeta) | Should -Be $false
                (Test-Path -LiteralPath $freshRecording) | Should -Be $true
                (Test-Path -LiteralPath $activeRecording) | Should -Be $true
                (Test-Path -LiteralPath $foreign) | Should -Be $true

                $result.RemovedRecording | Should -Be 4
                $result.RemovedLog | Should -Be 0
                $result.Skipped | Should -Be 2
                $result.Failed | Should -Be 0
            }
            finally {
                $stream.Dispose()
            }
        }

        It 'zaehlt eine gesperrte Datei als uebersprungen und laeuft weiter' {
            $locked = Join-Path $script:logDir 'WinMaintenance_2026-11-20.log'
            Set-Content -LiteralPath $locked -Value 'gesperrt' -Encoding Ascii
            $deletable = Join-Path $script:logDir 'WinMaintenance_2026-11-19.log'
            Set-Content -LiteralPath $deletable -Value 'frei' -Encoding Ascii

            $stream = [IO.File]::Open($locked, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None)
            try {
                $result = Remove-MaintenanceLogArchive -Directory $script:logDir -KeepPath $script:keepLog

                $result.Skipped | Should -Be 1
                $result.Failed | Should -Be 0
                (Test-Path -LiteralPath $locked) | Should -Be $true
                (Test-Path -LiteralPath $deletable) | Should -Be $false
            }
            finally {
                $stream.Dispose()
            }
        }
    }
}

Describe 'Aufruf im Wartungsskript' {

    It 'uebergibt Directory und KeepPath an Remove-MaintenanceLogArchive' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $text = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $text | Should -Match 'Remove-MaintenanceLogArchive -Directory \$directory -KeepPath \$logPath'
    }
}
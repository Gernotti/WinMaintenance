# Pester-Tests fuer die Fortschrittsanzeige (zwei Balken).
# Geschrieben fuer Pester 6 (kein BeforeEach innerhalb von InModuleScope).
#
# 'Write-Progress' wird gemockt; es wird nichts angezeigt.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {
    $script:repoRoot = Split-Path -Parent $PSScriptRoot

}

Describe 'Write-MaintenanceProgress (zwei Balken)' {

    InModuleScope WinMaintenance {

        It 'tut nichts, solange kein Fortschrittszustand gesetzt ist' {
            Mock Write-Progress { }
            $script:ProgressState = $null

            Write-MaintenanceProgress -StepName 'Test' -ExpectedSeconds 60 -StepIndex 1

            Should -Invoke Write-Progress -Times 0 -Exactly
        }

        It 'tut nichts, wenn die Anzeige deaktiviert ist' {
            Mock Write-Progress { }
            $script:ProgressState = [pscustomobject]@{
                Enabled = $false
                TotalExpectedSeconds = 600
                CompletedSeconds = 0
                CurrentExpectedSeconds = 0
                StepStart = $null
                StepPercent = -1
                StepName = ''
                StepIndex = 0
                StepCount = 3
            }

            Write-MaintenanceProgress -StepName 'Test' -ExpectedSeconds 60 -StepIndex 1

            Should -Invoke Write-Progress -Times 0 -Exactly
            $script:ProgressState = $null
        }

        It 'zeigt Gesamt- und Schrittbalken mit gemeldetem Prozentwert' {
            Mock Write-Progress { }
            $script:ProgressState = [pscustomobject]@{
                Enabled = $true
                TotalExpectedSeconds = 600
                CompletedSeconds = 0
                CurrentExpectedSeconds = 0
                StepStart = $null
                StepPercent = -1
                StepName = ''
                StepIndex = 0
                StepCount = 3
            }

            Write-MaintenanceProgress -StepName 'SFC' -ExpectedSeconds 300 -StepIndex 1
            Write-MaintenanceProgress -StepPercent 42

            Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter { $Id -eq 1 -and $PercentComplete -eq 21 }
            Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter { $Id -eq 2 -and $PercentComplete -eq 42 }
            $script:ProgressState = $null
        }

        It 'behaelt den hoechsten gemeldeten Prozentwert' {
            Mock Write-Progress { }
            $script:ProgressState = [pscustomobject]@{
                Enabled = $true
                TotalExpectedSeconds = 600
                CompletedSeconds = 0
                CurrentExpectedSeconds = 0
                StepStart = $null
                StepPercent = -1
                StepName = ''
                StepIndex = 0
                StepCount = 3
            }

            Write-MaintenanceProgress -StepName 'SFC' -ExpectedSeconds 300 -StepIndex 1
            Write-MaintenanceProgress -StepPercent 40
            Write-MaintenanceProgress -StepPercent 20

            Should -Invoke Write-Progress -Times 0 -Exactly -ParameterFilter { $Id -eq 2 -and $PercentComplete -eq 20 }
            $script:ProgressState = $null
        }

        It 'schliesst den Schrittbalken ab und zaehlt die tatsaechliche Dauer' {
            Mock Write-Progress { }
            $script:ProgressState = [pscustomobject]@{
                Enabled = $true
                TotalExpectedSeconds = 600
                CompletedSeconds = 0
                CurrentExpectedSeconds = 0
                StepStart = $null
                StepPercent = -1
                StepName = ''
                StepIndex = 0
                StepCount = 3
            }

            Write-MaintenanceProgress -StepName 'SFC' -ExpectedSeconds 300 -StepIndex 1
            $script:ProgressState.StepStart = [datetime]::UtcNow.AddSeconds(-12)
            Write-MaintenanceProgress -CompleteStep

            $script:ProgressState.CompletedSeconds | Should -BeGreaterOrEqual 11
            ($script:ProgressState.CompletedStepNames -contains 'SFC') | Should -Be $true
            Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter { $Id -eq 2 -and $Completed -eq $true }
            $script:ProgressState = $null
        }

        It 'bewegt den Balken bei unbekanntem Verlauf mit der Zeitkurve' {
            Mock Write-Progress { }
            $script:ProgressState = [pscustomobject]@{
                Enabled = $true
                TotalExpectedSeconds = 300
                CompletedSeconds = 0
                CurrentExpectedSeconds = 0
                StepStart = $null
                StepPercent = -1
                StepName = ''
                StepIndex = 0
                StepCount = 1
                StepSubSteps = $null
                StepCompletedShare = 0.0
                StepLogOffset = 0L
                StepPartialLine = ''
                CompletedSubSteps = @{}
                CompletedStepNames = @()
                StepExpectedSeconds = @{ 'SFC' = 300.0 }
                ActiveStepNames = @('SFC')
                OverallPercent = 0
            }

            Write-MaintenanceProgress -StepName 'SFC' -ExpectedSeconds 300 -StepIndex 1
            $script:ProgressState.StepStart = [datetime]::UtcNow.AddSeconds(-150)
            Write-MaintenanceProgress

            # 50 % der erwarteten Dauer ergeben rund 46 % (1 - exp(-0,625)).
            Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter { $Id -eq 2 -and $PercentComplete -ge 40 -and $PercentComplete -le 50 }
            Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter { $Id -eq 1 -and $PercentComplete -ge 40 -and $PercentComplete -le 50 }
            $script:ProgressState = $null
        }

        It 'hebt den Balken auf den Zeitanteil abgeschlossener Unterabschnitte' {
            Mock Write-Progress { }
            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wm-progress-test-' + [guid]::NewGuid().ToString('N') + '.log')
            $originalLogPath = $script:MaintenanceLogFile
            try {
                [IO.File]::WriteAllText($logPath, "start`r`n", (New-Object Text.UTF8Encoding $true))
                $script:MaintenanceLogFile = $logPath
                $script:ProgressState = [pscustomobject]@{
                    Enabled = $true
                    TotalExpectedSeconds = 600
                    CompletedSeconds = 0
                    CurrentExpectedSeconds = 0
                    StepStart = $null
                    StepPercent = -1
                    StepName = ''
                    StepIndex = 0
                    StepCount = 1
                    StepSubSteps = $null
                    StepCompletedShare = 0.0
                    StepLogOffset = 0L
                    StepPartialLine = ''
                    CompletedSubSteps = @{}
                    CompletedStepNames = @()
                    StepExpectedSeconds = @{ 'Spiele aktualisieren' = 600.0 }
                    ActiveStepNames = @('Spiele aktualisieren')
                    OverallPercent = 0
                }
                $subSteps = @{
                    'Steam' = 0.5
                    'Ubisoft Connect' = 0.333
                    'Epic Games Launcher' = 0.167
                }

                Write-MaintenanceProgress -StepName 'Spiele aktualisieren' -ExpectedSeconds 600 -StepIndex 1 -SubSteps $subSteps
                [IO.File]::AppendAllText($logPath, "=== Steam erledigt nach 00:05:00.0 | 2026-12-01 12:00:00 ===`r`n", (New-Object Text.UTF8Encoding $false))
                Write-MaintenanceProgress

                Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter { $Id -eq 2 -and $PercentComplete -ge 50 }
                Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter { $Id -eq 1 -and $PercentComplete -ge 50 }

                [IO.File]::AppendAllText($logPath, "=== Ubisoft Connect erledigt nach 00:03:20.0 | 2026-12-01 12:03:20 ===`r`n", (New-Object Text.UTF8Encoding $false))
                Write-MaintenanceProgress

                Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter { $Id -eq 2 -and $PercentComplete -ge 80 }
            }
            finally {
                $script:MaintenanceLogFile = $originalLogPath
                Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
                $script:ProgressState = $null
            }
        }

        It 'zaehlt uebersprungene und gescheiterte Unterpunkte mit Dauer' {
            Mock Write-Progress { }
            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wm-progress-status-' + [guid]::NewGuid().ToString('N') + '.log')
            $originalLogPath = $script:MaintenanceLogFile
            try {
                [IO.File]::WriteAllText($logPath, "start`r`n", (New-Object Text.UTF8Encoding $true))
                $script:MaintenanceLogFile = $logPath
                $script:ProgressState = [pscustomobject]@{
                    Enabled = $true
                    TotalExpectedSeconds = 600
                    CompletedSeconds = 0
                    CurrentExpectedSeconds = 0
                    StepStart = $null
                    StepPercent = -1
                    StepName = ''
                    StepIndex = 0
                    StepCount = 1
                    StepSubSteps = $null
                    StepCompletedShare = 0.0
                    StepLogOffset = 0L
                    StepPartialLine = ''
                    CompletedSubSteps = @{}
                    CompletedStepNames = @()
                    StepExpectedSeconds = @{ 'Bloatware deinstallieren' = 600.0 }
                    ActiveStepNames = @('Bloatware deinstallieren')
                    OverallPercent = 0
                }
                $subSteps = [ordered]@{
                    'NVIDIA App' = 0.5
                    'WordPad' = 0.5
                }

                Write-MaintenanceProgress -StepName 'Bloatware deinstallieren' -ExpectedSeconds 600 -StepIndex 7 -SubSteps $subSteps
                [IO.File]::AppendAllText($logPath, "=== NVIDIA App uebersprungen nach 00:00:00.9 | 2026-12-12 12:00:00 ===`r`n", (New-Object Text.UTF8Encoding $false))
                [IO.File]::AppendAllText($logPath, "=== WordPad gescheitert nach 00:00:02.0 | 2026-12-12 12:00:03 ===`r`n", (New-Object Text.UTF8Encoding $false))
                Write-MaintenanceProgress

                $script:ProgressState.CompletedSubSteps.ContainsKey('NVIDIA App') | Should -Be $true
                $script:ProgressState.CompletedSubSteps.ContainsKey('WordPad') | Should -Be $true
                $script:ProgressState.StepCompletedShare | Should -BeGreaterOrEqual 0.99
            }
            finally {
                $script:MaintenanceLogFile = $originalLogPath
                Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
                $script:ProgressState = $null
            }
        }

        It 'beendet offene Unterpunkte beim Abschluss des Hauptschritts' {
            Mock Write-Progress { }
            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wm-progress-mainend-' + [guid]::NewGuid().ToString('N') + '.log')
            $originalLogPath = $script:MaintenanceLogFile
            try {
                [IO.File]::WriteAllText($logPath, "start`r`n", (New-Object Text.UTF8Encoding $true))
                $script:MaintenanceLogFile = $logPath
                $script:ProgressState = [pscustomobject]@{
                    Enabled = $true
                    TotalExpectedSeconds = 600
                    CompletedSeconds = 0
                    CurrentExpectedSeconds = 0
                    StepStart = $null
                    StepPercent = -1
                    StepName = ''
                    StepIndex = 0
                    StepCount = 1
                    StepSubSteps = $null
                    StepCompletedShare = 0.0
                    StepLogOffset = 0L
                    StepPartialLine = ''
                    CompletedSubSteps = @{}
                    CompletedStepNames = @()
                    StepExpectedSeconds = @{ 'Datentraegerbereinigung' = 600.0 }
                    ActiveStepNames = @('Datentraegerbereinigung')
                    OverallPercent = 0
                }
                $subSteps = [ordered]@{
                    'Temporaere Verzeichnisse leeren' = 0.33
                    'Papierkorb' = 0.33
                    'cleanmgr' = 0.34
                }

                Write-MaintenanceProgress -StepName 'Datentraegerbereinigung' -ExpectedSeconds 600 -StepIndex 1 -SubSteps $subSteps
                [IO.File]::AppendAllText($logPath, "=== Datentraegerbereinigung erledigt nach 00:00:05.0 | 2026-12-12 12:00:05 ===`r`n", (New-Object Text.UTF8Encoding $false))
                Write-MaintenanceProgress

                foreach ($name in @('Temporaere Verzeichnisse leeren', 'Papierkorb', 'cleanmgr')) {
                    $script:ProgressState.CompletedSubSteps.ContainsKey($name) | Should -Be $true
                }
            }
            finally {
                $script:MaintenanceLogFile = $originalLogPath
                Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
                $script:ProgressState = $null
            }
        }


        It 'beschriftet beide Balken einheitlich und rechtsbuendig' {
            Mock Write-Progress { }
            $script:ProgressState = [pscustomobject]@{
                Enabled = $true
                TotalExpectedSeconds = 600
                CompletedSeconds = 0
                CurrentExpectedSeconds = 0
                StepStart = $null
                StepPercent = -1
                StepName = ''
                StepIndex = 0
                StepCount = 19
            }

            Write-MaintenanceProgress -StepName 'Bloatware deinstallieren' -ExpectedSeconds 600 -StepIndex 6
            Write-MaintenanceProgress -StepPercent 13

            Should -Invoke Write-Progress -Times 2 -Exactly -ParameterFilter {
                $Id -eq 1 -and
                $Activity -like 'Windows-Wartung*' -and
                $Status -match 'ca\. \d+%  \|  Schritt 6/19: ' -and
                $Status -match 'Bloatware deinstallieren\s*$'
            }
            Should -Invoke Write-Progress -Times 2 -Exactly -ParameterFilter {
                $Id -eq 2 -and
                $Activity -like 'Hauptschritt #6*' -and
                $Status -match '\d+%' -and
                $null -eq $ParentId
            }
            $script:ProgressState = $null
        }

        It 'nennt den aktuellen Unterpunkt im zweiten Balken' {
            Mock Write-Progress { }
            $originalLogPath = $script:MaintenanceLogFile
            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wm-progress-missing-' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $script:ProgressState = [pscustomobject]@{
                    Enabled = $true
                    TotalExpectedSeconds = 600
                    CompletedSeconds = 0
                    CurrentExpectedSeconds = 0
                    StepStart = $null
                    StepPercent = -1
                    StepName = ''
                    StepIndex = 0
                    StepCount = 19
                    StepSubSteps = [ordered]@{
                        'Steam' = 0.5
                        'Ubisoft Connect' = 0.3
                        'Epic Games Launcher' = 0.2
                    }
                    CompletedSubSteps = @{ 'Steam' = $true }
                    StepCompletedShare = 0.5
                }
                $subSteps = [ordered]@{
                    'Steam' = 0.5
                    'Ubisoft Connect' = 0.3
                    'Epic Games Launcher' = 0.2
                }

                Write-MaintenanceProgress -StepName 'Spiele aktualisieren' -ExpectedSeconds 600 -StepIndex 12 -SubSteps $subSteps
                $script:ProgressState.CompletedSubSteps['Steam'] = $true
                $script:ProgressState.StepCompletedShare = 0.5
                Write-MaintenanceProgress

                Should -Invoke Write-Progress -Times 1 -Exactly -ParameterFilter {
                    $Id -eq 2 -and
                    $Activity -like 'Hauptschritt #12*' -and
                    $Status -match 'Unterpunkt 2/3: ' -and
                    $Status -match 'Ubisoft Connect\s*$'
                }
            }
            finally {
                $script:MaintenanceLogFile = $originalLogPath
                $script:ProgressState = $null
            }
        }
    }
}

Describe 'Format-MaintenanceProgressStatus' {

    InModuleScope WinMaintenance {

        It 'richtet die Beschreibung rechtsbuendig aus' {
            $text = Format-MaintenanceProgressStatus -Label ' ca. 31%  |  Schritt 6/19: ' -Description 'Bloatware deinstallieren ' -Width 60

            $text.Length | Should -Be 60
            $text.StartsWith(' ca. 31%  |  Schritt 6/19: ') | Should -Be $true
            $text.EndsWith('Bloatware deinstallieren ') | Should -Be $true
        }

        It 'kuerzt eine zu lange Beschreibung mit Auslassungspunkten' {
            $text = Format-MaintenanceProgressStatus -Label 'X' -Description ('A' * 100) -Width 20

            $text.Length | Should -Be 20
            $text.EndsWith('...') | Should -Be $true
        }

        It 'laesst den Text ohne Breitenvorgabe unveraendert' {
            Format-MaintenanceProgressStatus -Label 'A' -Description 'B' -Width 0 | Should -Be 'AB'
        }
    }
}

Describe 'Get-MaintenanceMedian' {

    InModuleScope WinMaintenance {

        It 'bildet den Median ungerader und gerader Folgen' {
            Get-MaintenanceMedian -Values @(100, 120, 110) | Should -Be 110
            Get-MaintenanceMedian -Values @(100, 120) | Should -Be 110
        }

        It 'begrenzt auf das rollierende Fenster (erste Werte sind die neuesten)' {
            Get-MaintenanceMedian -Values @(10, 20, 30, 40) -MaxSamples 2 | Should -Be 15
        }

        It 'ignoriert leere und ungueltige Folgen' {
            Get-MaintenanceMedian -Values @(0, -5) | Should -Be 0
            Get-MaintenanceMedian -Values @() | Should -Be 0
        }
    }
}

Describe 'Get-MaintenanceProgressTiming' {

    BeforeAll {
        $script:timingLogDir = Join-Path $TestDrive 'timing-logs'
        New-Item -ItemType Directory -Path $script:timingLogDir -Force | Out-Null

        $script:timingLogNew = @"
=== SFC | 2026-11-30 10:00:00 ===
=== SFC erledigt nach 00:01:40.0 | 2026-11-30 10:01:40 ===
=== Spiele aktualisieren | 2026-11-30 10:02:00 ===
=== Steam | 2026-11-30 10:02:01 ===
=== Steam erledigt nach 00:05:00.0 | 2026-11-30 10:07:01 ===
=== Ubisoft Connect | 2026-11-30 10:07:02 ===
=== Ubisoft Connect erledigt nach 00:03:20.0 | 2026-11-30 10:10:22 ===
=== Epic Games Launcher | 2026-11-30 10:10:23 ===
=== Epic Games Launcher erledigt nach 00:01:40.0 | 2026-11-30 10:12:03 ===
=== Spiele aktualisieren erledigt nach 00:10:03.0 | 2026-11-30 10:12:03 ===
"@
        $script:timingLogOld = @"
=== SFC | 2026-11-29 10:00:00 ===
=== SFC erledigt nach 00:02:00.0 | 2026-11-29 10:02:00 ===
=== Spiele aktualisieren | 2026-11-29 10:02:00 ===
=== Steam | 2026-11-29 10:02:01 ===
=== Steam erledigt nach 00:05:00.0 | 2026-11-29 10:07:01 ===
=== Ubisoft Connect | 2026-11-29 10:07:02 ===
=== Ubisoft Connect erledigt nach 00:03:20.0 | 2026-11-29 10:10:22 ===
=== Epic Games Launcher | 2026-11-29 10:10:23 ===
=== Epic Games Launcher erledigt nach 00:01:40.0 | 2026-11-29 10:12:03 ===
=== Spiele aktualisieren erledigt nach 00:10:00.0 | 2026-11-29 10:12:00 ===
"@
        $newPath = Join-Path $script:timingLogDir 'WinMaintenance_2026-11-30_10-00.log'
        $oldPath = Join-Path $script:timingLogDir 'WinMaintenance_2026-11-29_10-00.log'
        [IO.File]::WriteAllText($newPath, $script:timingLogNew, (New-Object Text.UTF8Encoding $true))
        [IO.File]::WriteAllText($oldPath, $script:timingLogOld, (New-Object Text.UTF8Encoding $true))
        (Get-Item -LiteralPath $oldPath).LastWriteTime = (Get-Date).AddMinutes(-10)
    }

    It 'bildet den Median der letzten Laeufe und die Zeitanteile der Unterabschnitte' {
        InModuleScope WinMaintenance -Parameters @{ LogDir = $script:timingLogDir } {
            param($LogDir)

            $timing = Get-MaintenanceProgressTiming -LogDirectory $LogDir -StepNames @('SFC', 'Spiele aktualisieren') -MaxLogs 2

            $timing['SFC'].MedianSeconds | Should -Be 110
            $timing['SFC'].SampleCount | Should -Be 2
            $timing['Spiele aktualisieren'].MedianSeconds | Should -Be 601.5
            $timing['Spiele aktualisieren'].SubSteps['Steam'] | Should -Be 0.5
            $timing['Spiele aktualisieren'].SubSteps['Ubisoft Connect'] | Should -BeGreaterThan 0.32
            $timing['Spiele aktualisieren'].SubSteps['Epic Games Launcher'] | Should -BeGreaterThan 0.16
            # Reihenfolge wie im neuesten Log: Steam, Ubisoft, Epic.
            (@($timing['Spiele aktualisieren'].SubSteps.Keys) -join ',') |
                Should -Be 'Steam,Ubisoft Connect,Epic Games Launcher'
        }
    }

    It 'wertet uebersprungene und gescheiterte Abschnitte mit Dauer aus' {
        InModuleScope WinMaintenance {
            $logDir = Join-Path ([IO.Path]::GetTempPath()) ('wm-timing-status-' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $logDir -Force | Out-Null
            $logPath = Join-Path $logDir 'WinMaintenance_2026-12-12_10-00.log'
            try {
                $content = @"
=== Bloatware deinstallieren | 2026-12-12 10:00:00 ===
=== NVIDIA App | 2026-12-12 10:00:00 ===
=== NVIDIA App uebersprungen nach 00:00:00.9 | 2026-12-12 10:00:01 ===
=== WordPad | 2026-12-12 10:00:01 ===
=== WordPad gescheitert nach 00:00:02.0 | 2026-12-12 10:00:03 ===
=== Bloatware deinstallieren erledigt nach 00:00:03.0 | 2026-12-12 10:00:03 ===
"@
                [IO.File]::WriteAllText($logPath, $content, (New-Object Text.UTF8Encoding $true))

                $timing = Get-MaintenanceProgressTiming -LogDirectory $logDir -StepNames @('Bloatware deinstallieren')

                $timing['Bloatware deinstallieren'].MedianSeconds | Should -Be 3
                $timing['Bloatware deinstallieren'].SubSteps['NVIDIA App'] | Should -BeGreaterThan 0
                $timing['Bloatware deinstallieren'].SubSteps['WordPad'] | Should -BeGreaterThan 0
            }
            finally {
                Remove-Item -LiteralPath $logDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }


    It 'liefert Vorgabewerte ohne Logs' {
        InModuleScope WinMaintenance {
            $missing = Join-Path ([IO.Path]::GetTempPath()) ('wm-missing-' + [guid]::NewGuid().ToString('N'))
            $timing = Get-MaintenanceProgressTiming -LogDirectory $missing -StepNames @('SFC')

            $timing['SFC'].MedianSeconds | Should -Be 0
            $timing['SFC'].SampleCount | Should -Be 0
        }
    }
}

Describe 'Fortschrittszaehlung des Gesamtskripts' {

    BeforeAll {
        $script:skript = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw
    }

    It 'zaehlt und gewichtet nur die in der TUI aktiven Schritte' {
        # Frueher: 'Schritt 1/18', auch wenn nur ein Schritt ausgewaehlt war.
        $skript.Contains('$activeStepNames = @()') | Should -Be $true
        $skript.Contains('} $progressEnabled $totalExpectedSeconds $activeStepNames.Count') | Should -Be $true
        $skript.Contains('$stepExpectedMinutes.Count') | Should -Be $false
        $skript | Should -Match '(?s)\$stepExpectedSecondsMap = @\{\}\s+\$totalExpectedSeconds = 0\s+foreach \(\$activeStepName in \$activeStepNames\)'
    }

    It 'uebernimmt den Median aus den Tageslogs und die Unterabschnitte' {
        $skript.Contains('Get-MaintenanceProgressTiming -LogDirectory $Directory -StepNames $Names') | Should -Be $true
        $skript.Contains('$stepExpectedMinutes[$name] = [double]$timingEntry.MedianSeconds / 60') | Should -Be $true
        $skript.Contains('-SubSteps $SubSteps') | Should -Be $true
    }

    It 'haelt die Timeout-Vorgaben von TUI und Skript-Fallback deckungsgleich' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw
        $block = [regex]::Match($scriptText, '(?s)\$script:stepTimeout = @\{(?<body>.*?)\r?\n\}')
        $block.Success | Should -Be $true

        $fallback = @{}
        foreach ($match in [regex]::Matches($block.Groups['body'].Value, "'(?<id>[^']+)'\s*=\s*(?<value>\d+)")) {
            $fallback[$match.Groups['id'].Value] = [int]$match.Groups['value'].Value
        }

        $tuiStatePath = Join-Path $repoRoot 'TUI\TUI.State.ps1'
        $tuiSteps = @(& {
                . $tuiStatePath
                Get-TuiStepDefinition
            })

        $tuiSteps.Count | Should -BeGreaterThan 0
        foreach ($step in $tuiSteps) {
            $fallback.ContainsKey($step.id) | Should -Be $true
            $fallback[$step.id] | Should -Be ([int]$step.timeout)
        }
    }

    It 'uebergibt die Bloatware-Eintraege als Unterpunkte' {
        $skript.Contains('$SubStepNames = @()') | Should -Be $true
        $skript.Contains('-SubStepNames $bloatwareSubSteps') | Should -Be $true
        $skript.Contains('Get-BloatwareDefinition') | Should -Be $true
    }

    It 'fuehrt den Store-Schritt nur bei aktiver TUI-Auswahl aus' {
        $skript.Contains('$storeEnabled = [bool]$script:stepEnabled[''Store'']') | Should -Be $true
        $skript | Should -Match '(?s)if \(\$storeEnabled\) \{\s+Write-Host "`n>>> Starte: Microsoft Store Updates'
        $skript.Contains('Microsoft Store Updates uebersprungen (TUI).') | Should -Be $true
    }
}

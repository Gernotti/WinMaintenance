# Pester-Tests fuer das Ueberspringen (Taste n) im Modul.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

Describe 'Modul: Ueberspringen' {

    InModuleScope WinMaintenance {

        It 'liest die Ueberspringstufe aus der Signaldatei' {
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_skip_' + [guid]::NewGuid().ToString('N') + '.txt')
            try {
                Set-Content -LiteralPath $path -Value '0' -Encoding Ascii
                (Get-MaintenanceSkipStage -SignalPath $path) | Should -Be 0

                Set-Content -LiteralPath $path -Value '1' -Encoding Ascii
                (Get-MaintenanceSkipStage -SignalPath $path) | Should -Be 1

                Set-Content -LiteralPath $path -Value '2' -Encoding Ascii
                (Get-MaintenanceSkipStage -SignalPath $path) | Should -Be 2

                Set-Content -LiteralPath $path -Value '9' -Encoding Ascii
                (Get-MaintenanceSkipStage -SignalPath $path) | Should -Be 2
            }
            finally {
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }
        }

        It 'faellt ohne oder mit ungueltiger Signaldatei auf Stufe 0 zurueck' {
            (Get-MaintenanceSkipStage -SignalPath '') | Should -Be 0
            (Get-MaintenanceSkipStage -SignalPath (Join-Path ([IO.Path]::GetTempPath()) ('fehlt_' + [guid]::NewGuid().ToString('N')))) | Should -Be 0

            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_skip_' + [guid]::NewGuid().ToString('N') + '.txt')
            try {
                Set-Content -LiteralPath $path -Value 'keine Zahl' -Encoding Ascii
                (Get-MaintenanceSkipStage -SignalPath $path) | Should -Be 0
            }
            finally {
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wertet die Ueberspringstufe als Abbruch der restlichen Teilabschnitte' {
            $abortPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_abort_' + [guid]::NewGuid().ToString('N') + '.txt')
            $skipPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_skip_' + [guid]::NewGuid().ToString('N') + '.txt')
            try {
                Set-Content -LiteralPath $abortPath -Value '0' -Encoding Ascii
                Set-Content -LiteralPath $skipPath -Value '0' -Encoding Ascii
                (Test-MaintenanceAbortRequested -AbortSignalPath $abortPath -SkipSignalPath $skipPath) | Should -Be $false

                Set-Content -LiteralPath $skipPath -Value '1' -Encoding Ascii
                (Test-MaintenanceAbortRequested -AbortSignalPath $abortPath -SkipSignalPath $skipPath) | Should -Be $true

                Set-Content -LiteralPath $skipPath -Value '2' -Encoding Ascii
                (Test-MaintenanceAbortRequested -AbortSignalPath $abortPath -SkipSignalPath $skipPath) | Should -Be $true

                # Auch bei hoher MinimumStage bleibt das Ueberspringen gueltig.
                (Test-MaintenanceAbortRequested -MinimumStage 4 -AbortSignalPath $abortPath -SkipSignalPath $skipPath) | Should -Be $true

                # Eine gesetzte Abbruchstufe hat Vorrang vor einem
                # uebriggebliebenen Skip-Signal.
                Set-Content -LiteralPath $abortPath -Value '1' -Encoding Ascii
                (Test-MaintenanceAbortRequested -MinimumStage 2 -AbortSignalPath $abortPath -SkipSignalPath $skipPath) | Should -Be $false
                Set-Content -LiteralPath $abortPath -Value '2' -Encoding Ascii
                (Test-MaintenanceAbortRequested -MinimumStage 2 -AbortSignalPath $abortPath -SkipSignalPath $skipPath) | Should -Be $true
            }
            finally {
                Remove-Item -LiteralPath $abortPath -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $skipPath -Force -ErrorAction SilentlyContinue
            }
        }

        It 'behaelt die Abbruchstufen-Schwelle bei Abbruechen bei' {
            $abortPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_abort_' + [guid]::NewGuid().ToString('N') + '.txt')
            try {
                Set-Content -LiteralPath $abortPath -Value '2' -Encoding Ascii
                (Test-MaintenanceAbortRequested -MinimumStage 2 -AbortSignalPath $abortPath -SkipSignalPath '') | Should -Be $true
                (Test-MaintenanceAbortRequested -MinimumStage 3 -AbortSignalPath $abortPath -SkipSignalPath '') | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $abortPath -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert die Klartextmeldungen des Ueberspringens' {
            (Get-MaintenanceSkipMessage -Stage 1) | Should -Match "Stufe 1 \(1 x 'n'\)"
            (Get-MaintenanceSkipMessage -Stage 2) | Should -Match "Stufe 2 \(2 x 'n'\)"
            (Get-MaintenanceSkipMessage -Stage 0) | Should -BeNullOrEmpty
        }
    }
}

Describe 'Skript: spaetes Ueberspringen und Aufnahmen' {

    It 'verwirft ein Ueberspringen, wenn der Schritt schon abgeschlossen ist' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains('WINMAINTENANCE_STEP_DONE_MARKER') | Should -Be $true
        $scriptText.Contains('WINMAINTENANCE_DIAGNOSTIC_CAPTURE') | Should -Be $true
        $scriptText.Contains('Test-MaintenanceStepCompletionMarker') | Should -Be $true
        $scriptText.Contains('Get-MaintenanceStepPartialSkip') | Should -Be $true
        $scriptText.Contains('($partialMessage)') | Should -Be $true
        $scriptText.Contains('Ueberspringen verworfen') | Should -Be $true
        $scriptText.Contains('hatte sich bereits als erledigt gemeldet') | Should -Be $true
        $scriptText.Contains('-CollectSkipped') | Should -Be $true
        $scriptText.Contains('-AdditionalFiles $captureDirectory') | Should -Be $true
    }

    It 'schreibt im Kindprozess Meldung und Aufrufstelle statt der formatierten Fehleraufzeichnung' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $childText = Get-Content -LiteralPath (Join-Path $repoRoot 'WinMaintenance\Private\Get-MaintenanceChildScriptText.ps1') -Raw
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $childText.Contains('Out-String') | Should -Be $false
        $childText.Contains('ScriptStackTrace') | Should -Be $true
        # Die Schritt- und Store-Kindprozesse nutzen dieselbe kompakte Form.
        ([regex]::Matches($scriptText, 'ScriptStackTrace')).Count | Should -BeGreaterThan 1
        $scriptText.Contains('storeErrorLine') | Should -Be $true
    }
}

Describe 'Skript: Uebersprungene Schritte im Tageslog' {

    It 'schreibt die Skip-Meldung mit Grund in die Logdatei' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $start = $scriptText.IndexOf('function Write-MaintenanceStepSkip')
        $end = $scriptText.IndexOf('if ($restrictedMode)', $start)
        $start | Should -BeGreaterThan -1
        $end | Should -BeGreaterThan $start

        $block = $scriptText.Substring($start, $end - $start)
        $block | Should -Match '\[string\]\$Reason'
        $block | Should -Match 'Write-MaintenanceStepLog -LogPath \$session\.LogPath'
    }

    It 'zaehlt manuell waehrend der Ausfuehrung uebersprungene Hauptschritte in der Zusammenfassung als uebersprungen' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains('$script:executedSteps = 0') | Should -Be $true
        $scriptText.Contains('$script:executedSteps = $script:executedSteps + 1') | Should -Be $true
        $scriptText.Contains('-ExecutedStep $script:executedSteps -SkippedStep `$skippedSteps') | Should -Be $true
        $scriptText.Contains('-ExecutedStep $script:executedSteps -SkippedStep @($script:skippedSteps)') | Should -Be $true

        $start = $scriptText.IndexOf("Write-MaintenanceStepResult -Name `$DisplayName -Status 'uebersprungen' -Reason `$skipMessage")
        $end = $scriptText.IndexOf("Write-StepDiagnostic -StepName `$DisplayName -Status 'uebersprungen'", $start)
        $start | Should -BeGreaterThan -1
        $end | Should -BeGreaterThan $start
        $block = $scriptText.Substring($start, $end - $start)
        $block | Should -Match '\$script:skippedSteps\.Add\(\$DisplayName\)'
        $block | Should -Match '\$script:executedSteps = \[Math\]::Max\(0, \$script:executedSteps - 1\)'
    }
}

Describe 'Modul: De-elevierte Warteschleife' {

    It 'verarbeitet die Taste n und reicht das Ueberspringen weiter' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'WinMaintenance\Private\Invoke-UnelevatedCommand.ps1') -Raw

        $scriptText.Contains("`$abortKey.Key -eq 'N'") | Should -Be $true
        $scriptText.Contains('Get-MaintenanceSkipStage') | Should -Be $true
        $scriptText.Contains('Get-MaintenanceSkipMessage') | Should -Be $true
        $scriptText.Contains('System.OperationCanceledException') | Should -Be $true
        $scriptText.Contains('-EventID 2014') | Should -Be $true
        $scriptText.Contains('Abbruch durch Ueberspringen ersetzt') | Should -Be $true
    }

    It 'wechselt im Kindprozess zwischen Abbruch und Ueberspringen' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'WinMaintenance\Private\Invoke-UnelevatedCommand.ps1') -Raw

        $scriptText.Contains('Ueberspringen nicht mehr moeglich') | Should -Be $true
        $scriptText.Contains('Abbruch nicht mehr moeglich') | Should -Be $true
        $scriptText.Contains('Get-MaintenanceAbortStage') | Should -Be $true
    }
}

Describe 'Skript: Abbruch aus Kindprozess und Ausgabe-Drain' {

    It 'zieht die Abbruchstufe aus der Signaldatei nach' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains('function Sync-MaintenanceAbortState') | Should -Be $true
        $scriptText.Contains('Sync-TuiAbortState -State $script:abortState') | Should -Be $true
        $scriptText.Contains('$syncedAbortStage = Sync-MaintenanceAbortState') | Should -Be $true
    }

    It 'begrenzt das Einsammeln der Schrittausgabe und meldet EventID 2016' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains('function Wait-MaintenanceOutputTask') | Should -Be $true
        $scriptText.Contains('-Task $outTask') | Should -Be $true
        $scriptText.Contains('-Task $errTask') | Should -Be $true
        $scriptText.Contains('-EventID 2016') | Should -Be $true
        $scriptText.Contains('GetAwaiter().GetResult()') | Should -Be $true
    }

    It 'wertet den Aktionsende-Marker des Kindprozesses aus' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains('WinMaintenance_ActionDone_') | Should -Be $true
        $scriptText.Contains('$actionCompletedSilently') | Should -Be $true
        $scriptText.Contains('Aktion von') | Should -Be $true
    }

    It 'meldet die abgeschlossene Aktion erst nach Ablauf der Nachfrist als Warnung' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $start = $scriptText.IndexOf('if (Test-Path -LiteralPath $actionDoneMarkerPath) {')
        $end = $scriptText.IndexOf('if (-not $script:watchdogDisabled -and $watchdogStopwatch', $start)
        $start | Should -BeGreaterThan -1
        $end | Should -BeGreaterThan $start
        $block = $scriptText.Substring($start, $end - $start)

        $firstBranchStart = $block.IndexOf('if ($null -eq $actionDoneSeenAt) {')
        $graceBranchStart = $block.IndexOf('elseif (((Get-Date) - $actionDoneSeenAt).TotalSeconds -ge $gracePeriodSeconds) {')
        $firstBranchStart | Should -BeGreaterThan -1
        $graceBranchStart | Should -BeGreaterThan $firstBranchStart

        $firstBranch = $block.Substring($firstBranchStart, $graceBranchStart - $firstBranchStart)
        $graceBranch = $block.Substring($graceBranchStart)

        # Endet der Prozess innerhalb der Nachfrist, wird nur das Tageslog
        # informiert; keine EventLog-Warnung und kein Abbruch.
        $firstBranch | Should -Match 'Write-MaintenanceStepLog'
        $firstBranch | Should -Not -Match 'Write-MaintenanceStepEvent'
        $firstBranch | Should -Not -Match 'EventID 2002'
        $firstBranch | Should -Not -Match 'Write-Host'

        # Erst wenn der Prozess nach der Nachfrist noch lebt, gibt es die
        # Warnung EventID 2002 und der Prozessbaum wird beendet.
        $graceBranch | Should -Match 'Write-MaintenanceStepEvent'
        $graceBranch | Should -Match 'EventID 2002 -Type Warning'
        $graceBranch | Should -Match 'Prozessbaum wird beendet'
        $graceBranch | Should -Match '\$killed = \$true'
    }
}

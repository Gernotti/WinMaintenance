# Pester-Tests fuer die Zeitmessung der Vorabpruefungen (Punkt 1 der
# TUI-Startoptimierung). Die Messung liegt im Hauptskript; die Tests pruefen
# die Beschriftungen, die Logausgabe und die Uebergabe des TUI-Zeitstempels.

Describe 'Vorabpruefungs-Zeitmessung' {

    It 'erfasst Bundle-Vorlauf, Modulimport und jeden Vorabcheck einzeln' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw
        foreach ($name in @('Bundle-Vorlauf', 'Modulimport', 'Letzter Lauf', 'Neustart-Status',
                'Servicing-Status', 'MiKTeX-Setup', 'WSL-sudo-Pruefung', 'Remote-Linux-Pruefung',
                'Remote-Linux-Pruefung $remoteDeviceId', 'Konfiguration laden', 'TUI bis erstes Bild',
                'Gesamt bis TUI-Anzeige', 'Gesamt bis Vorabpruefungsende')) {
            $scriptText.Contains($name) | Should -Be $true
        }
    }

    It 'schreibt die Messwerte mit InvariantCulture und Millisekunden' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw
        $scriptText.Contains("ToString('0.0', [Globalization.CultureInfo]::InvariantCulture)") | Should -Be $true
        $scriptText.Contains('Vorabpruefung {0}: {1} ms') | Should -Be $true
    }

    It 'gibt die Zeitmessung als eigenen Abschnitt nach den Vorabpruefungen aus' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw
        $prePos = $scriptText.LastIndexOf("'--- Vorabpruefungen ---'")
        $timingPos = $scriptText.LastIndexOf("'--- Vorabpruefungszeiten ---'")
        $prePos | Should -BeGreaterOrEqual 0
        $timingPos | Should -BeGreaterThan $prePos
    }

    It 'schreibt der TUI-Zeitstempel erst nach dem ersten gezeichneten Bild' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $tuiText = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw
        $screenPos = $tuiText.IndexOf('Write-TuiScreen -Rows $rows')
        $writePos = $tuiText.IndexOf('WriteAllText($tuiTimingFile')
        $tuiText.Contains('WINMAINTENANCE_TUI_TIMING_FILE') | Should -Be $true
        $screenPos | Should -BeGreaterOrEqual 0
        $writePos | Should -BeGreaterThan $screenPos
    }

    It 'misst im Deploy-Bundle den Bundle-Vorlauf ab dem ersten Extraktionsschritt' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $buildText = Get-Content -LiteralPath (Join-Path $repoRoot 'Build\Build-Deploy.ps1') -Raw
        $buildText.Contains('`$preflightTotalStartTicks = [DateTime]::UtcNow.Ticks') | Should -Be $true
        $buildText.Contains('`$deployPreludeStopwatch = [System.Diagnostics.Stopwatch]::StartNew()') | Should -Be $true
        $buildText.Contains('`$deployPreludeMilliseconds = `$deployPreludeStopwatch.Elapsed.TotalMilliseconds') | Should -Be $true
    }
}

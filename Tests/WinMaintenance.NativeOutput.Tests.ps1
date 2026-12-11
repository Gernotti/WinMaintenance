# Pester-Tests fuer Read-MaintenanceNativeOutput.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines.
# Deckt die Dekodierung umgeleiteter Werkzeugausgaben ab (BleachBit schreibt
# die ANSI-Codepage, andere Werkzeuge UTF-8).

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

Describe 'Read-MaintenanceNativeOutput' {

    InModuleScope WinMaintenance {

        BeforeEach {
            $script:NativeOutputPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_native_' + [guid]::NewGuid().ToString('N') + '.txt')
        }

        AfterEach {
            Remove-Item -LiteralPath $script:NativeOutputPath -Force -ErrorAction SilentlyContinue
        }

        It 'dekodiert ANSI-Ausgaben von BleachBit korrekt' {
            $expected = "Auf Aktualisierungen im Netz für winapp2.ini prüfen"
            $ansiCodePage = [Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage
            if ($ansiCodePage -le 0) { $ansiCodePage = 1252 }
            [IO.File]::WriteAllBytes($script:NativeOutputPath, [Text.Encoding]::GetEncoding($ansiCodePage).GetBytes($expected))

            $text = Read-MaintenanceNativeOutput -Path $script:NativeOutputPath

            $text | Should -Be $expected
            $text.Contains([string][char]0xFFFD) | Should -Be $false
        }

        It 'liest UTF-8 ohne BOM' {
            $expected = "Grüße aus der Wartung"
            [IO.File]::WriteAllBytes($script:NativeOutputPath, ([Text.UTF8Encoding]::new($false)).GetBytes($expected))

            (Read-MaintenanceNativeOutput -Path $script:NativeOutputPath) | Should -Be $expected
        }

        It 'entfernt das UTF-8-BOM' {
            $expected = "Signatur aktualisiert"
            $bom = [byte[]](0xEF, 0xBB, 0xBF)
            $payload = ([Text.UTF8Encoding]::new($false)).GetBytes($expected)
            [IO.File]::WriteAllBytes($script:NativeOutputPath, [byte[]]($bom + $payload))

            (Read-MaintenanceNativeOutput -Path $script:NativeOutputPath) | Should -Be $expected
        }

        It 'liefert fuer eine fehlende Datei einen leeren Text' {
            $missing = Join-Path ([IO.Path]::GetTempPath()) ('wmint_native_missing_' + [guid]::NewGuid().ToString('N') + '.txt')

            (Read-MaintenanceNativeOutput -Path $missing) | Should -Be ''
        }
    }
}

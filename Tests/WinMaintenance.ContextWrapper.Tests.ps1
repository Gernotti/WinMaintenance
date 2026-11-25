# Pester-Tests fuer den Kontext-Wrapper (New-ContextCommandWrapper).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Regression zum Vorfall 25.11.2026: Ein Enkelprozess mit geerbten
# Ausgabe-Handles (JDownloader startet 'javaw ... -afterupdate') hielt die
# Pipe des Wrappers offen. Der Wrapper wartete, bis der Watchdog Schritt 13
# nach neun Minuten abbrach. Der Wrapper schreibt die Ausgabe deshalb direkt
# in Dateien und wartet nur auf den direkten Kindprozess.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'New-ContextCommandWrapper' {

    InModuleScope WinMaintenance {

        It 'erzeugt einen Wrapper mit Dateiumleitung und getrenntem Fehlerlog' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_wrap_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            try {
                $context = New-ContextCommandWrapper -FilePath 'C:\Tools\tool.exe' -ArgumentList @('--flag', 'C:\Pfad mit Leerzeichen\a.txt') -WorkingDirectory $work
                try {
                    $text = Get-Content -LiteralPath $context.WrapperPath -Raw
                    $batch = Get-Content -LiteralPath (Join-Path $context.Directory 'run.cmd') -Raw

                    $text | Should -Match 'Start-Process'
                    $text | Should -Match '-RedirectStandardOutput'
                    $text | Should -Match '-RedirectStandardError'
                    $text | Should -Match 'HasExited'
                    $text | Should -Not -Match 'WaitForExit'
                    $text | Should -Not -Match '\*>'
                    $batch | Should -Match '%ERRORLEVEL%'
                    $batch | Should -Match '"C:\\Pfad mit Leerzeichen\\a\.txt"'
                    $context.ErrorLogPath | Should -Be (Join-Path $context.Directory 'error.log')
                    $context.ExitCodePath | Should -Be (Join-Path $context.Directory 'exitcode.txt')
                }
                finally {
                    Remove-Item -LiteralPath $context.Directory -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert den Exit-Code, ohne auf einen Enkelprozess zu warten' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_wrap_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $grandchildPidFile = Join-Path $work 'grandchild.pid'
            try {
                $child = Join-Path $work 'child.ps1'
                $childText = @"
`$grandchild = Start-Process -FilePath '$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe' -ArgumentList '-NoProfile -Command "Start-Sleep -Seconds 30"' -WindowStyle Hidden -PassThru
Set-Content -LiteralPath '$grandchildPidFile' -Value `$grandchild.Id -Encoding Ascii
exit 7
"@
                Set-Content -LiteralPath $child -Value $childText -Encoding Ascii

                $context = New-ContextCommandWrapper -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $child) -WorkingDirectory $work
                try {
                    $stopwatch = [Diagnostics.Stopwatch]::StartNew()
                    $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $context.WrapperPath) -WindowStyle Hidden -PassThru
                    $exited = $process.WaitForExit(20000)
                    $stopwatch.Stop()

                    $exited | Should -Be $true
                    $stopwatch.Elapsed.TotalSeconds | Should -BeLessThan 15
                    (Get-Content -LiteralPath $context.ExitCodePath -Raw).Trim() | Should -Be '7'
                }
                finally {
                    if (Test-Path -LiteralPath $grandchildPidFile) {
                        $grandchildId = [int]((Get-Content -LiteralPath $grandchildPidFile -Raw).Trim())
                        Stop-Process -Id $grandchildId -Force -ErrorAction SilentlyContinue
                    }
                    Remove-Item -LiteralPath $context.Directory -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

# Pester-Tests fuer das Diagnose-Paket.
# Geschrieben fuer Pester 3.4. Bei Umstieg auf Pester 5 muss die
# Assertion-Syntax auf "Should -Be" angepasst werden.

$repoRoot = Split-Path -Parent $PSScriptRoot
$manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

Import-Module $manifest -Force

Describe 'New-MaintenanceDiagnosticPackage' {

    InModuleScope WinMaintenance {

        It 'legt ein ZIP mit den Kerndateien an' {
            Mock Write-EventLog { }
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diag_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $logPath = Join-Path $work 'tageslog.log'
            Set-Content -LiteralPath $logPath -Value 'Tageslog-Zeile' -Encoding UTF8
            $destination = Join-Path $work 'ziel'

            try {
                $zip = New-MaintenanceDiagnosticPackage -StepName 'SFC (Test)' -Status 'gescheitert' `
                    -StepExitCode 2 -ProcessExitCode 7 -Message 'Testfehler' -Output 'Schrittausgabe' `
                    -ActionText 'Invoke-SfcScan' -DurationSeconds 12.5 -LogPath $logPath -DestinationDirectory $destination

                (Test-Path -LiteralPath $zip) | Should Be $true
                (Split-Path -Leaf $zip) | Should Match '^\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}_SFC_Test\.zip$'

                Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
                $archive = [IO.Compression.ZipFile]::OpenRead($zip)
                try {
                    $names = @($archive.Entries | ForEach-Object { $_.FullName })
                    ($names -contains 'zusammenfassung.txt') | Should Be $true
                    ($names -contains 'umgebung.txt') | Should Be $true
                    ($names -contains 'prozesse.txt') | Should Be $true
                    ($names -contains 'ereignisse.txt') | Should Be $true
                    ($names -contains 'aktion.ps1') | Should Be $true
                    ($names -contains 'schritt-ausgabe.txt') | Should Be $true
                    ($names -contains 'tageslog.txt') | Should Be $true
                    ($names -contains 'WinMaintenance.psd1') | Should Be $true

                    $summaryEntry = $archive.GetEntry('zusammenfassung.txt')
                    $reader = New-Object IO.StreamReader($summaryEntry.Open())
                    try { $summaryText = $reader.ReadToEnd() } finally { $reader.Dispose() }
                    $summaryText | Should Match 'Schritt\s+: SFC \(Test\)'
                    $summaryText | Should Match 'Schritt-Code\s+: 2'
                    $summaryText | Should Match 'Kind-Code\s+: 7'
                    $summaryText | Should Match 'Testfehler'

                    $actionEntry = $archive.GetEntry('aktion.ps1')
                    $reader = New-Object IO.StreamReader($actionEntry.Open())
                    try { $actionText = $reader.ReadToEnd() } finally { $reader.Dispose() }
                    $actionText | Should Match 'Invoke-SfcScan'

                    $outputEntry = $archive.GetEntry('schritt-ausgabe.txt')
                    $reader = New-Object IO.StreamReader($outputEntry.Open())
                    try { $outputText = $reader.ReadToEnd() } finally { $reader.Dispose() }
                    $outputText | Should Match 'Schrittausgabe'

                    $logEntry = $archive.GetEntry('tageslog.txt')
                    $reader = New-Object IO.StreamReader($logEntry.Open())
                    try { $logText = $reader.ReadToEnd() } finally { $reader.Dispose() }
                    $logText | Should Match 'Tageslog-Zeile'
                }
                finally {
                    $archive.Dispose()
                }

                Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 2004 }
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'kuerzt eine zu lange Schrittausgabe auf die letzten Zeichen' {
            Mock Write-EventLog { }
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diag_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            try {
                $zip = New-MaintenanceDiagnosticPackage -StepName 'CLI' -Output ('abcdefghij' * 3) -MaxTextCharacters 10 `
                    -LogPath (Join-Path $work 'fehlt.log') -DestinationDirectory $work

                Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
                $archive = [IO.Compression.ZipFile]::OpenRead($zip)
                try {
                    $entry = $archive.GetEntry('schritt-ausgabe.txt')
                    $reader = New-Object IO.StreamReader($entry.Open())
                    try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
                    $text | Should Match '\[\.\.\. gekuerzt'
                    $text.Substring($text.Length - 10) | Should Be 'abcdefghij'

                    $logEntry = $archive.GetEntry('tageslog.txt')
                    $reader = New-Object IO.StreamReader($logEntry.Open())
                    try { $logText = $reader.ReadToEnd() } finally { $reader.Dispose() }
                    $logText | Should Match 'Logdatei nicht vorhanden'
                }
                finally {
                    $archive.Dispose()
                }
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

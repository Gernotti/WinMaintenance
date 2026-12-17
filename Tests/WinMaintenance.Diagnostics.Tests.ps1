# Pester-Tests fuer die Diagnose-Abschnitte und das gemeinsame Paket.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

    function global:Get-DiagnosticTestZipEntryName {
        param([string]$ZipPath)
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        $archive = [IO.Compression.ZipFile]::OpenRead($ZipPath)
        try {
            return @($archive.Entries | ForEach-Object { $_.FullName.Replace('\', '/') })
        }
        finally {
            $archive.Dispose()
        }
    }

    function global:Get-DiagnosticTestEntryText {
        param([string]$ZipPath, [string]$EntryName)
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        $archive = [IO.Compression.ZipFile]::OpenRead($ZipPath)
        try {
            $wanted = $EntryName.Replace('\', '/')
            $entry = $archive.Entries | Where-Object { $_.FullName.Replace('\', '/') -eq $wanted } | Select-Object -First 1
            if ($null -eq $entry) { return $null }
            $reader = New-Object IO.StreamReader($entry.Open())
            try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
        }
        finally {
            $archive.Dispose()
        }
    }
}

Describe 'New-MaintenanceDiagnosticSection' {

    InModuleScope WinMaintenance {

        BeforeEach {
            # Die echte CIM-Prozessaufnahme kann unter Last mehrere Sekunden
            # dauern; fuer die Abschnittspruefung genuegt ein Stub.
            Mock Get-MaintenanceProcessSnapshot { '# Prozessaufnahme: Test' }
        }

        It 'schreibt einen Abschnittsordner ohne eigene ZIP-Datei' {
            Mock Write-EventLog { }
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diag_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $logPath = Join-Path $work 'tageslog.log'
            Set-Content -LiteralPath $logPath -Value 'Tageslog-Zeile' -Encoding UTF8
            $staging = Join-Path $work 'staging'

            try {
                $section = New-MaintenanceDiagnosticSection -StepName 'SFC (Test)' -Status 'gescheitert' `
                    -StepExitCode 2 -ProcessExitCode 7 -Message 'Testfehler' -Output 'Schrittausgabe' `
                    -ActionText 'Invoke-SfcScan' -DurationSeconds 12.5 -LogPath $logPath -StagingRoot $staging

                (Test-Path -LiteralPath $section) | Should -Be $true
                (Split-Path -Leaf $section) | Should -Match '^\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}_SFC_Test$'

                (Test-Path -LiteralPath (Join-Path $section 'zusammenfassung.txt')) | Should -Be $true
                (Test-Path -LiteralPath (Join-Path $section 'umgebung.txt')) | Should -Be $true
                (Test-Path -LiteralPath (Join-Path $section 'prozesse.txt')) | Should -Be $true
                (Test-Path -LiteralPath (Join-Path $section 'ereignisse.txt')) | Should -Be $true
                (Test-Path -LiteralPath (Join-Path $section 'setupcln-log.txt')) | Should -Be $true
                (Test-Path -LiteralPath (Join-Path $section 'aktion.ps1')) | Should -Be $true
                (Test-Path -LiteralPath (Join-Path $section 'schritt-ausgabe.txt')) | Should -Be $true
                (Test-Path -LiteralPath (Join-Path $section 'WinMaintenance.psd1')) | Should -Be $true

                $summaryText = Get-Content -LiteralPath (Join-Path $section 'zusammenfassung.txt') -Raw
                $summaryText | Should -Match 'Schritt\s+: SFC \(Test\)'
                $summaryText | Should -Match 'Schritt-Code\s+: 2'
                $summaryText | Should -Match 'Kind-Code\s+: 7'
                $summaryText | Should -Match 'Testfehler'

                (Get-Content -LiteralPath (Join-Path $section 'aktion.ps1') -Raw) | Should -Match 'Invoke-SfcScan'
                (Get-Content -LiteralPath (Join-Path $section 'schritt-ausgabe.txt') -Raw) | Should -Match 'Schrittausgabe'
                (Get-Content -LiteralPath (Join-Path $section 'prozesse.txt') -Raw) | Should -Match '# Prozessaufnahme:'

                # Keine Einzel-ZIP und kein Event pro Abschnitt.
                (@(Get-ChildItem -LiteralPath $work -Filter '*.zip' -ErrorAction SilentlyContinue).Count) | Should -Be 0
                Should -Invoke Write-EventLog -Times 0 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'uebernimmt zusaetzliche Aufnahmen in den Abschnitt' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diag_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $capture = Join-Path $work 'aufnahme'
            $source = Join-Path $capture 'kontext'
            New-Item -ItemType Directory -Path $source -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $source 'output.log') -Value 'Kindprotokoll' -Encoding UTF8
            $staging = Join-Path $work 'staging'

            try {
                $section = New-MaintenanceDiagnosticSection -StepName 'Spiele aktualisieren' -Status 'uebersprungen' `
                    -Message 'nach Karenz beendet' -Output 'Schrittausgabe' -AdditionalFiles $capture `
                    -LogPath (Join-Path $work 'fehlt.log') -StagingRoot $staging

                $copied = @(Get-ChildItem -LiteralPath (Join-Path $section 'aufnahmen') -Recurse -Filter 'output.log' -File)
                $copied.Count | Should -Be 1
                (Get-Content -LiteralPath $copied[0].FullName -Raw).Trim() | Should -Be 'Kindprotokoll'
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'uebernimmt die Prozessaufnahme vor dem Abbruch' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diag_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $preSnapshot = Join-Path $work 'prozesse-vor-abbruch.txt'
            Set-Content -LiteralPath $preSnapshot -Value @('# Phase: vor dem Beenden', 'cleanmgr (PID 4711, PPID 42)') -Encoding UTF8
            $staging = Join-Path $work 'staging'

            try {
                $section = New-MaintenanceDiagnosticSection -StepName 'Datentraegerbereinigung' -Status 'abgebrochen' `
                    -Message 'Watchdog' -PreAbortProcessSnapshot $preSnapshot `
                    -LogPath (Join-Path $work 'fehlt.log') -StagingRoot $staging

                $target = Join-Path $section 'prozesse-vor-abbruch.txt'
                (Test-Path -LiteralPath $target) | Should -Be $true
                (Get-Content -LiteralPath $target -Raw) | Should -Match 'cleanmgr \(PID 4711'
                (Get-Content -LiteralPath $target -Raw) | Should -Match '# Phase: vor dem Beenden'
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'kuerzt eine zu lange Schrittausgabe auf die letzten Zeichen' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diag_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            try {
                $section = New-MaintenanceDiagnosticSection -StepName 'CLI' -SectionName 'cli' `
                    -Output ('abcdefghij' * 3) -MaxTextCharacters 10 `
                    -LogPath (Join-Path $work 'fehlt.log') -StagingRoot $work

                $text = Get-Content -LiteralPath (Join-Path $section 'schritt-ausgabe.txt') -Raw
                $text | Should -Match '\[\.\.\. gekuerzt'
                $text.Substring($text.Length - 10) | Should -Be 'abcdefghij'
                (Test-Path -LiteralPath (Join-Path $work 'fehlt.log')) | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Complete-MaintenanceDiagnosticArchive' {

    InModuleScope WinMaintenance {

        BeforeEach {
            # Siehe New-MaintenanceDiagnosticSection: CIM-Aufnahme stubben.
            Mock Get-MaintenanceProcessSnapshot { '# Prozessaufnahme: Test' }
        }

        It 'fasst Abschnitte und Tageslog zu einer ZIP neben dem Log zusammen' {
            Mock Write-EventLog { }
            Mock Write-MaintenanceEvent { }
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diag_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $logPath = Join-Path $work 'WinMaintenance_2026-11-17.log'
            Set-Content -LiteralPath $logPath -Value 'Tageslog-Zeile' -Encoding UTF8
            $staging = Join-Path $work 'staging'

            try {
                New-MaintenanceDiagnosticSection -StepName 'SFC' -SectionName 'erste_runde' `
                    -Output 'SFC-Ausgabe' -LogPath $logPath -StagingRoot $staging | Out-Null
                New-MaintenanceDiagnosticSection -StepName 'Store' -SectionName 'store' `
                    -Output 'Store-Ausgabe' -LogPath $logPath -StagingRoot $staging | Out-Null

                $zip = Complete-MaintenanceDiagnosticArchive -LogPath $logPath -StagingRoot $staging

                $zip | Should -Be (Join-Path $work 'WinMaintenance_2026-11-17.zip')
                (Test-Path -LiteralPath $zip) | Should -Be $true
                (Test-Path -LiteralPath $staging) | Should -Be $false

                $names = @(Get-DiagnosticTestZipEntryName -ZipPath $zip)
                ($names -contains 'tageslog.txt') | Should -Be $true
                ($names -contains 'erste_runde/zusammenfassung.txt') | Should -Be $true
                ($names -contains 'erste_runde/schritt-ausgabe.txt') | Should -Be $true
                ($names -contains 'store/schritt-ausgabe.txt') | Should -Be $true
                (Get-DiagnosticTestEntryText -ZipPath $zip -EntryName 'tageslog.txt') | Should -Match 'Tageslog-Zeile'
                (Get-DiagnosticTestEntryText -ZipPath $zip -EntryName 'store/schritt-ausgabe.txt') | Should -Match 'Store-Ausgabe'

                Should -Invoke Write-MaintenanceEvent -Times 1 -Exactly -ParameterFilter { $EventID -eq 2004 }
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'bezieht ein vorhandenes Paket ein, statt es zu ueberschreiben' {
            Mock Write-EventLog { }
            Mock Write-MaintenanceEvent { }
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diag_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $logPath = Join-Path $work 'WinMaintenance_2026-11-17.log'
            Set-Content -LiteralPath $logPath -Value 'Tageslog-Zeile' -Encoding UTF8
            $staging = Join-Path $work 'staging'
            $zipPath = Join-Path $work 'WinMaintenance_2026-11-17.zip'
            $seed = Join-Path $work 'seed'
            New-Item -ItemType Directory -Path (Join-Path $seed 'Altbestand_WinMaintenance_Diagnose') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $seed 'Altbestand_WinMaintenance_Diagnose\alt.txt') -Value 'ALT' -Encoding UTF8
            Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
            [IO.Compression.ZipFile]::CreateFromDirectory($seed, $zipPath, [IO.Compression.CompressionLevel]::Optimal, $false)

            try {
                New-MaintenanceDiagnosticSection -StepName 'SFC' -SectionName 'neu' `
                    -Output 'neu' -LogPath $logPath -StagingRoot $staging | Out-Null

                $zip = Complete-MaintenanceDiagnosticArchive -LogPath $logPath -StagingRoot $staging

                $names = @(Get-DiagnosticTestZipEntryName -ZipPath $zip)
                ($names -contains 'Altbestand_WinMaintenance_Diagnose/alt.txt') | Should -Be $true
                ($names -contains 'neu/zusammenfassung.txt') | Should -Be $true
                (Get-DiagnosticTestEntryText -ZipPath $zip -EntryName 'Altbestand_WinMaintenance_Diagnose/alt.txt') | Should -Match 'ALT'
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'legt ohne Abschnitte keine ZIP an' {
            Mock Write-EventLog { }
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diag_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null

            try {
                $zip = Complete-MaintenanceDiagnosticArchive -LogPath (Join-Path $work 'WinMaintenance_2026-11-17.log') `
                    -StagingRoot (Join-Path $work 'leer')

                $zip | Should -BeNullOrEmpty
                (@(Get-ChildItem -LiteralPath $work -Filter '*.zip' -ErrorAction SilentlyContinue).Count) | Should -Be 0
                Should -Invoke Write-EventLog -Times 0 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'uebernimmt keine Dateien aus Verknuepfungen im Abschnitt' {
            Mock Write-EventLog { }
            Mock Write-MaintenanceEvent { }
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diag_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $logPath = Join-Path $work 'WinMaintenance_2026-11-29.log'
            Set-Content -LiteralPath $logPath -Value 'Tageslog-Zeile' -Encoding UTF8
            $staging = Join-Path $work 'staging'
            $section = Join-Path $staging 'abschnitt'
            New-Item -ItemType Directory -Path $section -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $section 'echt.txt') -Value 'echt' -Encoding UTF8
            $outside = Join-Path $work 'aussen'
            New-Item -ItemType Directory -Path $outside -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $outside 'geheim.txt') -Value 'geheim' -Encoding UTF8
            New-Item -ItemType Junction -Path (Join-Path $section 'link') -Target $outside | Out-Null

            try {
                $zip = Complete-MaintenanceDiagnosticArchive -LogPath $logPath -StagingRoot $staging
                $names = @(Get-DiagnosticTestZipEntryName -ZipPath $zip)
                ($names -contains 'abschnitt/echt.txt') | Should -Be $true
                (@($names | Where-Object { $_ -match 'geheim' }).Count) | Should -Be 0
                (Test-Path -LiteralPath (Join-Path $outside 'geheim.txt')) | Should -Be $true
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
        It 'erhaelt Sonderzeichen in Abschnittsnamen beim ZIP-Roundtrip' {
            Mock Write-EventLog { }
            Mock Write-MaintenanceEvent { }
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diag_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $logPath = Join-Path $work 'WinMaintenance_2026-12-10.log'
            Set-Content -LiteralPath $logPath -Value 'Tageslog-Zeile' -Encoding UTF8
            $staging = Join-Path $work 'staging'
            $sectionName = 'Datenträgerbereinigung'

            try {
                New-MaintenanceDiagnosticSection -StepName 'Datenträgerbereinigung' -SectionName $sectionName `
                    -Output 'Ausgabe' -LogPath $logPath -StagingRoot $staging | Out-Null

                $zip = Complete-MaintenanceDiagnosticArchive -LogPath $logPath -StagingRoot $staging
                $names = @(Get-DiagnosticTestZipEntryName -ZipPath $zip)
                ($names -contains ($sectionName + '/zusammenfassung.txt')) | Should -Be $true
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Get-MaintenanceStagingRoot' {

    InModuleScope WinMaintenance {

        It 'liegt im temporaeren Arbeitsverzeichnis des Laufs' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_stage_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $previousRoot = $script:MaintenanceTempRoot
            $previousEnv = $env:WINMAINTENANCE_TEMP_ROOT
            try {
                $script:MaintenanceTempRoot = $work
                $env:WINMAINTENANCE_TEMP_ROOT = $work
                $root = Get-MaintenanceStagingRoot
                $root | Should -Be (Join-Path $work 'WinMaintenance_staging')
                (Test-Path -LiteralPath $root) | Should -Be $true
            }
            finally {
                $script:MaintenanceTempRoot = $previousRoot
                if ($null -eq $previousEnv) { Remove-Item Env:\WINMAINTENANCE_TEMP_ROOT -ErrorAction SilentlyContinue }
                else { $env:WINMAINTENANCE_TEMP_ROOT = $previousEnv }
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'legt den Diagnose-Stagingordner im temporaeren Arbeitsverzeichnis an' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diagstage_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $previousRoot = $script:MaintenanceDiagnosticStagingRoot
            $previousTempRoot = $script:MaintenanceTempRoot
            $previousEnv = $env:WINMAINTENANCE_TEMP_ROOT
            try {
                $script:MaintenanceDiagnosticStagingRoot = $null
                $script:MaintenanceTempRoot = $work
                $env:WINMAINTENANCE_TEMP_ROOT = $work
                $root = Get-MaintenanceDiagnosticStagingRoot
                $root.StartsWith($work + '\', [StringComparison]::OrdinalIgnoreCase) | Should -Be $true
                (Split-Path -Leaf $root) | Should -Match '^WinMaintenance_Diagnose_'
                (Test-Path -LiteralPath $root) | Should -Be $true
            }
            finally {
                $script:MaintenanceDiagnosticStagingRoot = $previousRoot
                $script:MaintenanceTempRoot = $previousTempRoot
                if ($null -eq $previousEnv) { Remove-Item Env:\WINMAINTENANCE_TEMP_ROOT -ErrorAction SilentlyContinue }
                else { $env:WINMAINTENANCE_TEMP_ROOT = $previousEnv }
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Invoke-MaintenanceStep Aufnahmeordner' {

    It 'legt den Aufnahmeordner ausserhalb von TEMP an und legt ihn vor dem Schreiben neu an' {
        $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Scripts\WinMaintenance.ps1'
        $scriptText = Get-Content -LiteralPath $scriptPath -Raw

        $scriptText.Contains('Get-MaintenanceStagingRoot') | Should -Be $true
        $scriptText.Contains("Join-Path `$env:TEMP ('WinMaintenance_Capture_") | Should -Be $false
        $scriptText.Contains('$snapshotParent') | Should -Be $true
    }
}

Describe 'Import-MaintenanceLegacyDiagnosticArchive' {

    InModuleScope WinMaintenance {

        It 'uebernimmt das alte Diagnoseverzeichnis und entfernt es' {
            Mock Write-EventLog { }
            Mock Write-MaintenanceEvent { }
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diag_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $logPath = Join-Path $work 'WinMaintenance_2026-11-17.log'
            Set-Content -LiteralPath $logPath -Value 'Tageslog-Zeile' -Encoding UTF8
            $legacy = Join-Path $work 'WinMaintenance_Diagnose'
            New-Item -ItemType Directory -Path $legacy -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $legacy '2026-11-17_06-55-34_Entwickler-Caches_leeren.zip') -Value 'ALTZIP' -Encoding UTF8

            try {
                $zip = Import-MaintenanceLegacyDiagnosticArchive -LogPath $logPath -LegacyDirectory $legacy

                $zip | Should -Be (Join-Path $work 'WinMaintenance_2026-11-17.zip')
                (Test-Path -LiteralPath $legacy) | Should -Be $false

                $names = @(Get-DiagnosticTestZipEntryName -ZipPath $zip)
                ($names -contains 'Altbestand_WinMaintenance_Diagnose/2026-11-17_06-55-34_Entwickler-Caches_leeren.zip') | Should -Be $true
                (Get-DiagnosticTestEntryText -ZipPath $zip `
                    -EntryName 'Altbestand_WinMaintenance_Diagnose/2026-11-17_06-55-34_Entwickler-Caches_leeren.zip') |
                    Should -Match 'ALTZIP'
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'laesst ein leeres Altverzeichnis einfach verschwinden' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_diag_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $legacy = Join-Path $work 'WinMaintenance_Diagnose'
            New-Item -ItemType Directory -Path $legacy -Force | Out-Null

            try {
                (Import-MaintenanceLegacyDiagnosticArchive -LogPath (Join-Path $work 'x.log') -LegacyDirectory $legacy) |
                    Should -BeNullOrEmpty
                (Test-Path -LiteralPath $legacy) | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

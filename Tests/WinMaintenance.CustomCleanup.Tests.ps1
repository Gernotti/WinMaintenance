# Pester-Tests fuer benutzerdefinierte Verzeichnisse in der Datentraegerbereinigung.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'
    Import-Module $manifest -Force
}

Describe 'Benutzerdefinierte Verzeichnisse: Pfadpruefung' {

    InModuleScope WinMaintenance {

        It 'akzeptiert den initialen Pfad mit Umgebungsvariable' {
            $check = Test-CustomCleanupPath -Path '%USERPROFILE%\Documents\temp\'
            $check.Valid | Should -BeTrue
            $check.Path | Should -Be (Join-Path $env:USERPROFILE 'Documents\temp')
        }

        It 'lehnt relative Pfade, Platzhalter und Laufwerkswurzeln ab' {
            (Test-CustomCleanupPath -Path 'Documents\temp').Valid | Should -BeFalse
            (Test-CustomCleanupPath -Path 'C:\Temp\*').Valid | Should -BeFalse
            (Test-CustomCleanupPath -Path 'C:\').Valid | Should -BeFalse
        }

        It 'lehnt geschuetzte System- und Benutzerbereiche ab' {
            (Test-CustomCleanupPath -Path $env:SystemRoot).Valid | Should -BeFalse
            (Test-CustomCleanupPath -Path (Join-Path $env:SystemRoot 'Temp\Test')).Valid | Should -BeFalse
            (Test-CustomCleanupPath -Path $env:USERPROFILE).Valid | Should -BeFalse
            (Test-CustomCleanupPath -Path (Join-Path $env:USERPROFILE 'Documents')).Valid | Should -BeFalse
        }
    }
}

Describe 'Clear-CustomCleanupDirectory: Loeschen und Schutzregeln' {

    InModuleScope WinMaintenance {

        It 'loescht alte Dateien und Verzeichnisse und laesst frische, gesperrte und verknuepfte Eintraege stehen' {
            Mock Write-EventLog { }
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_custom_' + [guid]::NewGuid().ToString('N'))
            $root = Join-Path $base 'target'
            $sub = Join-Path $root 'sub'
            $oldEmpty = Join-Path $root 'old-empty'
            $freshFile = Join-Path $root 'fresh.txt'
            $lockedFile = Join-Path $root 'locked.txt'
            $oldFile = Join-Path $root 'old.txt'
            $oldSubFile = Join-Path $sub 'old-sub.txt'
            $linkPath = Join-Path $root 'link'
            $linkTarget = Join-Path $base 'link-target'
            $logPath = Join-Path $base 'test.log'
            $oldTime = (Get-Date).AddMinutes(-20)
            $lockStream = $null
            try {
                New-Item -ItemType Directory -Path $sub, $oldEmpty, $linkTarget -Force | Out-Null
                Set-Content -LiteralPath $oldFile, $oldSubFile, $freshFile, $lockedFile -Value 'test'
                Set-Content -LiteralPath (Join-Path $linkTarget 'keep.txt') -Value 'keep'
                New-Item -ItemType Junction -Path $linkPath -Target $linkTarget | Out-Null
                [IO.File]::SetLastWriteTime($oldFile, $oldTime)
                [IO.File]::SetLastWriteTime($oldSubFile, $oldTime)
                [IO.File]::SetLastWriteTime($lockedFile, $oldTime)
                $lockStream = [IO.File]::Open($lockedFile, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
                [IO.Directory]::SetLastWriteTime($sub, $oldTime)
                [IO.Directory]::SetLastWriteTime($oldEmpty, $oldTime)
                [IO.Directory]::SetLastWriteTime($linkPath, $oldTime)
                [IO.Directory]::SetLastWriteTime($root, $oldTime)

                $result = Clear-CustomCleanupDirectory -Path @($root) -LogPath $logPath

                Test-Path -LiteralPath $oldFile | Should -BeFalse
                Test-Path -LiteralPath $sub | Should -BeFalse
                Test-Path -LiteralPath $oldEmpty | Should -BeFalse
                Test-Path -LiteralPath $freshFile | Should -BeTrue
                Test-Path -LiteralPath $lockedFile | Should -BeTrue
                Test-Path -LiteralPath $linkPath | Should -BeTrue
                Test-Path -LiteralPath (Join-Path $linkTarget 'keep.txt') | Should -BeTrue
                $result.RemovedDirectories | Should -Be 2
                $result.SkippedRecent | Should -BeGreaterThan 0
                $result.SkippedInUse | Should -BeGreaterThan 0
                $result.SkippedLinks | Should -Be 1

                $log = Get-Content -LiteralPath $logPath -Raw
                $log | Should -Match '10-Minuten-Regel'
                $log | Should -Match 'Benutzerdefinierte Verzeichnisse:'
            }
            finally {
                if ($null -ne $lockStream) { $lockStream.Dispose() }
                if (Test-Path -LiteralPath $linkPath) { [IO.Directory]::Delete($linkPath, $false) }
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'entfernt ein vollstaendig altes Verzeichnis einschliesslich des Verzeichnisses selbst' {
            Mock Write-EventLog { }
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_custom_' + [guid]::NewGuid().ToString('N'))
            $root = Join-Path $base 'target'
            $file = Join-Path $root 'old.txt'
            $logPath = Join-Path $base 'test.log'
            try {
                New-Item -ItemType Directory -Path $root -Force | Out-Null
                Set-Content -LiteralPath $file -Value 'old'
                $oldTime = (Get-Date).AddMinutes(-20)
                [IO.File]::SetLastWriteTime($file, $oldTime)
                [IO.Directory]::SetLastWriteTime($root, $oldTime)

                $result = Clear-CustomCleanupDirectory -Path @($root) -LogPath $logPath

                Test-Path -LiteralPath $root | Should -BeFalse
                $result.RemovedFiles | Should -Be 1
                $result.RemovedDirectories | Should -Be 1
                $result.FreedBytes | Should -BeGreaterThan 0
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'zaehlt fehlende und ungueltige Pfade und bricht nicht ab' {
            Mock Write-EventLog { }
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_custom_' + [guid]::NewGuid().ToString('N'))
            $missing = Join-Path $base 'missing'
            $logPath = Join-Path $base 'test.log'
            try {
                New-Item -ItemType Directory -Path $base -Force | Out-Null
                $result = Clear-CustomCleanupDirectory -Path @($missing, 'relative\pfad') -LogPath $logPath -WarningAction SilentlyContinue
                $result.Missing | Should -Be 1
                $result.Invalid | Should -Be 1
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11105 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'aendert mit -WhatIf nichts' {
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_custom_' + [guid]::NewGuid().ToString('N'))
            $root = Join-Path $base 'target'
            $file = Join-Path $root 'old.txt'
            try {
                New-Item -ItemType Directory -Path $root -Force | Out-Null
                Set-Content -LiteralPath $file -Value 'old'
                $null = Clear-CustomCleanupDirectory -Path @($root) -LogPath (Join-Path $base 'test.log') -WhatIf
                Test-Path -LiteralPath $file | Should -BeTrue
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'entfernt ein leeres Verzeichnis der Kategorie nur falls leer' {
            Mock Write-EventLog { }
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_custom_' + [guid]::NewGuid().ToString('N'))
            $root = Join-Path $base 'leer'
            $logPath = Join-Path $base 'test.log'
            try {
                New-Item -ItemType Directory -Path $root -Force | Out-Null
                [IO.Directory]::SetLastWriteTime($root, (Get-Date).AddMinutes(-20))
                $result = Clear-CustomCleanupDirectory -EmptyOnlyPath @($root) -LogPath $logPath
                Test-Path -LiteralPath $root | Should -BeFalse
                $result.RemovedDirectories | Should -Be 1
                $result.RemovedFiles | Should -Be 0
                $result.SkippedNotEmpty | Should -Be 0
                Get-Content -LiteralPath $logPath -Raw | Should -Match 'nur falls leer'
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'entfernt ein Verzeichnis der Kategorie nur falls leer mit reinen Verwaltungsdateien' {
            Mock Write-EventLog { }
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_custom_' + [guid]::NewGuid().ToString('N'))
            $root = Join-Path $base 'metadaten'
            $logPath = Join-Path $base 'test.log'
            try {
                New-Item -ItemType Directory -Path $root -Force | Out-Null
                $metadataFiles = @(
                    (Join-Path $root 'desktop.ini'),
                    (Join-Path $root '.DS_Store'),
                    (Join-Path $root 'Thumbs.db')
                )
                foreach ($file in $metadataFiles) { Set-Content -LiteralPath $file -Value 'meta' }
                $oldTime = (Get-Date).AddMinutes(-20)
                foreach ($file in $metadataFiles) { [IO.File]::SetLastWriteTime($file, $oldTime) }
                [IO.Directory]::SetLastWriteTime($root, $oldTime)

                $result = Clear-CustomCleanupDirectory -EmptyOnlyPath @($root) -LogPath $logPath

                Test-Path -LiteralPath $root | Should -BeFalse
                $result.RemovedFiles | Should -Be 3
                $result.RemovedDirectories | Should -Be 1
                $result.FreedBytes | Should -BeGreaterThan 0
                $result.SkippedNotEmpty | Should -Be 0
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'laesst ein Verzeichnis der Kategorie nur falls leer mit Inhalt unveraendert' {
            Mock Write-EventLog { }
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_custom_' + [guid]::NewGuid().ToString('N'))
            $root = Join-Path $base 'inhalt'
            $keepFile = Join-Path $root 'keep.txt'
            $metaFile = Join-Path $root 'desktop.ini'
            $logPath = Join-Path $base 'test.log'
            try {
                New-Item -ItemType Directory -Path $root -Force | Out-Null
                Set-Content -LiteralPath $keepFile -Value 'keep'
                Set-Content -LiteralPath $metaFile -Value 'meta'
                $oldTime = (Get-Date).AddMinutes(-20)
                [IO.File]::SetLastWriteTime($keepFile, $oldTime)
                [IO.File]::SetLastWriteTime($metaFile, $oldTime)
                [IO.Directory]::SetLastWriteTime($root, $oldTime)

                $result = Clear-CustomCleanupDirectory -EmptyOnlyPath @($root) -LogPath $logPath

                Test-Path -LiteralPath $root | Should -BeTrue
                Test-Path -LiteralPath $keepFile | Should -BeTrue
                Test-Path -LiteralPath $metaFile | Should -BeTrue
                $result.RemovedFiles | Should -Be 0
                $result.RemovedDirectories | Should -Be 0
                $result.SkippedNotEmpty | Should -Be 1
                Get-Content -LiteralPath $logPath -Raw | Should -Match '1 nicht leer \(nur falls leer\)'
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'zaehlt ein Unterverzeichnis bei der Kategorie nur falls leer als Inhalt' {
            Mock Write-EventLog { }
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_custom_' + [guid]::NewGuid().ToString('N'))
            $root = Join-Path $base 'unterordner'
            $sub = Join-Path $root 'sub'
            $logPath = Join-Path $base 'test.log'
            try {
                New-Item -ItemType Directory -Path $sub -Force | Out-Null
                $oldTime = (Get-Date).AddMinutes(-20)
                [IO.Directory]::SetLastWriteTime($sub, $oldTime)
                [IO.Directory]::SetLastWriteTime($root, $oldTime)

                $result = Clear-CustomCleanupDirectory -EmptyOnlyPath @($root) -LogPath $logPath

                Test-Path -LiteralPath $root | Should -BeTrue
                Test-Path -LiteralPath $sub | Should -BeTrue
                $result.SkippedNotEmpty | Should -Be 1
                $result.RemovedDirectories | Should -Be 0
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'beachtet die 10-Minuten-Regel auch bei Verwaltungsdateien der Kategorie nur falls leer' {
            Mock Write-EventLog { }
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_custom_' + [guid]::NewGuid().ToString('N'))
            $root = Join-Path $base 'frisch'
            $metaFile = Join-Path $root 'desktop.ini'
            $logPath = Join-Path $base 'test.log'
            try {
                New-Item -ItemType Directory -Path $root -Force | Out-Null
                Set-Content -LiteralPath $metaFile -Value 'meta'
                [IO.Directory]::SetLastWriteTime($root, (Get-Date).AddMinutes(-20))

                $result = Clear-CustomCleanupDirectory -EmptyOnlyPath @($root) -LogPath $logPath

                Test-Path -LiteralPath $root | Should -BeTrue
                Test-Path -LiteralPath $metaFile | Should -BeTrue
                $result.SkippedRecent | Should -Be 1
                $result.RemovedFiles | Should -Be 0
                $result.RemovedDirectories | Should -Be 0
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'verarbeitet beide Kategorien gemeinsam und bevorzugt bei Dubletten samt Inhalt' {
            Mock Write-EventLog { }
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_custom_' + [guid]::NewGuid().ToString('N'))
            $contentRoot = Join-Path $base 'content'
            $emptyRoot = Join-Path $base 'leer'
            $blockedRoot = Join-Path $base 'blocked'
            $duplicateRoot = Join-Path $base 'doppelt'
            $logPath = Join-Path $base 'test.log'
            $oldTime = (Get-Date).AddMinutes(-20)
            try {
                New-Item -ItemType Directory -Path $contentRoot, $emptyRoot, $blockedRoot, $duplicateRoot -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $contentRoot 'old.txt') -Value 'old'
                Set-Content -LiteralPath (Join-Path $blockedRoot 'keep.txt') -Value 'keep'
                Set-Content -LiteralPath (Join-Path $duplicateRoot 'old.txt') -Value 'old'
                foreach ($root in @($contentRoot, $emptyRoot, $blockedRoot, $duplicateRoot)) {
                    Get-ChildItem -LiteralPath $root -File -Force | ForEach-Object { [IO.File]::SetLastWriteTime($_.FullName, $oldTime) }
                    [IO.Directory]::SetLastWriteTime($root, $oldTime)
                }

                $result = Clear-CustomCleanupDirectory -Path @($contentRoot, $duplicateRoot) -EmptyOnlyPath @($emptyRoot, $blockedRoot, $duplicateRoot) -LogPath $logPath

                Test-Path -LiteralPath $contentRoot | Should -BeFalse
                Test-Path -LiteralPath $emptyRoot | Should -BeFalse
                Test-Path -LiteralPath $duplicateRoot | Should -BeFalse
                Test-Path -LiteralPath $blockedRoot | Should -BeTrue
                $result.RemovedFiles | Should -Be 2
                $result.RemovedDirectories | Should -Be 3
                $result.SkippedNotEmpty | Should -Be 1
                $log = Get-Content -LiteralPath $logPath -Raw
                $log | Should -Match 'samt Inhalt'
                $log | Should -Match 'nur falls leer'
                $log | Should -Match 'doppelt eingetragen'
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

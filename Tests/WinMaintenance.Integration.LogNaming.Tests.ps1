# Szenario des Integrationstests fuer Scripts\WinMaintenance.ps1 (Pester 6).
# Jeder Lauf erhaelt ein eigenes Log nach 'WinMaintenance_YYYY-MM-DD_HH-mm.log'.
# Bestehende Logs und Diagnose-ZIPs bleiben unveraendert und werden nicht
# umbenannt. Gemeinsamer Wrapper: WinMaintenance.Integration.Helper.ps1. Eigene
# Datei je Szenario, damit Tools\Invoke-TestsParallel.ps1 die Faelle parallel
# ausfuehren kann.

BeforeAll {
    . (Join-Path $PSScriptRoot 'WinMaintenance.Integration.Helper.ps1')
}

Describe 'Gesamtskript Scripts\WinMaintenance.ps1 (Logname)' {

    It 'legt ein eigenes Log an und laesst vorhandene Logs und ZIPs unveraendert' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_logname_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile

            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -SeedExistingLog *> $stdoutFile

            $oldLog = Join-Path $sandboxPath 'WinMaintenance_2000-01-01_00-00.log'
            $oldZip = Join-Path $sandboxPath 'WinMaintenance_2000-01-01_00-00.zip'

            # Der Altbestand ist unangetastet: kein Umbenennen, kein Re-Versionieren.
            (Test-Path -LiteralPath $oldLog) | Should -Be $true
            (Get-Content -LiteralPath $oldLog -Raw).Trim() | Should -Be 'ALT-LOG'
            (Test-Path -LiteralPath $oldZip) | Should -Be $true
            (@(Get-ChildItem -LiteralPath $sandboxPath -Filter 'WinMaintenance_*a.log' -File).Count) | Should -Be 0

            # Genau ein neues Log mit dem Schema Jahr-Monat-Tag_Stunde-Minute.
            $newLogs = @(Get-ChildItem -LiteralPath $sandboxPath -Filter 'WinMaintenance_*.log' -File |
                    Where-Object { $_.Name -ne 'WinMaintenance_2000-01-01_00-00.log' })
            $newLogs.Count | Should -Be 1
            $newLogs[0].Name | Should -Match '^WinMaintenance_\d{4}-\d{2}-\d{2}_\d{2}-\d{2}\.log$'

            # Die Kopfzeile nennt die Skriptversion aus dem Modulmanifest.
            $logText = Get-Content -LiteralPath $newLogs[0].FullName -Raw
            $logText | Should -Match 'Windows-Wartung V\d+\.\d+\.\d+ gestartet'
            $manifestVersion = [string](Import-PowerShellDataFile -LiteralPath (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1')).ModuleVersion
            $logText | Should -Match ("Windows-Wartung V{0} gestartet" -f [regex]::Escape($manifestVersion))

            # Die neue ZIP enthaelt den uebernommenen Altbestand; das alte
            # Verzeichnis ist danach entfernt.
            $newZip = [IO.Path]::ChangeExtension($newLogs[0].FullName, '.zip')
            (Test-Path -LiteralPath $newZip) | Should -Be $true
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'WinMaintenance_Diagnose')) | Should -Be $false

            Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
            $zipArchive = [IO.Compression.ZipFile]::OpenRead($newZip)
            try {
                $zipNames = @($zipArchive.Entries | ForEach-Object { $_.FullName })
                (@($zipNames | Where-Object { $_ -match '^Altbestand_WinMaintenance_Diagnose[\\/]2026-11-16_12-00-00_Test\.zip$' }).Count) | Should -Be 1
            }
            finally {
                $zipArchive.Dispose()
            }

            # Die alte ZIP behaelt ihren Inhalt.
            $oldArchive = [IO.Compression.ZipFile]::OpenRead($oldZip)
            try {
                $oldNames = @($oldArchive.Entries | ForEach-Object { $_.FullName })
                (@($oldNames | Where-Object { $_ -match '^Altbestand_Frueher[\\/]alt\.txt$' }).Count) | Should -Be 1
            }
            finally {
                $oldArchive.Dispose()
            }
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

}

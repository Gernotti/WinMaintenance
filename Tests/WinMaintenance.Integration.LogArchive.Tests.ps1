# Szenario des Integrationstests fuer Scripts\WinMaintenance.ps1 (Pester 6).
# Bestehendes Tageslog wird als a/b archiviert und UTF-16 nach UTF-8 gewandelt.
# Gemeinsamer Wrapper: WinMaintenance.Integration.Helper.ps1. Eigene Datei
# je Szenario, damit Tools\Invoke-TestsParallel.ps1 die Faelle parallel ausfuehren kann.

BeforeAll {
    . (Join-Path $PSScriptRoot 'WinMaintenance.Integration.Helper.ps1')
}

Describe 'Gesamtskript Scripts\WinMaintenance.ps1 (Integration)' {

    It 'archiviert eine bestehende Tageslogdatei als a/b und wandelt UTF-16 nach UTF-8' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile

            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -SeedExistingLog *> $stdoutFile

            $dateSuffix = Get-Date -Format 'yyyy-MM-dd'
            $baseFile = Join-Path $sandboxPath ("WinMaintenance_{0}.log" -f $dateSuffix)
            $archiveA = Join-Path $sandboxPath ("WinMaintenance_{0}a.log" -f $dateSuffix)
            $archiveB = Join-Path $sandboxPath ("WinMaintenance_{0}b.log" -f $dateSuffix)

            # Basisdatei enthaelt den neuen Lauf, Archives a und b bleiben erhalten.
            (Test-Path -LiteralPath $baseFile) | Should -Be $true
            (Test-Path -LiteralPath $archiveA) | Should -Be $true
            (Test-Path -LiteralPath $archiveB) | Should -Be $true

            # Die Kopfzeile nennt die Skriptversion aus dem Modulmanifest.
            $logText = Get-Content -LiteralPath $baseFile -Raw
            $logText | Should -Match 'Windows-Wartung V\d+\.\d+\.\d+ gestartet'
            $manifestVersion = [string](Import-PowerShellDataFile -LiteralPath (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1')).ModuleVersion
            $logText | Should -Match ("Windows-Wartung V{0} gestartet" -f [regex]::Escape($manifestVersion))
            (Get-Content -LiteralPath $archiveA -Raw) | Should -Match 'ALT-LOG-A'
            (Get-Content -LiteralPath $archiveB -Raw) | Should -Match 'ALT-LOG'

            # Das vormals UTF-16-Log liegt als UTF-8 mit BOM im Archiv.
            $archiveBytes = [IO.File]::ReadAllBytes($archiveB)
            ($archiveBytes[0] -eq 0xEF -and $archiveBytes[1] -eq 0xBB -and $archiveBytes[2] -eq 0xBF) | Should -Be $true

            # Die Begleit-ZIP wandert mit demselben Suffix wie das Log.
            $archiveZip = Join-Path $sandboxPath ("WinMaintenance_{0}b.zip" -f $dateSuffix)
            (Test-Path -LiteralPath $archiveZip) | Should -Be $true
            (Test-Path -LiteralPath (Join-Path $sandboxPath ("WinMaintenance_{0}.zip" -f $dateSuffix))) | Should -Be $false

            # Der Altbestand wurde uebernommen und das alte Verzeichnis entfernt.
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'WinMaintenance_Diagnose')) | Should -Be $false
            Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
            $zipArchive = [IO.Compression.ZipFile]::OpenRead($archiveZip)
            try {
                $zipNames = @($zipArchive.Entries | ForEach-Object { $_.FullName })
                (@($zipNames | Where-Object { $_ -match '^Altbestand_WinMaintenance_Diagnose[\\/]2026-11-16_12-00-00_Test\.zip$' }).Count) | Should -Be 1
                (@($zipNames | Where-Object { $_ -match '^Altbestand_Frueher[\\/]alt\.txt$' }).Count) | Should -Be 1
            }
            finally {
                $zipArchive.Dispose()
            }
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

}

# Szenario des Integrationstests fuer Scripts\WinMaintenance.ps1 (Pester 6).
# Ein Schrittfehler erzeugt genau ein Diagnose-Paket neben dem Log.
# Gemeinsamer Wrapper: WinMaintenance.Integration.Helper.ps1. Eigene Datei
# je Szenario, damit Tools\Invoke-TestsParallel.ps1 die Faelle parallel ausfuehren kann.

BeforeAll {
    . (Join-Path $PSScriptRoot 'WinMaintenance.Integration.Helper.ps1')
}

Describe 'Gesamtskript Scripts\WinMaintenance.ps1 (Integration)' {

    It 'legt bei einem Schrittfehler genau ein Diagnose-Paket neben dem Log ab' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -FailSfc -Diagnostics *> $stdoutFile

            $stdout = Get-Content -LiteralPath $stdoutFile -Raw
            $stdout | Should -Match 'Diagnose-Paket:'

            # Genau eine ZIP neben dem Tageslog, kein extra Diagnoseverzeichnis.
            $dateSuffix = Get-Date -Format 'yyyy-MM-dd'
            $zipPath = Join-Path $sandboxPath ("WinMaintenance_{0}.zip" -f $dateSuffix)
            (Test-Path -LiteralPath $zipPath) | Should -Be $true
            (@(Get-ChildItem -LiteralPath $sandboxPath -Filter '*.zip' -ErrorAction SilentlyContinue).Count) | Should -Be 1
            (Test-Path -LiteralPath (Join-Path $sandboxPath 'WinMaintenance_Diagnose')) | Should -Be $false

            Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
            $archive = [IO.Compression.ZipFile]::OpenRead($zipPath)
            try {
                $names = @($archive.Entries | ForEach-Object { $_.FullName })
                ($names -contains 'tageslog.txt') | Should -Be $true
                # Beide SFC-Runden schlagen fehl: je ein Abschnittsordner.
                (@($names | Where-Object { $_ -match '[/\\]zusammenfassung\.txt$' }).Count) | Should -Be 2
                (@($names | Where-Object { $_ -match 'SFC' -and $_ -match '[/\\]zusammenfassung\.txt$' }).Count) | Should -Be 2
                (@($names | Where-Object { $_ -match '[/\\]schritt-ausgabe\.txt$' }).Count) | Should -Be 2
            }
            finally {
                $archive.Dispose()
            }

            $rows = @(Get-Content -LiteralPath $eventLogFile)
            (@($rows | Where-Object { ($_ -split '\|')[0] -eq '2004' }).Count) | Should -Be 1
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

}

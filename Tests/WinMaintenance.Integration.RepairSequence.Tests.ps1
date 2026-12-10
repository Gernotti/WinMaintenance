# Integrationstest: Der zweite SFC-Durchlauf startet nur nach einer Reparatur.
# Geschrieben fuer Pester 6.
#
# Der Wrapper liefert wahlweise eine SFC-Reparatur oder einen reparierbaren
# Komponentenspeicher. In beiden Faellen muss SFC 2 laufen; ohne Reparatur
# entfaellt er (eigenes Szenario in WinMaintenance.Integration.SfcFailure).

BeforeAll {
    . (Join-Path $PSScriptRoot 'WinMaintenance.Integration.Helper.ps1')
}

Describe 'SFC-Reparaturfolge (Integration)' {

    It 'startet SFC 2 nach einer erfolgreichen SFC-Reparatur' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -MockSfcRepair *> $stdoutFile

            $rows = @(Get-Content -LiteralPath $eventLogFile)
            $ids = @($rows | ForEach-Object { (($_ -split '\|')[0]) })
            ($ids | Where-Object { $_ -eq '10400' } | Measure-Object).Count | Should -Be 1

            $logFile = @(Get-ChildItem -LiteralPath $sandboxPath -Filter 'WinMaintenance_*.log' -File)[0]
            $logContent = Get-Content -LiteralPath $logFile.FullName -Raw
            $logContent | Should -Match 'SFC-Ergebnis: Repaired'
            $logContent | Should -Match '=== SFC \(zweiter Durchlauf\) \|'

            $stdout = Get-Content -LiteralPath $stdoutFile -Raw
            $stdout | Should -Match 'SFC \(zweiter Durchlauf\) in [\d.,]+ Sekunden abgeschlossen'
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'startet SFC 2 nach einer erfolgreichen DISM-Reparatur' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -MockDismRepair *> $stdoutFile

            $rows = @(Get-Content -LiteralPath $eventLogFile)
            $ids = @($rows | ForEach-Object { (($_ -split '\|')[0]) })
            ($ids | Where-Object { $_ -eq '10400' } | Measure-Object).Count | Should -Be 1

            $logFile = @(Get-ChildItem -LiteralPath $sandboxPath -Filter 'WinMaintenance_*.log' -File)[0]
            $logContent = Get-Content -LiteralPath $logFile.FullName -Raw
            $logContent | Should -Match 'DISM-Ergebnis: Repaired'
            $logContent | Should -Match '=== SFC \(zweiter Durchlauf\) \|'

            $stdout = Get-Content -LiteralPath $stdoutFile -Raw
            $stdout | Should -Match 'SFC \(zweiter Durchlauf\) in [\d.,]+ Sekunden abgeschlossen'
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

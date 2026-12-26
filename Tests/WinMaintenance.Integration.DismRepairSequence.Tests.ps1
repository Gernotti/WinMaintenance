# Integrationstest: Der zweite SFC-Durchlauf startet nach einer DISM-Reparatur.
# Geschrieben fuer Pester 6.
#
# Der Wrapper liefert einen reparierbaren Komponentenspeicher. Das
# SFC-Szenario liegt in WinMaintenance.Integration.RepairSequence.Tests.ps1,
# damit beide Wartungslaeufe parallel ausgefuehrt werden koennen; ohne
# Reparatur entfaellt SFC 2 (eigenes Szenario in
# WinMaintenance.Integration.SfcFailure).

BeforeAll {
    . (Join-Path $PSScriptRoot 'WinMaintenance.Integration.Helper.ps1')
}

Describe 'DISM-Reparaturfolge (Integration)' {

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
            $startMessages = @($rows | Where-Object { (($_ -split '\|')[0]) -eq '10100' } | ForEach-Object { [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String((($_ -split '\|')[2]))) })
            ($startMessages -contains 'SFC (zweiter Durchlauf) gestartet.') | Should -Be $true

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

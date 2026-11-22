# Szenario des Integrationstests fuer Scripts\WinMaintenance.ps1 (Pester 6).
# Bei HDD-Mock laeuft die Defragmentierung und steht im Tageslog.
# Gemeinsamer Wrapper: WinMaintenance.Integration.Helper.ps1. Eigene Datei
# je Szenario, damit Tools\Invoke-TestsParallel.ps1 die Faelle parallel ausfuehren kann.

BeforeAll {
    . (Join-Path $PSScriptRoot 'WinMaintenance.Integration.Helper.ps1')
}

Describe 'Gesamtskript Scripts\WinMaintenance.ps1 (Integration)' {

    It 'defragmentiert bei HDD-Mock und protokolliert die Tagesdatei' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile

            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -Hdd *> $stdoutFile

            $rows = @(Get-Content -LiteralPath $eventLogFile -ErrorAction SilentlyContinue)
            $ids = @($rows | ForEach-Object { (($_ -split '\|')[0]) })
            $types = @($rows | ForEach-Object { (($_ -split '\|')[1]) })

            $startIds = Get-StepEventIdSet -Offset 0
            $completeIds = @(Get-StepEventIdSet -Offset 1) + @(Get-StepEventIdSet -Offset 2)
            (($ids | Where-Object { $startIds -contains $_ }) | Measure-Object).Count   | Should -Be 24
            (($ids | Where-Object { $completeIds -contains $_ }) | Measure-Object).Count   | Should -Be 24
            (($types | Where-Object { $_ -eq 'Error' }) | Measure-Object).Count | Should -Be 0

            $summaryRow = $rows | Where-Object { (($_ -split '\|')[0]) -eq '1999' } | Select-Object -First 1
            $summaryMsg = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($summaryRow -split '\|')[2]))
            $summaryMsg | Should -Match '^Vollwartung ohne Fehler abgeschlossen in '

            $logFiles = @(Get-ChildItem -LiteralPath $sandboxPath -Filter 'WinMaintenance_*.log' -File)
            $logFiles.Count | Should -Be 1
            $logContent = Get-Content -LiteralPath $logFiles[0].FullName -Raw
            $logContent | Should -Match 'Defragmentierung: C: \(HDD\)'
            $logContent | Should -Not -Match 'Retrim: C: \(SSD\)'
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

}

# Integrationstest: aktiver Windows-Servicing-Stack deaktiviert SFC und DISM.
# Geschrieben fuer Pester 6.
#
# Der Test nutzt denselben Sandkasten wie WinMaintenance.Integration.AllSteps:
# alle systemveraendernden Kommandos sind im Wrapper ersetzt. Ueber
# -ServicingActive meldet der Vorab-Test Get-ServicingState den aktiven Fall,
# ohne echte Prozesse oder CBS-Schluessel zu lesen.

BeforeAll {
    . (Join-Path $PSScriptRoot 'WinMaintenance.Integration.Helper.ps1')
}

Describe 'Servicing-Sperre (Integration)' {

    It 'deaktiviert SFC, DISM und SFC 2 und protokolliert EventID 2018' {
        $runDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $runDir | Out-Null
        try {
            $sandboxPath = Join-Path $runDir 'sandbox'
            $wrapperPath = Join-Path $runDir 'wrapper.ps1'
            $eventLogFile = Join-Path $runDir 'events.txt'
            $stdoutFile = Join-Path $runDir 'stdout.txt'

            Export-MaintenanceTestWrapper -WrapperPath $wrapperPath -SandboxPath $sandboxPath -EventLogFile $eventLogFile

            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $wrapperPath -ServicingActive *> $stdoutFile

            $rows = @(Get-Content -LiteralPath $eventLogFile -ErrorAction SilentlyContinue)
            $ids = @($rows | ForEach-Object { (($_ -split '\|')[0]) })
            $types = @($rows | ForEach-Object { (($_ -split '\|')[1]) })

            # 24 gestartete Schritte (inkl. Linux-Systeme und AV- und
            # Spyware-Definitionen); Abschluss- und Uebersprung-Ereignisse
            # zusaetzlich fuer SFC, DISM, SFC 2, WinSxS, WSL und Remote Linux (TUI).
            $startIds = Get-StepEventIdSet -Offset 0
            $completeIds = @(Get-StepEventIdSet -Offset 1) + @(Get-StepEventIdSet -Offset 2)
            (($ids | Where-Object { $startIds -contains $_ }) | Measure-Object).Count | Should -Be 24
            (($ids | Where-Object { $completeIds -contains $_ }) | Measure-Object).Count | Should -Be 31
            (($ids | Where-Object { $_ -eq '2018' }) | Measure-Object).Count | Should -Be 1
            (($types | Where-Object { $_ -eq 'Error' }) | Measure-Object).Count | Should -Be 0

            $summaryRow = $rows | Where-Object { (($_ -split '\|')[0]) -eq '1999' } | Select-Object -First 1
            $summaryMsg = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String(($summaryRow -split '\|')[2]))
            $summaryMsg | Should -Match '^Vollwartung ohne Fehler abgeschlossen in '

            $logFile = @(Get-ChildItem -LiteralPath $sandboxPath -Filter 'WinMaintenance_*.log' -File)[0]
            $logContent = Get-Content -LiteralPath $logFile.FullName -Raw
            $logContent | Should -Match ([regex]::Escape('--- Vorabpruefungen ---'))
            $logContent | Should -Match ([regex]::Escape('--- Vorabpruefungszeiten ---'))
            $logContent | Should -Match 'Vorabpruefung Servicing-Status: \d+\.\d ms'
            $logContent | Should -Match 'Vorabpruefung Konfiguration laden: \d+\.\d ms'
            $logContent | Should -Match 'Vorabpruefung Gesamt bis Vorabpruefungsende: \d+\.\d ms'
            $logContent | Should -Match 'Windows-Servicing: aktiv'
            $logContent | Should -Match 'SFC ScanNow uebersprungen: Windows-Servicing ist aktiv'
            $logContent | Should -Match 'DISM RestoreHealth uebersprungen: Windows-Servicing ist aktiv'
            $logContent | Should -Match 'SFC \(zweiter Durchlauf\) uebersprungen: Windows-Servicing ist aktiv'
            $logContent | Should -Match 'DISM WinSxS-Bereinigung uebersprungen: Windows-Servicing ist aktiv'
            $logContent | Should -Not -Match ([regex]::Escape('=== SFC ScanNow |'))

            $stdout = Get-Content -LiteralPath $stdoutFile -Raw
            $stdout | Should -Match 'SFC ScanNow, DISM RestoreHealth, der zweite SFC-Durchlauf und die DISM WinSxS-Bereinigung sind fuer diesen Lauf deaktiviert'
            $stdout | Should -Not -Match 'SFC ScanNow in [\d.,]+ Sekunden abgeschlossen'
        }
        finally {
            Remove-Item -LiteralPath $runDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

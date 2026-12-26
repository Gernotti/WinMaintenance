function Invoke-ComponentStoreCleanup {
    <#
    .SYNOPSIS
        Bereinigt den Windows-Komponentenspeicher (WinSxS).

    .DESCRIPTION
        Ruft 'DISM /Online /Cleanup-Image /StartComponentCleanup' auf. Der
        Vorgang entfernt abgeloeste Komponenten und verkleinert den
        Komponentenspeicher. Er ist nicht rueckgaengig zu machen: Nach dem
        Lauf lassen sich bereits installierte Updates moeglicherweise nicht
        mehr deinstallieren. Deshalb ist der Schritt im TUI standardmaessig
        deaktiviert und laeuft nur auf ausdrueckliche Auswahl.

        Der Windows-eigene geplante Task wartet vor dem Entfernen ueblicherweise
        30 Tage; dieser direkte Aufruf ueberspringt diese Karenzzeit.

    .EXAMPLE
        Invoke-ComponentStoreCleanup
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    try {
        $stopwatch = Start-MaintenanceStep -StepId 13 -Name 'DISM WinSxS-Bereinigung'

        $proceed = $PSCmdlet.ShouldProcess('Komponentenspeicher', 'DISM /Online /Cleanup-Image /StartComponentCleanup')
        if ($proceed) {
            Write-MaintenanceLogSection -Name 'DISM WinSxS-Bereinigung'
            $cleanupProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
            Write-MaintenanceLogSection -Name 'Komponentenspeicher' | Out-Null
            Write-NativeCommandOutput -FilePath (Resolve-SystemToolPath -Name 'DISM') `
                -ArgumentList @('/Online', '/Cleanup-Image', '/StartComponentCleanup') | Out-Null
            $nativeExitCode = 0
            if (Test-Path variable:LASTEXITCODE) { $nativeExitCode = [int]$LASTEXITCODE }

            if ($nativeExitCode -ne 0) {
                $message = "DISM StartComponentCleanup meldete Exit-Code $nativeExitCode."
                $message | Write-MaintenanceLogOutput | Out-Null
                Write-MaintenanceStepOutcome -Name 'Komponentenspeicher' -Status 'gescheitert' -Reason $message -ElapsedSeconds $cleanupProgressWatch.Elapsed.TotalSeconds | Out-Null
                throw $message
            }

            $summary = 'DISM WinSxS-Bereinigung: erfolgreich abgeschlossen (Exit-Code 0).'
            $summary | Write-MaintenanceLogOutput | Out-Null
            Write-MaintenanceStepOutcome -Name 'Komponentenspeicher' -Status 'erledigt' -ElapsedSeconds $cleanupProgressWatch.Elapsed.TotalSeconds | Out-Null
        }

        if ($proceed) {
            Complete-MaintenanceStep -StepId 13 -Name 'DISM WinSxS-Bereinigung' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -StepId 13 -Name 'DISM WinSxS-Bereinigung' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'DISM WinSxS-Bereinigung' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "DISM WinSxS-Bereinigung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 13 -Kind Error) -Type Error
        throw
    }
}

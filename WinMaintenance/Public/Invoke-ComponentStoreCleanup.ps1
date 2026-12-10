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
        $stopwatch = Start-MaintenanceStep -StepId 8 -Name 'DISM Komponentenspeicherbereinigung'

        $proceed = $PSCmdlet.ShouldProcess('Komponentenspeicher', 'DISM /Online /Cleanup-Image /StartComponentCleanup')
        if ($proceed) {
            Write-MaintenanceLogSection -Name 'DISM Komponentenspeicherbereinigung'
            Write-NativeCommandOutput -FilePath (Resolve-SystemToolPath -Name 'DISM') `
                -ArgumentList @('/Online', '/Cleanup-Image', '/StartComponentCleanup') | Out-Null
            $nativeExitCode = 0
            if (Test-Path variable:LASTEXITCODE) { $nativeExitCode = [int]$LASTEXITCODE }

            if ($nativeExitCode -ne 0) {
                $message = "DISM StartComponentCleanup meldete Exit-Code $nativeExitCode."
                $message | Write-MaintenanceLogOutput | Out-Null
                throw $message
            }

            $summary = 'DISM Komponentenspeicherbereinigung: erfolgreich abgeschlossen (Exit-Code 0).'
            $summary | Write-MaintenanceLogOutput | Out-Null
        }

        if ($proceed) {
            Complete-MaintenanceStep -StepId 8 -Name 'DISM Komponentenspeicherbereinigung' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -StepId 8 -Name 'DISM Komponentenspeicherbereinigung' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'DISM Komponentenspeicherbereinigung' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "DISM Komponentenspeicherbereinigung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 8 -Kind Error) -Type Error
        throw
    }
}

function Initialize-MaintenanceEventLog {
    <#
    .SYNOPSIS
        Stellt die EventLog-Quelle der Wartung bereit.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Legt die in der Modulkonfiguration
        definierte EventLog-Quelle an, falls sie noch nicht existiert. Die
        Pruefung kann ohne erhoehte Rechte fehlschlagen; in diesem Fall wird
        die Quelle nicht veraendert.

    .EXAMPLE
        Initialize-MaintenanceEventLog
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    try {
        if (-not [System.Diagnostics.EventLog]::SourceExists($script:MaintenanceEventSource)) {
            if ($PSCmdlet.ShouldProcess($script:MaintenanceEventSource, 'EventLog-Quelle anlegen')) {
                New-EventLog -LogName $script:MaintenanceEventLog -Source $script:MaintenanceEventSource
            }
        }
    }
    catch {
        Write-Warning "EventLog-Quelle '$($script:MaintenanceEventSource)' konnte nicht geprueft werden: $($_.Exception.Message)"
    }
}

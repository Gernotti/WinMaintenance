function New-MaintenanceLogDirectory {
    <#
    .SYNOPSIS
        Erstellt das Logverzeichnis der Wartung.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Legt das in der Modulkonfiguration
        definierte Logverzeichnis an, falls es nicht existiert, und gibt den
        Pfad zurueck.

    .EXAMPLE
        $logPath = New-MaintenanceLogDirectory
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    if (-not (Test-Path -LiteralPath $script:MaintenanceLogPath)) {
        if ($PSCmdlet.ShouldProcess($script:MaintenanceLogPath, 'Logverzeichnis anlegen')) {
            New-Item -ItemType Directory -Force -Path $script:MaintenanceLogPath | Out-Null
        }
    }

    return $script:MaintenanceLogPath
}

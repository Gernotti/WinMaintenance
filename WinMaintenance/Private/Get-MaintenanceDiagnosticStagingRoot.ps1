function Get-MaintenanceDiagnosticStagingRoot {
    <#
    .SYNOPSIS
        Liefert den Staging-Ordner fuer die Diagnose-Abschnitte des Laufs.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Die bei Fehlern und Timeouts
        entstehenden Diagnoseinformationen werden zunaechst als ein
        Unterordner je Abschnitt im Staging gesammelt. Am Laufende fasst
        Complete-MaintenanceDiagnosticArchive alles zu einer einzigen ZIP
        neben dem Tageslog zusammen.

        Der Staging-Ordner liegt im temporaeren Arbeitsverzeichnis des Laufs
        ('temp_WinMaintenance') und traegt eine GUID, damit zwei Laeufe
        einander nicht in die Quere kommen. Er wird beim ersten Zugriff
        angelegt und am Laufende wieder entfernt.

    .EXAMPLE
        $root = Get-MaintenanceDiagnosticStagingRoot

    .OUTPUTS
        System.String (vollstaendiger Pfad des Staging-Ordners).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if ([string]::IsNullOrWhiteSpace($script:MaintenanceDiagnosticStagingRoot)) {
        $script:MaintenanceDiagnosticStagingRoot = Join-Path (Get-MaintenanceTempRoot) (
            'WinMaintenance_Diagnose_' + [guid]::NewGuid().ToString('N'))
    }

    if (-not (Test-Path -LiteralPath $script:MaintenanceDiagnosticStagingRoot)) {
        New-Item -ItemType Directory -Path $script:MaintenanceDiagnosticStagingRoot -Force | Out-Null
    }

    return $script:MaintenanceDiagnosticStagingRoot
}

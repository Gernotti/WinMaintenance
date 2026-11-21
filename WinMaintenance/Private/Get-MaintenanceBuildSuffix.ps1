function Get-MaintenanceBuildSuffix {
    <#
    .SYNOPSIS
        Liefert die Build-Kennung der geladenen Modulvariante.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Das Deploy-Bundle enthaelt dieselbe
        ModuleVersion wie das Repository, laeuft aber als Single-File-Variante.
        Damit Log und TUI beide unterscheidbar bleiben, traegt die
        Versionsanzeige dort die Endung 'sf' (z. B. '0.36.6sf').

        Erkannt wird das Bundle am Modulordner '.module', den
        'Build/Build-Deploy.ps1' beim Extrahieren anlegt. Im Repository lautet
        der Modulordner 'WinMaintenance' und die Kennung bleibt leer.

        Die ModuleVersion im Manifest bleibt unveraendert: Sie muss ein
        gueltiger System.Version-Wert sein und dient dem Bundle weiterhin als
        Schluessel fuer die Extraktion.

    .PARAMETER ModuleRoot
        Optional: zu pruefender Modulordner. Ohne Angabe die Wurzel des
        geladenen Moduls.

    .OUTPUTS
        String - 'sf' im Deploy-Bundle, sonst ein leerer String.

    .EXAMPLE
        $moduleVersion = "$moduleVersion$(Get-MaintenanceBuildSuffix)"
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$ModuleRoot
    )

    if ([string]::IsNullOrWhiteSpace($ModuleRoot)) {
        $ModuleRoot = $script:MaintenanceModuleRoot
    }
    if ([string]::IsNullOrWhiteSpace($ModuleRoot)) {
        return ''
    }

    $leaf = Split-Path -Leaf ($ModuleRoot.TrimEnd([char[]]@('\', '/')))
    if ($leaf -eq '.module') {
        return 'sf'
    }
    return ''
}

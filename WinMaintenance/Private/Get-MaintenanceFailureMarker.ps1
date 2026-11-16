function Get-MaintenanceFailureMarker {
    <#
    .SYNOPSIS
        Liefert die Markerzeile fuer Fehlermeldungen aus Kindprozessen.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Kindprozesse (erhoehte oder
        de-elevierte Wartungsschritte) schreiben ihre Fehlermeldung mit diesem
        Praefix auf die Standardfehlerausgabe. Der aufrufende Prozess erkennt
        daran die Zeile, die er in der Konsole anzeigen soll, ohne die
        formatierte PowerShell-Fehlerausgabe auszuwerten.

    .EXAMPLE
        Get-MaintenanceFailureMarker

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    return '##WM-FAILURE##'
}

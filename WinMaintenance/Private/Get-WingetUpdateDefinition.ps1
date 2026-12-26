function Get-WingetUpdateDefinition {
    <#
    .SYNOPSIS
        Liefert die ausgewaehlten Programme fuer das Update ueber winget.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Die Liste enthaelt ausschliesslich
        Programme aus dem Programm-Inventar, die in der Spalte Entscheidung
        mit WAHR markiert und der Rubrik 'sinnvoll automatisierbar'
        zugeordnet wurden. Jeder Eintrag nennt den Anzeigenamen, die
        winget-ID und die Prozessnamen, bei deren laufendem Prozess das
        Update uebersprungen wird.

        Weitere Programme werden nur nach ausdruecklicher Freigabe ergaenzt.
        'Update-WingetApplication' muss dafuer nicht angepasst werden.

        Im Integrationstest (WINMAINTENANCE_TEST_WINGET_APPS=1) wird eine
        leere Liste geliefert, damit der Sandkasten keine echten Updates
        anstoesst.

    .EXAMPLE
        Get-WingetUpdateDefinition

    .OUTPUTS
        PSCustomObject[] mit Name, WingetId und ProcessNames.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param()

    if ($env:WINMAINTENANCE_TEST_WINGET_APPS -eq '1') {
        return @()
    }

    return @(Get-AdditionalProgramDefinition)
}

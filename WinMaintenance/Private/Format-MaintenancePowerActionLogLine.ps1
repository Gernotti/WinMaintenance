function Format-MaintenancePowerActionLogLine {
    <#
    .SYNOPSIS
        Formuliert die Logzeile fuer den Abschluss-Shutdown oder -Neustart.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liefert einen Satz fuer das Tageslog,
        der Wunsch, Zeitpunkt und den tatsaechlichen Befehl nennt, z. B.:

        Auf Benutzerwunsch wird der Rechner 1 Minute nach Wartungsabschluss
        heruntergefahren (shutdown /s /t 60 /c "WinMaintenance abgeschlossen.").

        Fuer einen Neustart lautet die Zeile analog mit '/r' und
        'neu gestartet'. Der Satz steht im Log direkt vor der Zeile des
        Diagnose-Pakets, damit der Lauf am naechsten Tag auch ohne
        Konsolenausgabe nachvollziehbar bleibt.

    .PARAMETER Action
        'Shutdown' fuer Herunterfahren, 'Reboot' fuer Neustart.

    .PARAMETER DelaySeconds
        Verzoegerung vor der Aktion in Sekunden. 60 wird als '1 Minute'
        formuliert, 0 als 'sofort', alles andere in Sekunden.

    .PARAMETER Comment
        Kommentar, den Windows im Ereignisprotokoll zum Herunterfahren notiert.

    .OUTPUTS
        String - fertige Logzeile.

    .EXAMPLE
        Format-MaintenancePowerActionLogLine -Action Shutdown

    .EXAMPLE
        Format-MaintenancePowerActionLogLine -Action Reboot -DelaySeconds 120
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Shutdown', 'Reboot')]
        [string]$Action,

        [ValidateRange(0, 315360000)]
        [int]$DelaySeconds = 60,

        [string]$Comment = 'WinMaintenance abgeschlossen.'
    )

    $option = if ($Action -eq 'Shutdown') { '/s' } else { '/r' }
    $verb = if ($Action -eq 'Shutdown') { 'heruntergefahren' } else { 'neu gestartet' }
    $delayText = if ($DelaySeconds -eq 0) {
        'sofort'
    }
    elseif ($DelaySeconds -eq 60) {
        '1 Minute'
    }
    else {
        "$DelaySeconds Sekunden"
    }

    $command = 'shutdown {0} /t {1} /c "{2}"' -f $option, $DelaySeconds, $Comment

    return "Auf Benutzerwunsch wird der Rechner $delayText nach Wartungsabschluss $verb ($command)."
}

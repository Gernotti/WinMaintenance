function Format-MaintenanceInvocationContext {
    <#
    .SYNOPSIS
        Formatiert den urspruenglichen Aufrufkontext fuer Logkopf und Vorabpruefung.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Der Aufrufkontext wird beim
        Selbst-Neustart per UAC oder beim Neustart mit der bevorzugten
        PowerShell-Engine als interner Parameter an den neuen Prozess
        uebergeben. Ohne Uebergabe leitet die Funktion den Kontext aus dem
        effektiven Rechtekontext ab, damit auch ein direkt erhoeht gestarteter
        Lauf eine eindeutige Zeile erhaelt.

        Die Ausgabe beginnt nicht mit 'Aufruf:'; das Praefix setzt der
        Aufrufer. So kann dieselbe Zeile im Logkopf und in der Vorabpruefung
        verwendet werden.

    .PARAMETER Context
        Intern uebergebener Kontext: 'unelevated-uac', 'elevated',
        'restricted', 'uac-cancelled' oder 'uac-failed'. Ein leerer oder
        unbekannter Wert wird aus den folgenden Schaltern abgeleitet.

    .PARAMETER Elevated
        Der laufende Prozess besitzt Administratorrechte.

    .PARAMETER Restricted
        Der eingeschraenkte Benutzermodus ist aktiv (-SkipElevation).

    .EXAMPLE
        Format-MaintenanceInvocationContext -Context 'unelevated-uac'
        # liefert 'ohne Administratorrechte gestartet, per UAC neu gestartet'

    .EXAMPLE
        Format-MaintenanceInvocationContext -Context '' -Elevated $true
        # liefert 'erhoeht (Herkunft nicht uebergeben)'

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0)]
        [string]$Context = '',

        [bool]$Elevated = $false,

        [bool]$Restricted = $false
    )

    $text = switch ($Context.Trim().ToLowerInvariant()) {
        'unelevated-uac' {
            'ohne Administratorrechte gestartet, per UAC neu gestartet'
        }
        'elevated' {
            'bereits mit Administratorrechten gestartet'
        }
        'restricted' {
            'eingeschraenkt ohne UAC (-SkipElevation)'
        }
        'uac-cancelled' {
            'ohne Administratorrechte gestartet, UAC abgebrochen'
        }
        'uac-failed' {
            'ohne Administratorrechte gestartet, UAC-Erhoehung fehlgeschlagen'
        }
        default {
            if ($Elevated) {
                'erhoeht (Herkunft nicht uebergeben)'
            }
            elseif ($Restricted) {
                'eingeschraenkt ohne UAC (Herkunft nicht uebergeben)'
            }
            else {
                'nicht erhoeht (Herkunft nicht uebergeben)'
            }
        }
    }

    return $text
}

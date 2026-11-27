function ConvertTo-MaintenanceLogText {
    <#
    .SYNOPSIS
        Wandelt Werkzeugausgabe in protokollierbaren Text um.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Uebersetzt die Objekte, die
        PowerShell aus der Ausgabe eines externen Werkzeugs liefert, in eine
        Logzeile.

        Hintergrund (Lauf 26.11.2026, Conda): In Windows PowerShell 5.1
        erzeugt jede native stderr-Zeile einen ErrorRecord. Bei leeren Zeilen
        ist dessen Meldung leer; 'ToString()' liefert dann nur den Typnamen
        'System.Management.Automation.RemoteException'. Im Tageslog standen
        dadurch drei Typnamen statt der Fehlermeldung. Diese Funktion nutzt
        deshalb Exception.Message und faellt auf TargetObject zurueck, bevor
        sie auf ToString() ausweicht.

        Enthaltene \uXXXX-Sequenzen werden ueber ConvertFrom-EscapedUnicodeText
        aufgeloest (beobachtet bei conda/rattler).

    .PARAMETER InputObject
        Objekt aus der Werkzeugausgabe: ErrorRecord, Exception, Zeichenkette
        oder ein beliebiges anderes Objekt.

    .EXAMPLE
        $output | ForEach-Object { ConvertTo-MaintenanceLogText -InputObject $_ }

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $false, ValueFromPipeline = $true)]
        [AllowNull()]
        [object]$InputObject
    )

    process {
        if ($null -eq $InputObject) {
            return ''
        }

        if ($InputObject -is [System.Management.Automation.ErrorRecord]) {
            $text = $InputObject.Exception.Message
            if ([string]::IsNullOrEmpty($text)) {
                $text = [string]$InputObject.TargetObject
            }
            if ([string]::IsNullOrEmpty($text)) {
                return ''
            }
            return (ConvertFrom-EscapedUnicodeText -Text $text)
        }

        if ($InputObject -is [System.Exception]) {
            if ([string]::IsNullOrEmpty($InputObject.Message)) {
                return ''
            }
            return (ConvertFrom-EscapedUnicodeText -Text $InputObject.Message)
        }

        return (ConvertFrom-EscapedUnicodeText -Text ([string]$InputObject))
    }
}

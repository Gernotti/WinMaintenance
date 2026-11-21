function Invoke-MaintenancePowerAction {
    <#
    .SYNOPSIS
        Fordert Herunterfahren oder Neustart mit Verzoegerung an.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ruft 'shutdown.exe' mit '/s'
        (Herunterfahren) oder '/r' (Neustart) und der gewuenschten
        Verzoegerung auf.

        Die Option wird bewusst als einzelnes Argument uebergeben und NICHT
        gesplattet. Ein String wie '/s' ist keine Auflistung: Beim Splatting
        '@shutdownArgs' zerlegt PowerShell ihn zeichenweise und uebergibt '/'
        und 's'. shutdown.exe zeigt dann nur seine Hilfe an und fuehrt nichts
        aus - der Rechner bleibt an. Genau das war in 0.36.7 der Fall.

    .PARAMETER Action
        'Shutdown' fuer Herunterfahren, 'Reboot' fuer Neustart.

    .PARAMETER DelaySeconds
        Verzoegerung vor der Aktion in Sekunden (Standard 60). In dieser Zeit
        laesst sich der Vorgang mit 'shutdown /a' abbrechen.

    .PARAMETER Comment
        Kommentar, den Windows im Ereignisprotokoll zum Herunterfahren notiert.

    .PARAMETER FilePath
        Auszufuehrende Datei. Standard ist 'shutdown.exe' aus dem Suchpfad. Der
        Test uebergibt ein Hilfsprogramm, das die Argumente mitschreibt, damit
        kein echtes Herunterfahren ausgeloest wird.

    .OUTPUTS
        Integer - Exit-Code des Aufrufs (0 = angenommen).

    .EXAMPLE
        Invoke-MaintenancePowerAction -Action Shutdown

    .EXAMPLE
        Invoke-MaintenancePowerAction -Action Reboot -DelaySeconds 60 -Comment 'Wartung beendet.'
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Shutdown', 'Reboot')]
        [string]$Action,

        [ValidateRange(0, 315360000)]
        [int]$DelaySeconds = 60,

        [string]$Comment = 'WinMaintenance abgeschlossen.',

        [string]$FilePath = 'shutdown.exe'
    )

    # Einzelnes Argument, kein Splatting - siehe .DESCRIPTION.
    $option = if ($Action -eq 'Shutdown') { '/s' } else { '/r' }

    $output = & $FilePath $option '/t' $DelaySeconds '/c' $Comment 2>&1
    $exitCode = $LASTEXITCODE

    # Ausgaben von shutdown.exe (z. B. die Syntaxhilfe bei ungueltigen
    # Argumenten) nur bei Bedarf zeigen; sie gehoeren nicht in den
    # Rueckgabewert.
    foreach ($line in @($output)) {
        if ($null -ne $line) { Write-Verbose ([string]$line) }
    }

    return $exitCode
}

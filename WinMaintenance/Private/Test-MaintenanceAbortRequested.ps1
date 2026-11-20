function Test-MaintenanceAbortRequested {
    <#
    .SYNOPSIS
        Prueft, ob der Benutzer einen Abbruch angefordert hat.

    .DESCRIPTION
        Der Elternprozess schreibt die aktuelle Abbruchstufe in eine Datei,
        deren Pfad in der Umgebungsvariablen WINMAINTENANCE_ABORT_SIGNAL steht.
        Die Kindprozesse erben die Variable und lesen die Stufe an den
        Teilabschnitt-Grenzen. Ohne Signaldatei (z. B. in Tests oder bei einem
        direkten Funktionsaufruf) gilt kein Abbruch.

    .PARAMETER MinimumStage
        Kleinste Stufe, ab der abgebrochen werden soll. Standard 2: Stufe 1
        laesst den aktuellen Schritt zu Ende laufen; Stufe 2 ueberspringt die
        restlichen Teilabschnitte.

    .EXAMPLE
        if (Test-MaintenanceAbortRequested) { break }

    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [int]$MinimumStage = 2
    )

    $path = $env:WINMAINTENANCE_ABORT_SIGNAL
    if ([string]::IsNullOrWhiteSpace($path)) { return $false }

    try {
        if (-not (Test-Path -LiteralPath $path)) { return $false }
        $text = Get-Content -LiteralPath $path -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($text)) { return $false }
        return ([int]$text.Trim() -ge $MinimumStage)
    }
    catch {
        return $false
    }
}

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

        Ein Ueberspringen (Taste 'n') steht in der Datei unter
        WINMAINTENANCE_SKIP_SIGNAL. Es beendet nur den aktuellen Schritt und
        laesst die restlichen Unterpunkte entfallen; deshalb gilt es hier
        unabhaengig von MinimumStage als Abbruch der restlichen Teilabschnitte.
        Steht die Abbruchdatei auf einer Stufe ab 1, hat sie Vorrang: Ein
        Ueberspringen wird dann nicht ausgewertet (die beiden Modi schliessen
        sich gegenseitig aus; ein Wechsel setzt die alte Datei zuerst auf 0).

    .PARAMETER MinimumStage
        Kleinste Stufe, ab der abgebrochen werden soll. Standard 2: Stufe 1
        laesst den aktuellen Schritt zu Ende laufen; Stufe 2 ueberspringt die
        restlichen Teilabschnitte.

    .PARAMETER AbortSignalPath
        Pfad der Abbruchsignaldatei. Standard ist die Umgebungsvariable.

    .PARAMETER SkipSignalPath
        Pfad der Ueberspring-Signaldatei. Standard ist die Umgebungsvariable.

    .EXAMPLE
        if (Test-MaintenanceAbortRequested) { break }

    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [int]$MinimumStage = 2,

        [string]$AbortSignalPath = $env:WINMAINTENANCE_ABORT_SIGNAL,

        [string]$SkipSignalPath = $env:WINMAINTENANCE_SKIP_SIGNAL
    )

    # Die Abbruchdatei ist massgeblich: Sie steht bei einem Abbruch auf einer
    # Stufe ab 1 und wird beim Wechsel zu 'n' zuerst auf 0 gesetzt. Nur wenn
    # keine Abbruchstufe gesetzt ist, gilt ein Ueberspringen.
    $stage = Get-MaintenanceAbortStage -AbortSignalPath $AbortSignalPath
    if ($stage -gt 0) {
        return ($stage -ge $MinimumStage)
    }

    $skipPath = $SkipSignalPath
    if (-not [string]::IsNullOrWhiteSpace($skipPath)) {
        try {
            if (Test-Path -LiteralPath $skipPath) {
                $skipText = Get-Content -LiteralPath $skipPath -Raw -ErrorAction Stop
                $skipStage = 0
                if (-not [string]::IsNullOrWhiteSpace($skipText) -and
                    [int]::TryParse($skipText.Trim(), [ref]$skipStage) -and
                    $skipStage -ge 1) {
                    return $true
                }
            }
        }
        catch {
            # Ohne lesbare Signaldatei bleibt der Abbruchzustand massgeblich.
            Write-Verbose "Ueberspring-Signal nicht lesbar: $($_.Exception.Message)"
        }
    }

    return $false
}

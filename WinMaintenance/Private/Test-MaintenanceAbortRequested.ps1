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

    $path = $AbortSignalPath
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

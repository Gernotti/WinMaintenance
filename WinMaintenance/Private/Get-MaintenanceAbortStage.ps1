function Get-MaintenanceAbortStage {
    <#
    .SYNOPSIS
        Liest die aktuelle Abbruchstufe aus der Signaldatei.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Die Signaldatei enthaelt eine Zahl
        von 0 bis 4 (0 = kein Abbruch, 3 = sanfter Abbruch, 4 = sofort).
        Fehlt die Datei oder ist sie nicht lesbar, gilt Stufe 0. Der Wert wird
        auf 0 bis 4 begrenzt.

        Anders als 'Test-MaintenanceAbortRequested' liefert die Funktion die
        konkrete Stufe. Sie wird im Benutzerkontext und in der Warteschleife
        der temporaeren Aufgabe verwendet, damit der Kindprozess den Abbruch
        auch ohne Tastatureingabe bemerkt.

    .PARAMETER AbortSignalPath
        Pfad der Abbruchsignaldatei. Standard ist die Umgebungsvariable
        WINMAINTENANCE_ABORT_SIGNAL.

    .EXAMPLE
        $stage = Get-MaintenanceAbortStage

    .OUTPUTS
        System.Int32
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [string]$AbortSignalPath = $env:WINMAINTENANCE_ABORT_SIGNAL
    )

    if ([string]::IsNullOrWhiteSpace($AbortSignalPath)) {
        return 0
    }

    try {
        if (-not (Test-Path -LiteralPath $AbortSignalPath)) {
            return 0
        }
        $text = Get-Content -LiteralPath $AbortSignalPath -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($text)) {
            return 0
        }

        $stage = 0
        if ([int]::TryParse($text.Trim(), [ref]$stage)) {
            return [Math]::Max(0, [Math]::Min(4, $stage))
        }
    }
    catch {
        Write-Verbose "Abbruchsignal nicht lesbar: $($_.Exception.Message)"
    }

    return 0
}

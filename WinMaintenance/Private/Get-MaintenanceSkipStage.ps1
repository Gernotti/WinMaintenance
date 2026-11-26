function Get-MaintenanceSkipStage {
    <#
    .SYNOPSIS
        Liest die aktuelle Ueberspringstufe aus der Signaldatei.

    .DESCRIPTION
        Der Elternprozess schreibt die Stufe der Taste 'n' in eine Datei,
        deren Pfad in der Umgebungsvariablen WINMAINTENANCE_SKIP_SIGNAL
        steht. Kindprozesse lesen sie an den Teilabschnitt-Grenzen und in den
        Warteschleifen de-elevierter Aufgaben. Ohne Signaldatei gilt Stufe 0.

    .PARAMETER SignalPath
        Pfad der Signaldatei. Standard ist die Umgebungsvariable.

    .OUTPUTS
        System.Int32 - 0 (kein Ueberspringen), 1 (sanft) oder 2 (sofort).
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [string]$SignalPath = $env:WINMAINTENANCE_SKIP_SIGNAL
    )

    if ([string]::IsNullOrWhiteSpace($SignalPath)) { return 0 }

    try {
        if (-not (Test-Path -LiteralPath $SignalPath)) { return 0 }
        $text = Get-Content -LiteralPath $SignalPath -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($text)) { return 0 }
        $stage = 0
        if (-not [int]::TryParse($text.Trim(), [ref]$stage)) { return 0 }
        return [Math]::Max(0, [Math]::Min(2, $stage))
    }
    catch {
        return 0
    }
}

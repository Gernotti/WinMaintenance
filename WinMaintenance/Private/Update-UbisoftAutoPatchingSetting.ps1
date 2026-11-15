function Update-UbisoftAutoPatchingSetting {
    <#
    .SYNOPSIS
        Schaltet das automatische Patchen in der Ubisoft-Connect-Konfiguration um.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Aendert ausschliesslich den Wert
        'autoPatching.enabled' in 'settings.yaml' und laesst alle uebrigen
        Einstellungen unveraendert. Der urspruengliche Dateiinhalt wird
        zurueckgegeben, damit der Aufrufer ihn nach dem Lauf wiederherstellen
        kann.

        Ist der gewuenschte Wert bereits gesetzt oder fehlt der Abschnitt,
        wird nichts geschrieben und $null zurueckgegeben.

    .PARAMETER Path
        Pfad zur 'settings.yaml'.

    .PARAMETER Enabled
        Zielwert fuer 'autoPatching.enabled'.

    .EXAMPLE
        $original = Update-UbisoftAutoPatchingSetting -Path $settings -Enabled $true

    .OUTPUTS
        System.String mit dem urspruenglichen Inhalt oder $null.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [bool]$Enabled
    )

    if (-not (Test-Path -LiteralPath $Path)) { return }

    $original = [IO.File]::ReadAllText($Path)
    $pattern = '(?ms)^autoPatching:\s*\r?\n(?:[ \t]+[^\r\n]*(?:\r?\n|$))*?[ \t]+enabled:\s*(true|false)'
    $match = [regex]::Match($original, $pattern)
    if (-not $match.Success) { return }

    $current = $match.Groups[1].Value -eq 'true'
    if ($current -eq $Enabled) { return }

    if (-not $PSCmdlet.ShouldProcess($Path, "autoPatching.enabled auf $Enabled setzen")) { return }

    $value = if ($Enabled) { 'true' } else { 'false' }
    # Nur den Wert ersetzen, damit Kommentare, Reihenfolge und Einrueckung
    # der uebrigen Einstellungen unveraendert bleiben.
    $valueIndex = $match.Groups[1].Index
    $updated = $original.Remove($valueIndex, $match.Groups[1].Length).Insert($valueIndex, $value)

    [IO.File]::WriteAllText($Path, $updated, (New-Object Text.UTF8Encoding($false)))
    return $original
}

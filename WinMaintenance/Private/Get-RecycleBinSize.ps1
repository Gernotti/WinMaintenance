function Get-RecycleBinSize {
    <#
    .SYNOPSIS
        Liefert die Groesse aller Papierkorb-Inhalte in Bytes.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Summiert die Dateigroessen unter
        '<Laufwerk>:\$Recycle.Bin' fuer alle lokalen Laufwerke. Gesperrte oder
        nicht lesbare Eintraege werden uebersprungen. Wird im erhoehten Lauf
        verwendet, um die durch das Leeren freigegebene Datenmenge zu
        protokollieren; die Funktion loescht selbst nichts.

    .PARAMETER DriveRoot
        Optionale Liste von Laufwerkswurzeln (z. B. 'C:\'). Ohne Angabe werden
        alle lokalen Laufwerke aus Get-PSDrive verwendet.

    .EXAMPLE
        Get-RecycleBinSize

    .OUTPUTS
        System.Int64 (Bytes).
    #>
    [CmdletBinding()]
    [OutputType([long])]
    param(
        [string[]]$DriveRoot
    )

    if (-not $PSBoundParameters.ContainsKey('DriveRoot') -or $null -eq $DriveRoot) {
        $DriveRoot = @(
            Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue |
                Where-Object { $_.Root -match '^[A-Za-z]:\\$' } |
                ForEach-Object { $_.Root }
        )
    }

    $total = [long]0
    foreach ($root in $DriveRoot) {
        if ([string]::IsNullOrWhiteSpace($root)) {
            continue
        }
        $binPath = Join-Path -Path $root -ChildPath '$Recycle.Bin'
        if (-not (Test-Path -LiteralPath $binPath)) {
            continue
        }

        $items = @(Get-ChildItem -LiteralPath $binPath -Recurse -Force -File -ErrorAction SilentlyContinue)
        foreach ($item in $items) {
            $total += [long]$item.Length
        }
    }

    return $total
}

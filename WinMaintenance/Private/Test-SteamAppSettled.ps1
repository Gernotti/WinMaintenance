function Test-SteamAppSettled {
    <#
    .SYNOPSIS
        Prueft, ob eine Steam-App fertig installiert und nicht im Update ist.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. 'StateFlags' ist bitweise belegt:
        Bit 2 (2) bedeutet Update erforderlich, Bit 4 (4) vollstaendig
        installiert; weitere Bits stehen fuer laufende Update-, Validierungs-
        oder Commit-Phasen. Eine App gilt nur als fertig, wenn Bit 4 gesetzt
        ist und keines der Update-Bits.

    .PARAMETER StateFlags
        Der StateFlags-Wert aus dem App-Manifest.

    .EXAMPLE
        Test-SteamAppSettled -StateFlags 4

    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [int]$StateFlags
    )

    $updateMask = 2 -bor 256 -bor 512 -bor 1024 -bor 2048 -bor 8192 -bor 16384 -bor 32768 -bor 65536 -bor 131072 -bor 262144 -bor 524288 -bor 1048576
    return ((($StateFlags -band 4) -ne 0) -and (($StateFlags -band $updateMask) -eq 0))
}

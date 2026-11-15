function Get-SteamClientVersion {
    <#
    .SYNOPSIS
        Liest die installierte Steam-Client-Version.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die Versionsnummer aus
        'package\steam_client_win64.manifest' (Rueckfall win32). Die Nummer
        aendert sich, wenn Steam sich selbst aktualisiert.

    .PARAMETER SteamPath
        Installationsordner von Steam.

    .EXAMPLE
        Get-SteamClientVersion -SteamPath 'C:\Program Files (x86)\Steam'

    .OUTPUTS
        System.String oder $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SteamPath
    )

    foreach ($name in @('steam_client_win64.manifest', 'steam_client_win32.manifest')) {
        $file = Join-Path $SteamPath "package\$name"
        if (-not (Test-Path -LiteralPath $file)) {
            continue
        }
        $text = Get-Content -LiteralPath $file -Raw -ErrorAction SilentlyContinue
        if ([string]::IsNullOrWhiteSpace($text)) {
            continue
        }
        $version = [regex]::Match($text, '"version"\s+"(\d+)"').Groups[1].Value
        if (-not [string]::IsNullOrWhiteSpace($version)) {
            return $version
        }
    }

    return $null
}

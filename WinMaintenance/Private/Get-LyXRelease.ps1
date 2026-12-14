function Get-LyXRelease {
    <#
    .SYNOPSIS
        Liest die aktuelle LyX-Version und den Windows-Installer von lyx.org.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die offizielle
        Downloadseite 'https://www.lyx.org/Download' und ermittelt daraus
        die aktuelle LyX-Version sowie den Link auf den 64-Bit-Installer
        (NSIS). Die Seite nennt den jeweils aktuellen Spiegel; es wird keine
        Version fest im Modul hinterlegt.

    .PARAMETER DownloadPageUrl
        Adresse der Downloadseite (nur fuer Tests ueberschreibbar).

    .EXAMPLE
        Get-LyXRelease

    .OUTPUTS
        PSCustomObject mit Version, DownloadUrl und PageUrl.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$DownloadPageUrl = 'https://www.lyx.org/Download'
    )

    $response = Invoke-WebRequest -Uri $DownloadPageUrl -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop
    $content = ''
    if ($null -ne $response -and $null -ne $response.PSObject.Properties['Content']) {
        $content = [string]$response.Content
    }
    else {
        $content = [string]$response
    }
    if ([string]::IsNullOrWhiteSpace($content)) {
        throw 'LyX-Downloadseite lieferte keinen Inhalt.'
    }

    $versionMatch = [regex]::Match($content,
        'current\s+LyX\s+release\s+\(version\s+(?<version>[0-9]+(?:\.[0-9]+)+)\)',
        [Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if (-not $versionMatch.Success) {
        throw 'LyX-Downloadseite nennt keine aktuelle Version.'
    }

    $urlMatch = [regex]::Match($content,
        "Windows\s+Installer\s+\(64\s+bit\):.*?href=['""](?<url>[^'""]+\.exe)['""]",
        [Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [Text.RegularExpressions.RegexOptions]::Singleline)
    if (-not $urlMatch.Success) {
        $urlMatch = [regex]::Match($content,
            "href=['""](?<url>[^'""]*LyX-[^'""]*Installer[^'""]*x64[^'""]*\.exe)['""]",
            [Text.RegularExpressions.RegexOptions]::IgnoreCase)
    }
    if (-not $urlMatch.Success) {
        throw 'LyX-Downloadseite nennt keinen Windows-Installer (64 Bit).'
    }

    [pscustomobject]@{
        Version = $versionMatch.Groups['version'].Value
        DownloadUrl = $urlMatch.Groups['url'].Value
        PageUrl = $DownloadPageUrl
    }
}

function Get-LibreOfficeLatestPatch {
    <#
    .SYNOPSIS
        Ermittelt die neueste Patch-Version einer LibreOffice-Release-Linie.

    .DESCRIPTION
        Liest die offizielle Verzeichnisübersicht unter
        https://download.documentfoundation.org/libreoffice/stable/ und waehlt
        die hoechste Version, deren Major.Minor-Linie der uebergebenen Linie
        entspricht. Ein Wechsel zwischen LTS- und Fresh-Linie findet nie statt.

    .PARAMETER Branch
        Release-Linie als 'Major.Minor', z. B. '26.2' oder '26.8'.

    .PARAMETER BaseUri
        Basis-URL der offiziellen Stable-Uebersicht.

    .OUTPUTS
        System.String mit der Zielversion (z. B. '26.2.7') oder $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Branch,

        [string]$BaseUri = 'https://download.documentfoundation.org/libreoffice/stable/'
    )

    $response = Invoke-WebRequest -Uri $BaseUri -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop
    $content = [string]$response.Content
    $versions = @()
    foreach ($match in [regex]::Matches($content, 'href="([0-9]+\.[0-9]+\.[0-9]+)/')) {
        $candidate = $match.Groups[1].Value
        if ($candidate.StartsWith($Branch + '.', [StringComparison]::OrdinalIgnoreCase)) {
            $parsed = $null
            if ([version]::TryParse($candidate, [ref]$parsed)) {
                $versions += [pscustomobject]@{ Text = $candidate; Version = $parsed }
            }
        }
    }
    if ($versions.Count -eq 0) {
        return $null
    }
    return [string](@($versions | Sort-Object Version -Descending)[0].Text)
}

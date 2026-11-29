function Get-RaiPalRelease {
    <#
    .SYNOPSIS
        Ermittelt die neueste Rai-Pal-Veroeffentlichung auf GitHub.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fragt die GitHub-API nach der
        neuesten Veroeffentlichung von 'Raicuparta/rai-pal' und liefert
        Version, Download-Adresse, Groesse und SHA-256 des Windows-Updaters
        ('updater-windows.zip'). Die Pruefsumme stammt aus dem
        GitHub-Asset-Feld 'digest'.

    .PARAMETER Repository
        GitHub-Repository im Format 'Besitzer/Name'.

    .EXAMPLE
        Get-RaiPalRelease

    .OUTPUTS
        PSCustomObject mit Version, Tag, DownloadUrl, SizeBytes, PublishedAt
        und Sha256 (leer, wenn GitHub keine Pruefsumme liefert).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Repository = 'Raicuparta/rai-pal'
    )

    $headers = @{
        'User-Agent' = 'WinMaintenance'
        'Accept' = 'application/vnd.github+json'
    }

    $response = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repository/releases/latest" `
        -Headers $headers -TimeoutSec 60 -ErrorAction Stop

    $tag = ''
    if ($null -ne $response.PSObject.Properties['tag_name']) { $tag = [string]$response.tag_name }
    $version = $tag.Trim()
    if ($version.StartsWith('v')) { $version = $version.Substring(1) }

    $assets = @()
    if ($null -ne $response.PSObject.Properties['assets']) { $assets = @($response.assets) }
    $asset = $assets | Where-Object { $_.name -eq 'updater-windows.zip' } | Select-Object -First 1
    if ($null -eq $asset) {
        throw "Rai-Pal-Veroeffentlichung $version enthaelt kein 'updater-windows.zip'."
    }

    $publishedAt = ''
    if ($null -ne $response.PSObject.Properties['published_at']) { $publishedAt = [string]$response.published_at }

    # GitHub liefert je Asset ein 'digest'-Feld (z. B. 'sha256:abc...').
    # Fehlt es, bleibt Sha256 leer; Update-RaiPalInstallation bricht dann ab.
    $sha256 = ''
    if ($null -ne $asset.PSObject.Properties['digest']) {
        $digest = [string]$asset.digest
        if ($digest -match '^(?i)sha256:([0-9a-f]{64})$') {
            $sha256 = $Matches[1].ToLowerInvariant()
        }
    }

    [pscustomobject]@{
        Version = $version
        Tag = $tag
        DownloadUrl = [string]$asset.browser_download_url
        SizeBytes = [long]$asset.size
        PublishedAt = $publishedAt
        Sha256 = $sha256
    }
}

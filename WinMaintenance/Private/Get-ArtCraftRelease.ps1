function Get-ArtCraftRelease {
    <#
    .SYNOPSIS
        Liest die neueste Veroeffentlichung einer ArtCraft-Anwendung.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fragt die GitHub-API nach der
        neuesten Veroeffentlichung des angegebenen Repositorys und liefert
        das Windows-x64-MSI samt SHA-256-Pruefsumme.

        Die Pruefsumme stammt aus dem Feld 'digest' des Assets; fehlt es,
        wird 'SHA256SUMS.txt' aus derselben Veroeffentlichung gelesen. Ist
        keine Pruefsumme ermittelbar, bleibt die Eigenschaft Sha256 leer und
        der Aufrufer ueberspringt das Paket.

        Ein optionales Token aus ARTCRAFT_LAUNCHER_GITHUB_TOKEN wird nur als
        Authorization-Header verwendet und nie protokolliert.

    .PARAMETER Repo
        Repository im Format 'Besitzer/Name', z. B. 'storytold/cadcraft'.

    .PARAMETER TimeoutSeconds
        Zeitlimit fuer die HTTP-Aufrufe in Sekunden (Standard 60).

    .EXAMPLE
        Get-ArtCraftRelease -Repo 'storytold/soundcraft'

    .OUTPUTS
        PSCustomObject mit Version, Tag, MsiName, MsiUrl, Sha256, SizeBytes
        und PublishedAt oder $null, wenn kein Windows-x64-MSI angeboten wird.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Repo,

        [int]$TimeoutSeconds = 60
    )

    $previousProtocol = [Net.ServicePointManager]::SecurityProtocol
    try {
        [Net.ServicePointManager]::SecurityProtocol = $previousProtocol -bor [Net.SecurityProtocolType]::Tls12

        $headers = @{
            'User-Agent' = 'WinMaintenance'
            'Accept' = 'application/vnd.github+json'
        }
        $token = [Environment]::GetEnvironmentVariable('ARTCRAFT_LAUNCHER_GITHUB_TOKEN')
        if (-not [string]::IsNullOrWhiteSpace($token)) {
            $headers['Authorization'] = "Bearer $token"
        }

        $uri = "https://api.github.com/repos/$Repo/releases/latest"
        $release = Invoke-RestMethod -Uri $uri -Headers $headers -TimeoutSec $TimeoutSeconds -UseBasicParsing -ErrorAction Stop

        $asset = $release.assets | Where-Object { $_.name -match '-windows-x64\.msi$' } | Select-Object -First 1
        if ($null -eq $asset) {
            return $null
        }

        $sha256 = ''
        if ($null -ne $asset.PSObject.Properties['digest']) {
            $digest = [string]$asset.digest
            if ($digest -match '^sha256:(?<hash>[0-9a-fA-F]{64})$') {
                $sha256 = $Matches['hash']
            }
        }

        if ([string]::IsNullOrWhiteSpace($sha256)) {
            $sumsAsset = $release.assets | Where-Object { $_.name -eq 'SHA256SUMS.txt' } | Select-Object -First 1
            if ($null -ne $sumsAsset) {
                $sumsText = [string](Invoke-WebRequest -Uri $sumsAsset.browser_download_url -Headers $headers -TimeoutSec $TimeoutSeconds -UseBasicParsing -ErrorAction Stop).Content
                $line = ($sumsText -split "`r?`n") | Where-Object { $_ -match ([regex]::Escape($asset.name) + '$') } | Select-Object -First 1
                if ($line -and $line -match '^\s*(?<hash>[0-9a-fA-F]{64})\s') {
                    $sha256 = $Matches['hash']
                }
            }
        }

        $publishedAt = $null
        if ($null -ne $release.PSObject.Properties['published_at']) {
            $publishedAt = $release.published_at
        }

        return [pscustomobject]@{
            Version = ([string]$release.tag_name).TrimStart('v')
            Tag = [string]$release.tag_name
            MsiName = [string]$asset.name
            MsiUrl = [string]$asset.browser_download_url
            Sha256 = $sha256.ToLowerInvariant()
            SizeBytes = [long]$asset.size
            PublishedAt = $publishedAt
        }
    }
    finally {
        [Net.ServicePointManager]::SecurityProtocol = $previousProtocol
    }
}

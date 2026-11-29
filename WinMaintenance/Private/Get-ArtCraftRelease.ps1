function Get-ArtCraftRelease {
    <#
    .SYNOPSIS
        Liest die neueste Veroeffentlichung einer ArtCraft-Anwendung.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fragt die GitHub-API nach der
        neuesten Veroeffentlichung des angegebenen Repositorys und liefert
        das passende Windows-x64-Paket samt SHA-256-Pruefsumme. Ohne
        AssetPattern wird ein MSI erwartet; erkannt werden
        '<name>-windows-x64.msi' (Suite-Apps) und
        '<Name>_<Version>_x64_<Sprache>.msi'. Fuer ArtCraft selbst wird das
        NSIS-Setup '<Name>_<Version>_x64-setup.exe' uebergeben. Tags wie
        'v0.21.0' oder 'artcraft-v0.41.1' werden auf die reine Version
        reduziert.

        Die Pruefsumme stammt aus dem Feld 'digest' des Assets; fehlt es,
        wird 'SHA256SUMS.txt' aus derselben Veroeffentlichung gelesen. Ist
        keine Pruefsumme ermittelbar, bleibt die Eigenschaft Sha256 leer und
        der Aufrufer ueberspringt das Paket.

        Ein optionales Token aus ARTCRAFT_LAUNCHER_GITHUB_TOKEN wird nur als
        Authorization-Header verwendet und nie protokolliert.

    .PARAMETER Repo
        Repository im Format 'Besitzer/Name', z. B. 'storytold/cadcraft'.

    .PARAMETER AssetPattern
        Regulaerer Ausdruck fuer den Dateinamen des Pakets. Ohne Angabe wird
        das Windows-x64-MSI der Suite bevorzugt.

    .PARAMETER TimeoutSeconds
        Zeitlimit fuer die HTTP-Aufrufe in Sekunden (Standard 60).

    .EXAMPLE
        Get-ArtCraftRelease -Repo 'storytold/soundcraft'

    .EXAMPLE
        Get-ArtCraftRelease -Repo 'storytold/artcraft' -AssetPattern '_x64-setup\.exe$'

    .OUTPUTS
        PSCustomObject mit Version, Tag, AssetName, AssetUrl, Sha256, SizeBytes
        und PublishedAt oder $null, wenn kein passendes Paket angeboten wird.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Repo,

        [string]$AssetPattern = '(?:-windows-x64|_x64_[A-Za-z]{2}-[A-Za-z]{2})\.msi$',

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

        $asset = $release.assets | Where-Object { $_.name -match $AssetPattern } | Select-Object -First 1
        if ($null -eq $asset) {
            return $null
        }

        # Der Asset-Name wird spaeter als Dateiname unter dem Arbeitsverzeichnis
        # verwendet. Pfadtrenner, Laufwerksangaben und relative Anteile werden
        # abgelehnt, damit der Release-Name nicht aus dem Ordner ausbricht.
        $assetName = [string]$asset.name
        if ([string]::IsNullOrWhiteSpace($assetName) -or
            $assetName -ne [IO.Path]::GetFileName($assetName) -or
            $assetName -match '[\\/]' -or
            $assetName -eq '.' -or
            $assetName -eq '..') {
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

        # Tags wie 'v0.21.0' oder 'artcraft-v0.41.1' auf die reine Version
        # reduzieren; die App-Repositories stellen den Programmnamen voran.
        $versionText = [string]$release.tag_name
        if ($versionText -match '(\d+(?:\.\d+)+)') {
            $version = $Matches[1]
        }
        else {
            $version = $versionText.TrimStart('v')
        }

        return [pscustomobject]@{
            Version = $version
            Tag = [string]$release.tag_name
            AssetName = [string]$asset.name
            AssetUrl = [string]$asset.browser_download_url
            Sha256 = $sha256.ToLowerInvariant()
            SizeBytes = [long]$asset.size
            PublishedAt = $publishedAt
        }
    }
    finally {
        [Net.ServicePointManager]::SecurityProtocol = $previousProtocol
    }
}

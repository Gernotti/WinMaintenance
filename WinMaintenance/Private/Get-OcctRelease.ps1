function Get-OcctRelease {
    <#
    .SYNOPSIS
        Liest die neueste stabile OCCT-Personal-Fassung aus den winget-Manifesten.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fragt die GitHub-Inhaltsliste des
        winget-Repositories fuer 'OCBase.OCCT.Personal' ab, waehlt die
        hoechste Versionsnummer und liest daraus das Installer-Manifest.
        Liefert Version, Download-Adresse, SHA-256 und Veroeffentlichungsdatum
        des offiziellen portablen Downloads sowie die Manifest-Adresse.

    .PARAMETER TimeoutSeconds
        Zeitlimit fuer die HTTP-Abrufe in Sekunden (Standard 60).

    .EXAMPLE
        Get-OcctRelease

    .OUTPUTS
        PSCustomObject mit Version, DownloadUrl, Sha256, ReleaseDate und
        ManifestUrl.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [int]$TimeoutSeconds = 60
    )

    $directoryUri = 'https://api.github.com/repos/microsoft/winget-pkgs/contents/manifests/o/OCBase/OCCT/Personal'
    $headers = @{
        'User-Agent' = 'WinMaintenance'
        'Accept' = 'application/vnd.github+json'
    }

    $entries = Invoke-RestMethod -Uri $directoryUri -Headers $headers -TimeoutSec $TimeoutSeconds -ErrorAction Stop
    $versions = @()
    foreach ($entry in @($entries)) {
        $name = ''
        if ($null -ne $entry -and $null -ne $entry.PSObject.Properties['name']) {
            $name = [string]$entry.name
        }
        if ($name -notmatch '^\d+(?:\.\d+){2,3}$') {
            continue
        }
        try {
            $versions += [pscustomobject]@{
                Name = $name
                Version = [version]$name
            }
        }
        catch {
            Write-Verbose "OCCT-Version '$name' ist nicht lesbar: $($_.Exception.Message)"
        }
    }

    if ($versions.Count -eq 0) {
        throw 'OCCT: keine Version im winget-Manifest OCBase.OCCT.Personal gefunden.'
    }

    $latest = $versions | Sort-Object -Property Version -Descending | Select-Object -First 1
    $manifestUri = "https://raw.githubusercontent.com/microsoft/winget-pkgs/master/manifests/o/OCBase/OCCT/Personal/$($latest.Name)/OCBase.OCCT.Personal.installer.yaml"
    $content = Invoke-RestMethod -Uri $manifestUri -TimeoutSec $TimeoutSeconds -ErrorAction Stop
    $text = (@($content) | ForEach-Object { [string]$_ }) -join "`n"

    $urlMatch = [regex]::Match($text, '(?m)^\s*InstallerUrl:\s*(\S+)\s*$')
    $hashMatch = [regex]::Match($text, '(?m)^\s*InstallerSha256:\s*([0-9A-Fa-f]{64})\s*$')
    $dateMatch = [regex]::Match($text, '(?m)^\s*ReleaseDate:\s*(\S+)\s*$')

    if (-not $urlMatch.Success -or $urlMatch.Groups[1].Value -notmatch '^https://') {
        throw "OCCT: winget-Manifest $($latest.Name) nennt keine gueltige Download-Adresse."
    }
    if (-not $hashMatch.Success) {
        throw "OCCT: winget-Manifest $($latest.Name) nennt keine gueltige SHA-256."
    }

    [pscustomobject]@{
        Version = $latest.Name
        DownloadUrl = $urlMatch.Groups[1].Value
        Sha256 = $hashMatch.Groups[1].Value.ToLowerInvariant()
        ReleaseDate = if ($dateMatch.Success) { $dateMatch.Groups[1].Value } else { '' }
        ManifestUrl = $manifestUri
    }
}

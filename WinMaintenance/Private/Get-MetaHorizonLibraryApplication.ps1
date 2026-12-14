function Get-MetaHorizonLibraryApplication {
    <#
    .SYNOPSIS
        Liest die installierte Spielebibliothek von Meta Horizon Link.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die Manifeste unter
        'Software\Manifests\*.json' (ohne .mini-Dateien) und liefert fuer
        jede installierte Anwendung Name, Version, VersionCode, AppId,
        ManifestPath und InstallPath. Nicht lesbare Manifeste werden
        uebersprungen.

    .PARAMETER InstallPath
        Installationsordner von Meta Horizon Link.

    .EXAMPLE
        Get-MetaHorizonLibraryApplication -InstallPath 'C:\Program Files\Meta Horizon'

    .OUTPUTS
        PSCustomObject[] mit Name, Version, VersionCode, AppId,
        ManifestPath und InstallPath.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$InstallPath
    )

    $applications = @()
    if ([string]::IsNullOrWhiteSpace($InstallPath)) { return $applications }

    $manifestDirectory = Join-Path $InstallPath 'Software\Manifests'
    $softwareDirectory = Join-Path $InstallPath 'Software\Software'
    if (-not (Test-Path -LiteralPath $manifestDirectory -PathType Container)) {
        return $applications
    }

    foreach ($manifestFile in @(Get-ChildItem -LiteralPath $manifestDirectory -Filter '*.json' -File -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -notlike '*.mini' -and $_.Name -notlike '*.mini.json' } | Sort-Object Name)) {
        try {
            $manifest = Get-Content -LiteralPath $manifestFile.FullName -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
            $name = ''
            if ($null -ne $manifest.PSObject.Properties['canonicalName']) {
                $name = [string]$manifest.canonicalName
            }
            if ([string]::IsNullOrWhiteSpace($name)) {
                $name = [IO.Path]::GetFileNameWithoutExtension($manifestFile.Name)
            }
            $version = ''
            if ($null -ne $manifest.PSObject.Properties['version']) {
                $version = [string]$manifest.version
            }
            $versionCode = $null
            if ($null -ne $manifest.PSObject.Properties['versionCode']) {
                $versionCode = $manifest.versionCode
            }
            $appId = $null
            if ($null -ne $manifest.PSObject.Properties['appId']) {
                $appId = $manifest.appId
            }
            $appInstallPath = Join-Path $softwareDirectory $name
            $applications += [pscustomobject]@{
                Name = $name
                Version = $version
                VersionCode = $versionCode
                AppId = $appId
                ManifestPath = $manifestFile.FullName
                InstallPath = $appInstallPath
            }
        }
        catch {
            Write-Verbose "Meta-Horizon-Bibliotheksmanifest '$($manifestFile.Name)' nicht lesbar: $($_.Exception.Message)"
        }
    }

    return $applications
}

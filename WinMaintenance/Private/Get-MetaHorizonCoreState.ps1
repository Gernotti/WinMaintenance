function Get-MetaHorizonCoreState {
    <#
    .SYNOPSIS
        Liest die installierte Kernversion von Meta Horizon Link.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die Manifestdatei
        'Manifests\<Component>.json' der Installation (Standard:
        oculus-client) und liefert Version und VersionCode. Fehlt die
        Manifestdatei oder ist sie nicht lesbar, wird fuer oculus-client
        die Datei 'Support\oculus-client\version' als Rueckfall gelesen.

    .PARAMETER InstallPath
        Installationsordner von Meta Horizon Link.

    .PARAMETER Component
        Manifestname ohne Endung (Standard: oculus-client).

    .EXAMPLE
        Get-MetaHorizonCoreState -InstallPath 'C:\Program Files\Meta Horizon'

    .OUTPUTS
        PSCustomObject mit Component, Version, VersionCode und ManifestPath
        oder $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$InstallPath,

        [string]$Component = 'oculus-client'
    )

    if ([string]::IsNullOrWhiteSpace($InstallPath)) { return }
    $manifestPath = Join-Path $InstallPath ("Manifests\$Component.json")
    if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
        try {
            $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
            $version = [string]$manifest.version
            $versionCode = $null
            if ($null -ne $manifest.PSObject.Properties['versionCode']) {
                $versionCode = $manifest.versionCode
            }
            if (-not [string]::IsNullOrWhiteSpace($version)) {
                return [pscustomobject]@{
                    Component = $Component
                    Version = $version
                    VersionCode = $versionCode
                    ManifestPath = $manifestPath
                }
            }
        }
        catch {
            Write-Verbose "Meta-Horizon-Manifest '$manifestPath' nicht lesbar: $($_.Exception.Message)"
        }
    }

    if ($Component -eq 'oculus-client') {
        $versionPath = Join-Path $InstallPath 'Support\oculus-client\version'
        if (Test-Path -LiteralPath $versionPath -PathType Leaf) {
            try {
                $fallbackVersion = (Get-Content -LiteralPath $versionPath -Raw -ErrorAction Stop).Trim()
                if (-not [string]::IsNullOrWhiteSpace($fallbackVersion)) {
                    return [pscustomobject]@{
                        Component = $Component
                        Version = $fallbackVersion
                        VersionCode = $null
                        ManifestPath = $versionPath
                    }
                }
            }
            catch {
                Write-Verbose "Meta-Horizon-Versionsdatei '$versionPath' nicht lesbar: $($_.Exception.Message)"
            }
        }
    }

    return $null
}

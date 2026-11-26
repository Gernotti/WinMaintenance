function Get-EpicInstalledApplication {
    <#
    .SYNOPSIS
        Liest die von Epic installierten Apps und Engines.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Bevorzugt die Datei
        'LauncherInstalled.dat' und weicht auf die '.item'-Manifeste im
        ProgramData-Ordner aus. Liefert je Eintrag AppName, Version und
        Installationsordner. Fehlt beides, ist das Ergebnis leer.

    .PARAMETER ManifestPath
        Pfad zur 'LauncherInstalled.dat'.

    .PARAMETER ItemPath
        Ordner mit den '.item'-Manifesten.

    .EXAMPLE
        Get-EpicInstalledApplication

    .OUTPUTS
        PSCustomObject[] mit AppName, Version, InstallLocation und Source.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [string]$ManifestPath = (Join-Path $env:ProgramData 'Epic\UnrealEngineLauncher\LauncherInstalled.dat'),

        [string]$ItemPath = (Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests')
    )

    $apps = @()

    if (-not [string]::IsNullOrWhiteSpace($ManifestPath) -and (Test-Path -LiteralPath $ManifestPath)) {
        try {
            $data = Get-Content -LiteralPath $ManifestPath -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
            foreach ($entry in @($data.InstallationList)) {
                if ($null -eq $entry) { continue }
                $appName = ''
                if ($null -ne $entry.PSObject.Properties['AppName']) { $appName = [string]$entry.AppName }
                $version = ''
                if ($null -ne $entry.PSObject.Properties['AppVersion']) { $version = [string]$entry.AppVersion }
                $installLocation = ''
                if ($null -ne $entry.PSObject.Properties['InstallLocation']) { $installLocation = [string]$entry.InstallLocation }
                $apps += [pscustomobject]@{
                    AppName = $appName
                    Version = $version
                    InstallLocation = $installLocation
                    Source = 'LauncherInstalled.dat'
                }
            }
        }
        catch {
            Write-Verbose "Epic-Manifest konnte nicht gelesen werden: $($_.Exception.Message)"
        }
    }

    if ($apps.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace($ItemPath) -and (Test-Path -LiteralPath $ItemPath)) {
        foreach ($file in @(Get-ChildItem -LiteralPath $ItemPath -Filter '*.item' -File -ErrorAction SilentlyContinue)) {
            try {
                $item = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
                $version = ''
                if ($null -ne $item.PSObject.Properties['AppVersionString']) {
                    $version = [string]$item.AppVersionString
                }
                if ([string]::IsNullOrWhiteSpace($version) -and $null -ne $item.PSObject.Properties['CompleteVersion']) {
                    $version = [string]$item.CompleteVersion
                }
                $appName = ''
                if ($null -ne $item.PSObject.Properties['AppName']) { $appName = [string]$item.AppName }
                $installLocation = ''
                if ($null -ne $item.PSObject.Properties['InstallLocation']) { $installLocation = [string]$item.InstallLocation }
                $apps += [pscustomobject]@{
                    AppName = $appName
                    Version = $version
                    InstallLocation = $installLocation
                    Source = $file.Name
                }
            }
            catch {
                Write-Verbose "Epic-Item $($file.Name) konnte nicht gelesen werden: $($_.Exception.Message)"
            }
        }
    }

    return @($apps | Where-Object { -not [string]::IsNullOrWhiteSpace($_.AppName) } | Sort-Object AppName)
}

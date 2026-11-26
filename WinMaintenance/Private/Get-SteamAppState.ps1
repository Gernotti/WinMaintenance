function Get-SteamAppState {
    <#
    .SYNOPSIS
        Liest die installierten Steam-Apps und ihren Update-Zustand.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest alle
        'appmanifest_*.acf'-Dateien der Steam-Bibliotheken und liefert je App
        Name, StateFlags, BytesDownloaded, BytesToDownload, LastUpdated,
        ScheduledAutoUpdate und AutoUpdateBehavior.

        'ScheduledAutoUpdate' ist der Zeitpunkt (Unix-Sekunden), zu dem Steam
        ein ausstehendes Update selbst einplant; liegt er in der Zukunft,
        wartet der Client und laedt nichts. 'AutoUpdateBehavior' 1 bedeutet,
        dass Steam das Spiel nur beim Start aktualisiert (kein
        Hintergrund-Update).

        Die Bibliotheken kommen aus 'steamapps\libraryfolders.vdf'; der
        Steam-Ordner selbst wird immer mitgeliest.

    .PARAMETER SteamPath
        Installationsordner von Steam, z. B. 'C:\Program Files (x86)\Steam'.

    .EXAMPLE
        Get-SteamAppState -SteamPath 'C:\Program Files (x86)\Steam'

    .OUTPUTS
        PSCustomObject[] mit Library, AppId, Name, StateFlags,
        BytesDownloaded, BytesToDownload, LastUpdated, ScheduledAutoUpdate
        und AutoUpdateBehavior.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SteamPath
    )

    $libraries = New-Object System.Collections.Generic.List[string]
    $libraries.Add((Join-Path $SteamPath 'steamapps'))

    $libraryFile = Join-Path $SteamPath 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $libraryFile) {
        $text = Get-Content -LiteralPath $libraryFile -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
        if (-not [string]::IsNullOrWhiteSpace($text)) {
            foreach ($match in [regex]::Matches($text, '"path"\s+"([^"]+)"')) {
                $path = $match.Groups[1].Value.Replace('\\', '\').TrimEnd('\')
                if (-not [string]::IsNullOrWhiteSpace($path)) {
                    $libraries.Add((Join-Path $path 'steamapps'))
                }
            }
        }
    }

    $seenLibraries = @{}
    $rows = @()
    foreach ($steamApps in $libraries) {
        if (-not (Test-Path -LiteralPath $steamApps)) {
            continue
        }
        $normalized = $steamApps.TrimEnd('\').ToLowerInvariant()
        if ($seenLibraries.ContainsKey($normalized)) {
            continue
        }
        $seenLibraries[$normalized] = $true

        $manifests = @(Get-ChildItem -LiteralPath $steamApps -Filter 'appmanifest_*.acf' -File -ErrorAction SilentlyContinue)
        foreach ($manifest in $manifests) {
            $content = Get-Content -LiteralPath $manifest.FullName -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
            if ([string]::IsNullOrWhiteSpace($content)) {
                continue
            }

            $name = [regex]::Match($content, '"name"\s+"([^"]+)"').Groups[1].Value
            $appId = [regex]::Match($manifest.Name, 'appmanifest_(\d+)\.acf$').Groups[1].Value
            $flags = [regex]::Match($content, '"StateFlags"\s+"(\d+)"').Groups[1].Value
            $downloaded = [regex]::Match($content, '"BytesDownloaded"\s+"(\d+)"').Groups[1].Value
            $toDownload = [regex]::Match($content, '"BytesToDownload"\s+"(\d+)"').Groups[1].Value
            $lastUpdated = [regex]::Match($content, '"LastUpdated"\s+"(\d+)"').Groups[1].Value
            $scheduled = [regex]::Match($content, '"ScheduledAutoUpdate"\s+"(\d+)"').Groups[1].Value
            $autoUpdate = [regex]::Match($content, '"AutoUpdateBehavior"\s+"(\d+)"').Groups[1].Value

            $rows += [pscustomobject]@{
                Library = $steamApps
                AppId = $appId
                Name = $name
                StateFlags = if ($flags) { [int]$flags } else { 0 }
                BytesDownloaded = if ($downloaded) { [long]$downloaded } else { [long]0 }
                BytesToDownload = if ($toDownload) { [long]$toDownload } else { [long]0 }
                LastUpdated = if ($lastUpdated) { [long]$lastUpdated } else { [long]0 }
                ScheduledAutoUpdate = if ($scheduled) { [long]$scheduled } else { [long]0 }
                AutoUpdateBehavior = if ($autoUpdate) { [int]$autoUpdate } else { [int]0 }
            }
        }
    }

    return $rows
}

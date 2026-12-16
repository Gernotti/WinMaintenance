function Enable-SteamPendingDownload {
    <#
    .SYNOPSIS
        Bereitet ein pausiertes oder von Steam zurueckgestelltes Update zum
        Download vor.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Bearbeitet das App-Manifest eines
        ausstehenden Steam-Updates, solange der Steam-Client nicht laeuft:
        Das Pause-Bit 512 wird aus 'StateFlags' entfernt und ein in der
        Zukunft liegender 'ScheduledAutoUpdate'-Zeitpunkt wird auf 0 gesetzt.
        Der Wartungslauf stossen das Update danach per steam://validate an.
        Die Aenderung wird nur geschrieben, wenn sich der Inhalt aendert.

    .PARAMETER App
        Eintrag aus Get-SteamAppState mit Library, AppId und StateFlags.

    .PARAMETER Now
        Aktueller Unix-Zeitpunkt fuer die Pruefung, ob die Planung in der
        Zukunft liegt (fuer Tests ueberschreibbar).

    .EXAMPLE
        Enable-SteamPendingDownload -App $app

    .OUTPUTS
        PSCustomObject mit ManifestPath, Modified, ClearedPause und
        ClearedSchedule.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [object]$App,

        [long]$Now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    )

    $manifestPath = ''
    $modified = $false
    $clearedPause = $false
    $clearedSchedule = $false

    $library = ''
    if ($null -ne $App.PSObject.Properties['Library']) { $library = [string]$App.Library }
    $appId = ''
    if ($null -ne $App.PSObject.Properties['AppId']) { $appId = [string]$App.AppId }
    if ([string]::IsNullOrWhiteSpace($library) -or [string]::IsNullOrWhiteSpace($appId)) {
        return [pscustomobject]@{
            ManifestPath = ''
            Modified = $false
            ClearedPause = $false
            ClearedSchedule = $false
        }
    }
    $manifestPath = Join-Path $library ("appmanifest_{0}.acf" -f $appId)
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        return [pscustomobject]@{
            ManifestPath = $manifestPath
            Modified = $false
            ClearedPause = $false
            ClearedSchedule = $false
        }
    }

    $flags = [int]0
    if ($null -ne $App.PSObject.Properties['StateFlags']) { $flags = [int]$App.StateFlags }
    if (($flags -band 512) -ne 0) { $clearedPause = $true }

    $scheduled = [long]0
    if ($null -ne $App.PSObject.Properties['ScheduledAutoUpdate']) {
        $scheduled = [long]$App.ScheduledAutoUpdate
    }
    if ($scheduled -gt $Now) { $clearedSchedule = $true }

    if (-not $clearedPause -and -not $clearedSchedule) {
        return [pscustomobject]@{
            ManifestPath = $manifestPath
            Modified = $false
            ClearedPause = $false
            ClearedSchedule = $false
        }
    }

    if (-not $PSCmdlet.ShouldProcess($manifestPath, 'Steam-Update zum Download aktivieren')) {
        return [pscustomobject]@{
            ManifestPath = $manifestPath
            Modified = $false
            ClearedPause = $false
            ClearedSchedule = $false
        }
    }

    try {
        $content = [IO.File]::ReadAllText($manifestPath, [Text.Encoding]::UTF8)
        $updated = $content

        if ($clearedPause) {
            $newFlags = $flags -band (-bnot 512)
            $stateRegex = [regex]::new('("StateFlags"\s+")\d+(")')
            if ($stateRegex.IsMatch($updated)) {
                $updated = $stateRegex.Replace($updated, {
                        param($match)
                        $match.Groups[1].Value + $newFlags + $match.Groups[2].Value
                    }, 1)
            }
        }

        if ($clearedSchedule) {
            $scheduleRegex = [regex]::new('("ScheduledAutoUpdate"\s+")\d+(")')
            if ($scheduleRegex.IsMatch($updated)) {
                $updated = $scheduleRegex.Replace($updated, {
                        param($match)
                        $match.Groups[1].Value + '0' + $match.Groups[2].Value
                    }, 1)
            }
        }

        if ($updated -ne $content) {
            [IO.File]::WriteAllText($manifestPath, $updated, (New-Object Text.UTF8Encoding $false))
            $modified = $true
        }
    }
    catch {
        Write-Verbose "Steam-Manifest konnte nicht angepasst werden ($manifestPath): $($_.Exception.Message)"
        return [pscustomobject]@{
            ManifestPath = $manifestPath
            Modified = $false
            ClearedPause = $false
            ClearedSchedule = $false
        }
    }

    return [pscustomobject]@{
        ManifestPath = $manifestPath
        Modified = $modified
        ClearedPause = $clearedPause
        ClearedSchedule = $clearedSchedule
    }
}

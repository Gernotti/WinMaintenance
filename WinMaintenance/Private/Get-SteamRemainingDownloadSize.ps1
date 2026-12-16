function Get-SteamRemainingDownloadSize {
    <#
    .SYNOPSIS
        Summiert die noch ausstehende Downloadmenge der Steam-Updates.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Beruecksichtigt Apps, die ein Update
        benoetigen, noch nicht fertig sind und nicht auf 'nur beim Start
        aktualisieren' (AutoUpdateBehavior 1) stehen. Pausierte und von Steam
        in die Zukunft verschobene Downloads zaehlen mit, weil der
        Wartungslauf sie vor dem Start aktiviert. Die Restmenge ist
        BytesToDownload minus BytesDownloaded, mindestens 0.

    .PARAMETER Apps
        Ergebnis von Get-SteamAppState.

    .EXAMPLE
        Get-SteamRemainingDownloadSize -Apps $apps

    .OUTPUTS
        System.Int64 - Summe der verbleibenden Bytes.
    #>
    [CmdletBinding()]
    [OutputType([long])]
    param(
        [AllowNull()]
        [object[]]$Apps = @()
    )

    [long]$total = 0
    foreach ($app in @($Apps)) {
        if ($null -eq $app) { continue }

        $flags = [int]0
        if ($null -ne $app.PSObject.Properties['StateFlags']) {
            $flags = [int]$app.StateFlags
        }
        if (Test-SteamAppSettled -StateFlags $flags) { continue }

        # Update muss angefordert sein (StateFlags Bit 2).
        if (($flags -band 2) -eq 0) { continue }

        if ($null -ne $app.PSObject.Properties['AutoUpdateBehavior'] -and
            [int]$app.AutoUpdateBehavior -eq 1) {
            continue
        }

        [long]$toDownload = 0
        if ($null -ne $app.PSObject.Properties['BytesToDownload']) {
            $toDownload = [long]$app.BytesToDownload
        }
        [long]$downloaded = 0
        if ($null -ne $app.PSObject.Properties['BytesDownloaded']) {
            $downloaded = [long]$app.BytesDownloaded
        }

        $remaining = $toDownload - $downloaded
        if ($remaining -gt 0) {
            $total += $remaining
        }
    }

    return $total
}

function Get-DefenderRunningScanFromEventLog {
    <#
    .SYNOPSIS
        Liest eine laufende Defender-Ueberpruefung aus dem Ereignisprotokoll.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest im Operational-Protokoll von
        Microsoft Defender die Scanereignisse 1000, 1001, 1002 und 1005 der
        letzten Tage und ermittelt darueber eine laufende Ueberpruefung.
        Get-MpComputerStatus ist dafuer nicht geeignet: Waehrend eines
        laufenden Scans liefert es weiterhin Start- und Endzeit der zuletzt
        abgeschlossenen Ueberpruefung. Ist das Protokoll nicht lesbar, meldet
        die Funktion Available = $false, ohne zu werfen.

    .PARAMETER LogName
        Name des Defender-Ereignisprotokolls.

    .PARAMETER LookbackDays
        Zeitfenster in Tagen, das durchsucht wird.

    .OUTPUTS
        PSCustomObject mit Available, Running, Kind, ScanId und StartTime.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$LogName = 'Microsoft-Windows-Windows Defender/Operational',

        [ValidateRange(1, 90)]
        [int]$LookbackDays = 7
    )

    $empty = [pscustomobject]@{
        Available = $false
        Running = $false
        Kind = ''
        ScanId = ''
        StartTime = $null
    }

    if ($env:WINMAINTENANCE_TEST_NO_DEFENDER_EVENTLOG -eq '1') {
        return $empty
    }

    $since = (Get-Date).AddDays(-$LookbackDays).ToUniversalTime().ToString(
        'yyyy-MM-ddTHH:mm:ss.fffZ',
        [Globalization.CultureInfo]::InvariantCulture)
    $xpath = "*[System[(EventID=1000 or EventID=1001 or EventID=1002 or EventID=1005) and TimeCreated[@SystemTime>='$since']]]"

    $reader = $null
    $records = New-Object System.Collections.ArrayList
    try {
        $query = [System.Diagnostics.Eventing.Reader.EventLogQuery]::new(
            $LogName,
            [System.Diagnostics.Eventing.Reader.PathType]::LogName,
            $xpath)
        $reader = [System.Diagnostics.Eventing.Reader.EventLogReader]::new($query)
        while ($null -ne ($record = $reader.ReadEvent())) {
            [void]$records.Add($record)
        }
    }
    catch {
        Write-Verbose "Defender-Ereignisprotokoll nicht lesbar: $($_.Exception.Message)"
        return $empty
    }
    finally {
        if ($null -ne $reader) {
            $reader.Dispose()
        }
    }

    $scan = Get-DefenderRunningScanFromEvents -Events @($records.ToArray())
    return [pscustomobject]@{
        Available = $true
        Running = [bool]$scan.Running
        Kind = [string]$scan.Kind
        ScanId = [string]$scan.ScanId
        StartTime = $scan.StartTime
    }
}

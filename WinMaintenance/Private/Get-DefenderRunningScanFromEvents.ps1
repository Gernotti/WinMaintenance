function Get-DefenderRunningScanFromEvents {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '', Justification = 'Mehrzahl ist Teil des Funktionsnamens.')]
    <#
    .SYNOPSIS
        Ermittelt aus Defender-Scanereignissen eine laufende Ueberpruefung.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Wertet die Ereignisse 1000
        (Ueberpruefung gestartet) sowie 1001 (fertig gestellt), 1002
        (abgebrochen) und 1005 (nach Fehler beendet) des Defender-
        Operational-Protokolls aus. Eine Ueberpruefung gilt als laufend,
        wenn seit dem letzten Start keine passende Endmeldung mit derselben
        Scan-ID vorliegt. Massgeblich ist 'Scan Parameters Index': 2
        kennzeichnet eine vollstaendige Ueberpruefung, alles andere wird
        wie eine Schnellpruefung behandelt.

    .PARAMETER Events
        Ereignisobjekte mit Id, TimeCreated, optional RecordId und ToXml().

    .OUTPUTS
        PSCustomObject mit Running, Kind, ScanId und StartTime.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$Events = @()
    )

    $activeStart = $null
    $activeId = ''
    $activeKind = ''

    $ordered = @()
    if ($null -ne $Events) {
        $existing = @($Events | Where-Object { $null -ne $_ })
        $ordered = @($existing | Sort-Object -Property TimeCreated, RecordId)
    }

    foreach ($eventRecord in $ordered) {
        $eventId = 0
        if (-not [int]::TryParse([string]$eventRecord.Id, [ref]$eventId)) {
            continue
        }
        if (@(1000, 1001, 1002, 1005) -notcontains $eventId) {
            continue
        }
        $fields = @{}
        try {
            $xml = [xml]$eventRecord.ToXml()
            if ($null -ne $xml.Event -and $null -ne $xml.Event.EventData) {
                foreach ($node in @($xml.Event.EventData.Data)) {
                    if ($null -eq $node) { continue }
                    $name = [string]$node.GetAttribute('Name')
                    if (-not [string]::IsNullOrWhiteSpace($name)) {
                        $fields[$name] = [string]$node.InnerText
                    }
                }
            }
        }
        catch {
            continue
        }

        $scanId = ''
        if ($fields.ContainsKey('Scan ID')) {
            $scanId = $fields['Scan ID'].Trim()
        }

        if ($eventId -eq 1000) {
            $parametersIndex = ''
            if ($fields.ContainsKey('Scan Parameters Index')) {
                $parametersIndex = $fields['Scan Parameters Index'].Trim()
            }
            $activeKind = if ($parametersIndex -eq '2') { 'FullScan' } else { 'QuickScan' }
            $activeId = $scanId
            $activeStart = $eventRecord.TimeCreated
            continue
        }

        if ($null -ne $activeStart) {
            $closeMatches = [string]::IsNullOrWhiteSpace($scanId) -or $scanId -eq $activeId
            if ([string]::IsNullOrWhiteSpace($activeId) -or $closeMatches) {
                $activeStart = $null
                $activeId = ''
                $activeKind = ''
            }
        }
    }

    $running = $null -ne $activeStart
    return [pscustomobject]@{
        Running = $running
        Kind = if ($running) { $activeKind } else { '' }
        ScanId = if ($running) { $activeId } else { '' }
        StartTime = if ($running) { $activeStart } else { $null }
    }
}

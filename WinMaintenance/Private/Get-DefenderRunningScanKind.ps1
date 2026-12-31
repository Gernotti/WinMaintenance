function Get-DefenderRunningScanKind {
    <#
    .SYNOPSIS
        Ermittelt, ob bei Microsoft Defender gerade eine Ueberpruefung laeuft.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. 'Get-MpComputerStatus' liefert kein
        eigenes Feld fuer eine laufende Ueberpruefung, sondern Start- und
        Endzeitpunkt der zuletzt abgeschlossenen Schnell- und Vollpruefung.
        Ein laufender Scan aktualisiert diese Werte erst nach seinem Ende;
        ein Startzeitpunkt nach dem bisherigen Endzeitpunkt kennzeichnet
        daher nur einen unterbrochenen Scan. Fuer die Erkennung einer
        laufenden Ueberpruefung dient das Defender-Ereignisprotokoll
        (Get-DefenderRunningScanFromEventLog); diese Funktion ist der
        Rueckfall. Rueckgabe: '' (kein Scan), 'QuickScan' oder 'FullScan'.

    .PARAMETER Status
        Ergebnisobjekt von Get-MpComputerStatus.

    .OUTPUTS
        System.String

    .EXAMPLE
        Get-DefenderRunningScanKind -Status (Get-MpComputerStatus)
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        $Status = $null
    )

    if ($null -eq $Status) { return '' }

    $toDate = {
        param($Value)
        if ($null -eq $Value) { return [datetime]::MinValue }
        try {
            $parsed = [datetime]$Value
            if ($parsed -eq [datetime]::MinValue) { return [datetime]::MinValue }
            return $parsed
        }
        catch {
            return [datetime]::MinValue
        }
    }

    $fullStart = [datetime]::MinValue
    $fullEnd = [datetime]::MinValue
    if ($null -ne $Status.PSObject.Properties['FullScanStartTime']) {
        $fullStart = & $toDate $Status.FullScanStartTime
    }
    if ($null -ne $Status.PSObject.Properties['FullScanEndTime']) {
        $fullEnd = & $toDate $Status.FullScanEndTime
    }
    if ($fullStart -gt [datetime]::MinValue -and $fullStart -gt $fullEnd) {
        return 'FullScan'
    }

    $quickStart = [datetime]::MinValue
    $quickEnd = [datetime]::MinValue
    if ($null -ne $Status.PSObject.Properties['QuickScanStartTime']) {
        $quickStart = & $toDate $Status.QuickScanStartTime
    }
    if ($null -ne $Status.PSObject.Properties['QuickScanEndTime']) {
        $quickEnd = & $toDate $Status.QuickScanEndTime
    }
    if ($quickStart -gt [datetime]::MinValue -and $quickStart -gt $quickEnd) {
        return 'QuickScan'
    }

    return ''
}

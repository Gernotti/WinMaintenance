function Get-DismScanResult {
    <#
    .SYNOPSIS
        Wertet die Ausgabe von DISM ScanHealth oder RestoreHealth aus.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sie erkennt an den Meldungen von
        DISM, ob der Komponentenspeicher sauber, reparierbar oder bereits
        repariert ist. Die Auswertung unterstuetzt die deutsche und die
        englische Ausgabe.

        'ScanHealth' liefert die Zustaende Clean, Repairable, Failed oder
        Unknown. 'RestoreHealth' liefert Completed, Failed oder Unknown;
        ob tatsaechlich repariert wurde, entscheidet der Aufrufer anhand des
        vorherigen ScanHealth-Ergebnisses.

    .PARAMETER Phase
        ScanHealth oder RestoreHealth.

    .PARAMETER Output
        Die Zeilen der DISM-Ausgabe.

    .PARAMETER ExitCode
        Der Exit-Code von DISM.

    .EXAMPLE
        Get-DismScanResult -Phase ScanHealth -Output $lines -ExitCode $LASTEXITCODE

    .OUTPUTS
        PSCustomObject mit Tool, Phase, Status, Repaired, ExitCode und Message.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('ScanHealth', 'RestoreHealth')]
        [string]$Phase,

        [string[]]$Output = @(),

        [int]$ExitCode = 0
    )

    $text = (@($Output) -join [Environment]::NewLine)
    $status = 'Unknown'
    $message = 'Ergebnis nicht erkannt.'

    if ($ExitCode -ne 0 -or $text -match '(?i)(\bFehler\b\s*:|\bError\b\s*:|0x[0-9a-f]{8})') {
        $status = 'Failed'
        $message = if ($ExitCode -ne 0) { "DISM meldete Exit-Code $ExitCode." } else { 'DISM meldete einen Fehler.' }
    }
    elseif ($Phase -eq 'ScanHealth') {
        if ($text -match '(?i)(keine Komponentenspeicherbesch.*digung erkannt|no component store corruption detected)') {
            $status = 'Clean'
            $message = 'Keine Beschaedigung des Komponentenspeichers erkannt.'
        }
        elseif ($text -match '(?i)(Komponentenspeicher ist reparierbar|component store is repairable)') {
            $status = 'Repairable'
            $message = 'Der Komponentenspeicher ist reparierbar.'
        }
    }
    else {
        if ($text -match '(?i)(Wiederherstellungsvorgang wurde erfolgreich abgeschlossen|restore operation completed successfully|Vorgang wurde erfolgreich beendet|operation completed successfully)') {
            $status = 'Completed'
            $message = 'DISM RestoreHealth wurde erfolgreich abgeschlossen.'
        }
    }

    return [pscustomobject]@{
        Tool = 'DISM'
        Phase = $Phase
        Status = $status
        Repaired = $false
        ExitCode = $ExitCode
        Message = $message
    }
}

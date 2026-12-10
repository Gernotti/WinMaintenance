function Get-SfcScanResult {
    <#
    .SYNOPSIS
        Wertet die Ausgabe von 'sfc /scannow' aus.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sie erkennt an den Meldungen von
        sfc.exe, ob keine Integritaetsverletzungen gefunden wurden, ob
        Dateien erfolgreich repariert wurden oder ob die Reparatur nicht
        vollstaendig gelungen ist. Die Auswertung unterstuetzt die deutsche
        und die englische Ausgabe.

        Der Exit-Code dient nur als Rueckfallebene: SFC liefert auch nach
        einer Reparatur haeufig 0. Massgeblich ist der Text. Bleibt er
        unklar, lautet der Status 'Unknown'; der zweite SFC-Durchlauf wird
        dann nicht allein wegen SFC ausgeloest.

    .PARAMETER Output
        Die Zeilen der SFC-Ausgabe.

    .PARAMETER ExitCode
        Der Exit-Code von sfc.exe.

    .EXAMPLE
        Get-SfcScanResult -Output $lines -ExitCode $LASTEXITCODE

    .OUTPUTS
        PSCustomObject mit Tool, Status, Repaired, ExitCode und Message.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string[]]$Output = @(),

        [int]$ExitCode = 0
    )

    $text = (@($Output) -join [Environment]::NewLine)

    $status = 'Unknown'
    $repaired = $false
    $message = 'Ergebnis nicht erkannt.'

    if ($text -match '(?i)(konnte .*nicht reparieren|unable to fix|could not perform the requested operation|konnte den angeforderten Vorgang nicht)') {
        $status = 'Failed'
        $message = 'Beschaedigte Dateien konnten nicht vollstaendig repariert werden.'
    }
    elseif ($text -match '(?i)(keine Integrit.*tsverletzungen|did not find any integrity violations|no integrity violations)') {
        $status = 'Clean'
        $message = 'Keine Integritaetsverletzungen gefunden.'
    }
    elseif ($text -match '(?i)(erfolgreich repariert|successfully repaired)') {
        $status = 'Repaired'
        $repaired = $true
        $message = 'Beschaedigte Dateien wurden erfolgreich repariert.'
    }
    elseif ($ExitCode -ne 0) {
        $status = 'Failed'
        $message = "SFC meldete Exit-Code $ExitCode."
    }

    return [pscustomobject]@{
        Tool = 'SFC'
        Status = $status
        Repaired = $repaired
        ExitCode = $ExitCode
        Message = $message
    }
}

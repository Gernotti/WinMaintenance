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

    # sfc.exe liefert seine Ausgabe im Lauf ueber die native Pipeline als
    # UTF-16LE-Zeichen mit eingestreuten NUL-Bytes; der Logschreiber entfernt
    # sie, die an Get-SfcScanResult uebergebene Zeichenkette behaelt sie
    # jedoch. Ohne Entfernen passt kein Textmuster (Lauf 13.12.2026:
    # "SFC-Ergebnis: Unknown" trotz sauberer Meldung).
    $text = $text.Replace([string][char]0, '')

    # Unsichtbare Trenner und Sonderleerzeichen entfernen. Die deutsche
    # SFC-Meldung kann ein geschuetztes Leerzeichen (U+00A0) nach 'keine'
    # oder ein weiches Trennzeichen (U+00AD) innerhalb von
    # 'Integritaetsverletzungen' enthalten; beides zerreisst die Muster.
    $text = $text.Replace([string][char]0x00A0, ' ')
    $text = $text.Replace([string][char]0x2007, ' ')
    $text = $text.Replace([string][char]0x202F, ' ')
    $text = $text.Replace([string][char]0x00AD, '')
    $text = $text.Replace([string][char]0x200B, '')
    $text = $text.Replace([string][char]0x200C, '')
    $text = $text.Replace([string][char]0x200D, '')
    $text = $text.Replace([string][char]0xFEFF, '')

    $status = 'Unknown'
    $repaired = $false
    $message = 'Ergebnis nicht erkannt.'

    if ($text -match '(?is)(konnte .*nicht reparieren|unable to fix|could not perform the requested operation|konnte den angeforderten Vorgang nicht)') {
        $status = 'Failed'
        $message = 'Beschaedigte Dateien konnten nicht vollstaendig repariert werden.'
    }
    elseif ($text -match '(?is)(keine\s+Integrit.*?verletzungen|did not find any integrity violations|no integrity violations)') {
        $status = 'Clean'
        $message = 'Keine Integritaetsverletzungen gefunden.'
    }
    elseif ($text -match '(?is)(erfolgreich repariert|successfully repaired)') {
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

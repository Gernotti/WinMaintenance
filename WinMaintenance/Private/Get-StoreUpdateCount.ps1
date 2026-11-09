function Get-StoreUpdateCount {
    <#
    .SYNOPSIS
        Liest ausschliesslich explizite Update-Anzahlen aus der Store-Suchausgabe.
    .DESCRIPTION
        Unbekannte, widerspruechliche oder mehrdeutige Antworten sind Fehler.
        Tabellenzeilen werden niemals als Updates gezaehlt. Positive Header
        sind Formatannahmen; sie wurden nicht an einer echten positiven Suche verifiziert.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Output
    )

    $text = $Output -replace "$([char]27)\[[0-?]*[ -/]*[@-~]", ''
    $noUpdates = $text -match '(?im)^\s*(?:No updates (?:were )?found[.!]?|Keine (?:Updates|Aktualisierungen)(?: gefunden| verfuegbar| verfügbar)[.!]?)\s*$'
    $headers = [regex]::Matches($text, '(?im)^\s*(?:Updates available|Available updates)\s*\(([0-9]+) found\)\s*$')
    if ($headers.Count -eq 0 -and $noUpdates) { return 0 }
    if ($headers.Count -ne 1 -or $noUpdates) {
        throw 'Store-Update-Anzahl fehlt oder ist mehrdeutig. Unbekannte Suchausgabe; keine Installation gestartet.'
    }
    $count = 0
    if (-not [int]::TryParse($headers[0].Groups[1].Value, [ref]$count) -or $count -lt 1 -or $count -gt 1000) {
        throw 'Store-Update-Anzahl ist ungueltig (erlaubt: 1 bis 1000).'
    }
    return $count
}

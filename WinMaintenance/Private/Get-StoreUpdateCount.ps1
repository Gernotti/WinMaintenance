function Get-StoreUpdateCount {
    <#
    .SYNOPSIS
        Liest die Update-Anzahlen aus der Store-Suchausgabe.
    .DESCRIPTION
        Liest ausschliesslich explizite Update-Anzahlen. Die Kopfzeile
        "Updates available (N found)" wird mit Toleranz fuer umgebende
        Linienzeichnungszeichen erkannt (z. B. "── Updates available
        (2 found) ───"). Der Installationshinweis "Would you like to
        install the N Store update(s) now?" nennt den ueber die
        Store-CLI installierbaren (Store-managed)-Anteil; die Differenz
        zu N sind externe Anwendungen, die die CLI nicht installiert.
        Unbekannte, widerspruechliche oder mehrdeutige Antworten sind
        Fehler. Tabellenzeilen werden niemals als Updates gezaehlt.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Output
    )

    $text = $Output -replace "$([char]27)\[[0-?]*[ -/]*[@-~]", ''
    # Multiline-Anker ignorieren Zeilenenden mit CR ($ matcht nur vor \n), darum CR vorher entfernen.
    $text = $text -replace "`r", ''
    $noUpdates = $text -match '(?im)^\s*(?:No updates (?:were )?found[.!]?|Keine (?:Updates|Aktualisierungen)(?: gefunden| verfuegbar| verfügbar)[.!]?)\s*$'
    # Kopfzeile; Linienzeichnungszeichen ("─", "|") um den Text werden toleriert.
    $bar = '─|'
    $headers = [regex]::Matches($text, "(?im)^[ \t]*(?:[$bar][ \t]*)*(?:Updates available|Available updates)[ \t]*\(([0-9]+) found\)[ \t]*(?:[$bar][ \t]*)*$")
    if ($headers.Count -eq 0 -and $noUpdates) {
        return [pscustomobject]@{ TotalCount = 0; InstallableCount = 0 }
    }
    if ($headers.Count -ne 1 -or $noUpdates) {
        throw 'Store-Update-Anzahl fehlt oder ist mehrdeutig. Unbekannte Suchausgabe; keine Installation gestartet.'
    }
    $totalCount = 0
    if (-not [int]::TryParse($headers[0].Groups[1].Value, [ref]$totalCount) -or $totalCount -lt 1 -or $totalCount -gt 1000) {
        throw 'Store-Update-Anzahl ist ungueltig (erlaubt: 1 bis 1000).'
    }
    # Store-managed-Anteil aus dem Installationshinweis. Unbekannte oder
    # mehrdeutige Hinweise und Werte ausserhalb des Kopfwertes sind Fehler.
    $installableNotice = [regex]::Matches($text, '(?im)^[ \t]*Would you like to install the ([0-9]+) Store update\(s\) now\?.*')
    $installableCount = 0
    if ($installableNotice.Count -eq 1) {
        if (-not [int]::TryParse($installableNotice[0].Groups[1].Value, [ref]$installableCount) -or $installableCount -gt $totalCount) {
            throw 'Store-Update-Anzahl ist ungueltig (installierbarer Anteil fehlt oder uebersteigt die Kopfzeile).'
        }
    } elseif ($installableNotice.Count -gt 1) {
        throw 'Store-Update-Anzahl fehlt oder ist mehrdeutig. Unbekannte Suchausgabe; keine Installation gestartet.'
    } else {
        # Kein Installationshinweis: Sind ausschliesslich externe Anwendungen
        # gelistet ("External application updates"), installiert die CLI
        # erkennbar nichts. Sonst bleibt die Kopfanzahl die konservative
        # Annahme, dass alle gefundenen Updates ueber die CLI installierbar sind.
        if ($text -match '(?im)^[ \t]*External application updates? available') {
            $installableCount = 0
        } else {
            $installableCount = $totalCount
        }
    }
    return [pscustomobject]@{ TotalCount = $totalCount; InstallableCount = $installableCount }
}

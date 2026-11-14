function Get-SpybotScanReport {
    <#
    .SYNOPSIS
        Liest das Ergebnis des letzten Spybot-Scans aus den Reportdateien.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Spybot schreibt nach einem Scan
        automatisch zwei Auswertungen:

          Cleaning\<yyMMdd-hhmmss>.xml  - je gefundenem Punkt eine Zeile mit
                                         found/cleaned/error
          Logs\Checks.<yyMMdd-hhmm>.txt - Textbericht mit der Fundliste
                                         ("N items found.")

        Bevorzugt wird die Bereinigungsdatei, weil sie den Zustand jedes
        Punkts nach dem Loesen enthaelt. Fehlt sie (z. B. wenn nichts
        gefunden wurde), wird der Textbericht gelesen.

        Spybots Vermerk '<ftStatus>' im Bereinigungsauftrag ("Fehler bei
        Ueberpruefung!") ist kein Fund und bleibt bei der Zaehlung aussen vor.

        Gezaehlt werden alle Punkte der Bereinigungsdatei: Spybot setzt
        'found' auch dann auf 0, wenn ein Punkt beim Loesen nicht mehr
        vorhanden war (etwa eine bereits geloeschte Protokolldatei) - geloest
        wurde er trotzdem. 'cleaned' nennt die tatsaechlich geloesten Punkte,
        'error' die fehlgeschlagenen.

        Dateien werden nur beruecksichtigt, wenn sie nach dem uebergebenen
        Startzeitpunkt geschrieben wurden; damit zaehlen nur die Funde des
        gerade gelaufenen Scans und nicht die eines frueheren Laufs.

    .PARAMETER Since
        Beginn des Scans. Aeltere Dateien bleiben unberuecksichtigt.

    .PARAMETER DataDirectory
        Datenverzeichnis von Spybot (Standard: ProgramData).

    .PARAMETER LogPath
        Zieldatei fuer Hinweise (nicht lesbare Datei, fehlender Report).

    .OUTPUTS
        PSCustomObject mit Source, Kind, Items, Found, Cleaned und Errors.
        $null, wenn keine zum Lauf passende Datei vorhanden ist.

    .EXAMPLE
        Get-SpybotScanReport -Since (Get-Date).AddMinutes(-30)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [datetime]$Since,

        [string]$DataDirectory = 'C:\ProgramData\Spybot - Search & Destroy',

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $cleaningDirectory = Join-Path $DataDirectory 'Cleaning'
    $logDirectory = Join-Path $DataDirectory 'Logs'

    # Bereinigungsdatei: genauer Zustand je Punkt.
    $cleaningFile = $null
    if (Test-Path -LiteralPath $cleaningDirectory) {
        $cleaningFile = Get-ChildItem -LiteralPath $cleaningDirectory -Filter '*.xml' -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -ge $Since } |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 1
    }

    if ($null -ne $cleaningFile) {
        try {
            $document = New-Object System.Xml.XmlDocument
            $document.Load($cleaningFile.FullName)

            $items = @()
            foreach ($productNode in $document.SelectNodes('/cleaningInstructions/product')) {
                $productName = $productNode.GetAttribute('name')
                foreach ($entryNode in $productNode.ChildNodes) {
                    if ($entryNode.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
                    # '<ftStatus>' ist kein Fund, sondern Spybots Vermerk
                    # 'Fehler bei Ueberpruefung!' (z. B. unlesbare Datei).
                    # Mitgezaehlt wuerde die Fundzahl um eins zu hoch sein.
                    if ($entryNode.Name -eq 'ftStatus') { continue }

                    $found = $false
                    $cleaned = $false
                    $errorState = $false
                    $foundValue = $entryNode.GetAttribute('found')
                    $cleanedValue = $entryNode.GetAttribute('cleaned')
                    $errorValue = $entryNode.GetAttribute('error')
                    if ($foundValue -eq '1') { $found = $true }
                    if ($cleanedValue -eq '1') { $cleaned = $true }
                    if ($errorValue -eq '1') { $errorState = $true }

                    $items += [pscustomobject]@{
                        Product = $productName
                        Kind = $entryNode.Name
                        Item = $entryNode.GetAttribute('item')
                        Path = $entryNode.GetAttribute('path')
                        Found = $found
                        Cleaned = $cleaned
                        Error = $errorState
                    }
                }
            }

            return [pscustomobject]@{
                Source = $cleaningFile.FullName
                Kind = 'cleaning'
                Items = $items
                # 'found' bleibt in Spybots Datei 0, wenn ein Punkt beim
                # Loesen nicht mehr vorhanden war (z. B. bereits geloeschte
                # Protokolldatei) - geloest wurde er trotzdem. Gezaehlt werden
                # daher alle Punkte der Datei; 'cleaned' nennt die geloesten.
                Found = @($items).Count
                Cleaned = @($items | Where-Object { $_.Cleaned -and -not $_.Error }).Count
                Errors = @($items | Where-Object { $_.Error }).Count
            }
        }
        catch {
            "Bereinigungsdatei nicht lesbar ($($cleaningFile.Name)): $($_.Exception.Message)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
    }

    # Textbericht als Rueckfallebene (keine Bereinigung gelaufen).
    $checkFile = $null
    if (Test-Path -LiteralPath $logDirectory) {
        $checkFile = Get-ChildItem -LiteralPath $logDirectory -Filter 'Checks.*.txt' -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -ge $Since } |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 1
    }

    if ($null -eq $checkFile) { return $null }

    try {
        $items = @()
        foreach ($line in (Get-Content -LiteralPath $checkFile.FullName -Encoding UTF8 -ErrorAction Stop)) {
            $match = [regex]::Match($line, '^(?<product>[^:]+):\s+\[SBI \$[0-9A-Fa-f]+\]\s+(?<item>.+?)\s+\((?<kind>[^,]+),\s+(?<status>.+)\)\s*$')
            if (-not $match.Success) { continue }

            $status = $match.Groups['status'].Value
            $cleaned = ($status -notmatch 'nothing done')
            $items += [pscustomobject]@{
                Product = $match.Groups['product'].Value.Trim()
                Kind = $match.Groups['kind'].Value.Trim()
                Item = $match.Groups['item'].Value.Trim()
                Path = ''
                Found = $true
                Cleaned = $cleaned
                Error = $false
            }
        }

        return [pscustomobject]@{
            Source = $checkFile.FullName
            Kind = 'checks'
            Items = $items
            Found = @($items).Count
            Cleaned = @($items | Where-Object { $_.Cleaned }).Count
            Errors = @($items | Where-Object { $_.Error }).Count
        }
    }
    catch {
        "Textbericht nicht lesbar ($($checkFile.Name)): $($_.Exception.Message)" |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        return $null
    }
}

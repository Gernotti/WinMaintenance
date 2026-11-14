function Write-SpybotScanReport {
    <#
    .SYNOPSIS
        Schreibt die Funde eines Spybot-Scans ins Wartungslog.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Nimmt das Ergebnis von
        'Get-SpybotScanReport' und protokolliert zunaechst eine Kopfzeile

          'Funde: 5 (bereinigt 5, Fehler 0) - Quelle: Cleaning\261113-0813.xml'

        und danach je Fund eine Zeile mit Produkt, Punkt, Art und Ergebnis:

          '- 7-Zip: Folder history (Registrierungswert, bereinigt)'

        Aufgelistet werden alle Punkte der Bereinigungsdatei, auch solche mit
        found=0. Spybot setzt found auf 0, wenn der Punkt beim Loesen nicht
        mehr vorhanden war; geloest wurde er trotzdem. Solche Zeilen tragen den
        Zusatz 'beim Loesen nicht mehr vorhanden', damit die Liste zur
        Kopfzeile passt.

        Die Liste wird auf MaxItems Zeilen begrenzt; der Rest wird als
        '... und N weitere Funde' zusammengefasst, damit das Log bei vielen
        Usage Tracks lesbar bleibt.

    .PARAMETER Report
        Ergebnis von 'Get-SpybotScanReport'.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .PARAMETER MaxItems
        Maximale Anzahl aufgelisteter Funde (Standard 15).

    .EXAMPLE
        Write-SpybotScanReport -Report $report
    #>
    [CmdletBinding()]
    param(
        # Bewusst nicht mandatory: ohne Report gibt es nichts zu protokollieren.
        $Report = $null,

        [string]$LogPath = $script:MaintenanceLogFile,

        [int]$MaxItems = 15
    )

    if ($null -eq $Report) { return }

    $kindNames = @{
        file = 'Datei'
        registryvalue = 'Registrierungswert'
        'registry value' = 'Registrierungswert'
        registrykey = 'Registrierungsschluessel'
        'registry key' = 'Registrierungsschluessel'
        'registry change' = 'Registrierungsaenderung'
        folder = 'Ordner'
        directory = 'Ordner'
        process = 'Prozess'
        service = 'Dienst'
        hosts = 'Hosts-Eintrag'
        memory = 'Speicherbereich'
    }

    $sourceDirectory = Split-Path -Leaf (Split-Path -Parent $Report.Source)
    $sourceName = '{0}\{1}' -f $sourceDirectory, (Split-Path -Leaf $Report.Source)

    $headline = 'Funde: {0} (bereinigt {1}, Fehler {2}) - Quelle: {3}' -f $Report.Found, $Report.Cleaned, $Report.Errors, $sourceName
    $headline | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

    $relevant = @($Report.Items)
    $shown = 0
    foreach ($item in $relevant) {
        if ($shown -ge $MaxItems) { break }

        $kindText = $item.Kind
        if ($kindNames.ContainsKey([string]$item.Kind)) {
            $kindText = $kindNames[[string]$item.Kind]
        }

        if ($item.Error) {
            $statusText = 'Fehler beim Loesen'
        }
        elseif ($item.Cleaned -and $item.Found) {
            $statusText = 'bereinigt'
        }
        elseif ($item.Cleaned) {
            # found=0: Der Punkt war beim Loesen nicht mehr vorhanden. Die
            # Bereinigungsdatei nennt ihn trotzdem, deshalb steht er auch hier.
            $statusText = 'bereinigt, beim Loesen nicht mehr vorhanden'
        }
        else {
            $statusText = 'nicht bereinigt'
        }

        $name = $item.Item
        if ([string]::IsNullOrWhiteSpace($name)) { $name = $item.Path }
        if ([string]::IsNullOrWhiteSpace($name)) { $name = '(ohne Namen)' }

        ('  - {0}: {1} ({2}, {3})' -f $item.Product, $name, $kindText, $statusText) |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        $shown++
    }

    if ($relevant.Count -gt $shown) {
        ('  ... und {0} weitere Funde' -f ($relevant.Count - $shown)) |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
    }
}

function ConvertFrom-MaintenanceSecretsText {
    <#
    .SYNOPSIS
        Zerlegt den Text der WinMaintenance.secrets-Datei in Kopfzeile und Eintraege.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die optionale Kopfzeile mit
        Erstellungs- und Aenderungsmetadaten sowie die Zeilen
        'schluessel=<DPAPI-Hex>'. Leere Zeilen und Kommentarzeilen werden
        ignoriert; unbekannte Schluessel bleiben erhalten. Eine fehlende oder
        ungueltige Kopfzeile fuehrt zu HeaderValid = $false, die Eintraege
        werden trotzdem gelesen.

    .PARAMETER Text
        Inhalt der Secrets-Datei.

    .OUTPUTS
        PSCustomObject mit HeaderValid, CreatedVersion, CreatedAt,
        ModifiedVersion, ModifiedAt und Entries (OrderedDictionary).

    .EXAMPLE
        $parsed = ConvertFrom-MaintenanceSecretsText -Text $content
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string]$Text = ''
    )

    $result = [pscustomobject]@{
        HeaderValid = $false
        CreatedVersion = ''
        CreatedAt = ''
        ModifiedVersion = ''
        ModifiedAt = ''
        Entries = [ordered]@{}
    }

    if ([string]::IsNullOrEmpty($Text)) {
        return $result
    }

    $headerPattern = '^#\s*WinMaintenance\.secrets\s*\|\s*Erstellt:\s*([^,]+),\s*(.+?)\s*\|\s*Geaendert:\s*([^,]+),\s*(.+?)\s*$'
    $entryPattern = '^([A-Za-z0-9][A-Za-z0-9._-]*)\s*=\s*(.*?)\s*$'

    foreach ($rawLine in ($Text -split '\r?\n')) {
        $line = $rawLine.Trim()
        if ($line.Length -eq 0) {
            continue
        }
        if ($line.StartsWith('#')) {
            if (-not $result.HeaderValid -and $line -match $headerPattern) {
                $result.HeaderValid = $true
                $result.CreatedVersion = $Matches[1].Trim()
                $result.CreatedAt = $Matches[2].Trim()
                $result.ModifiedVersion = $Matches[3].Trim()
                $result.ModifiedAt = $Matches[4].Trim()
            }
            continue
        }
        if ($line -match $entryPattern) {
            $name = $Matches[1].Trim()
            $value = $Matches[2].Trim()
            if ($name.Length -gt 0 -and $value.Length -gt 0) {
                $existingKey = $null
                foreach ($key in @($result.Entries.Keys)) {
                    if ($key -ieq $name) {
                        $existingKey = $key
                        break
                    }
                }
                if ($null -ne $existingKey) {
                    $result.Entries[$existingKey] = $value
                }
                else {
                    $result.Entries[$name] = $value
                }
            }
        }
    }

    return $result
}

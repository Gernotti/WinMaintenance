function ConvertTo-MaintenanceSecretsText {
    <#
    .SYNOPSIS
        Erzeugt den Text der WinMaintenance.secrets-Datei.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Schreibt genau eine Kopfzeile mit
        erstellender/ändernder WinMaintenance-Version und den zugehoerigen
        Zeitstempeln sowie je Eintrag eine Zeile 'schluessel=<DPAPI-Hex>'.

    .PARAMETER CreatedVersion
        WinMaintenance-Version beim erstmaligen Anlegen der Datei.

    .PARAMETER CreatedAt
        Erstellungszeitpunkt im Format 'yyyy-MM-dd HH:mm:ss'.

    .PARAMETER ModifiedVersion
        WinMaintenance-Version der letzten Aenderung.

    .PARAMETER ModifiedAt
        Zeitpunkt der letzten Aenderung im Format 'yyyy-MM-dd HH:mm:ss'.

    .PARAMETER Entries
        Geordnete Liste aus Schluessel und DPAPI-verschluesseltem Wert.

    .OUTPUTS
        System.String

    .EXAMPLE
        $text = ConvertTo-MaintenanceSecretsText -CreatedVersion '0.64.0' -CreatedAt '2026-12-25 14:05:12' -ModifiedVersion '0.64.0' -ModifiedAt '2026-12-25 14:05:12' -Entries $entries
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CreatedVersion,

        [Parameter(Mandatory = $true)]
        [string]$CreatedAt,

        [Parameter(Mandatory = $true)]
        [string]$ModifiedVersion,

        [Parameter(Mandatory = $true)]
        [string]$ModifiedAt,

        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$Entries
    )

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("# WinMaintenance.secrets | Erstellt: $CreatedVersion, $CreatedAt | Geaendert: $ModifiedVersion, $ModifiedAt")
    foreach ($key in @($Entries.Keys)) {
        $value = [string]$Entries[$key]
        if ([string]::IsNullOrWhiteSpace($value)) {
            continue
        }
        $lines.Add("$key=$value")
    }

    return (($lines -join "`r`n") + "`r`n")
}

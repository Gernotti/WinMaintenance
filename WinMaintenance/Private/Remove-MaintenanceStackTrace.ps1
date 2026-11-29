function Remove-MaintenanceStackTrace {
    <#
    .SYNOPSIS
        Entfernt PowerShell-Aufrufspuren aus einer Fehlerausgabe.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Kindprozesse geben bei einem Fehler
        neben der Meldung auch die Aufrufspur aus ('bei <Funktion>,
        <Pfad>: Zeile 188'). Fuer das Tageslog ist das Rauschen: es nennt
        interne Dateien und Zeilennummern, hilft bei der Ursachensuche aber
        kaum. Diese Funktion entfernt solche Zeilen sowie die
        CategoryInfo-/FullyQualifiedErrorId-Zeilen.

        Die vollstaendige Ausgabe bleibt im Diagnose-Paket erhalten; nur der
        Logtext wird bereinigt. Die Meldung selbst (erste Zeile des Fehlers)
        bleibt stehen.

    .PARAMETER Text
        Fehlerausgabe des Kindprozesses.

    .EXAMPLE
        Remove-MaintenanceStackTrace -Text $capturedErr

    .OUTPUTS
        System.String mit der bereinigten Ausgabe.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Entfernt nur Zeilen aus einem uebergebenen Text; keine Datei wird geaendert.')]
    param(
        [AllowEmptyString()]
        [string]$Text = ''
    )

    if ([string]::IsNullOrEmpty($Text)) {
        return $Text
    }

    $kept = New-Object System.Collections.Generic.List[string]
    foreach ($line in ($Text -split "`r?`n")) {
        # Aufrufspur: 'bei <Funktion>, <Pfad>: Zeile 188' bzw.
        # 'at <Function>, <Path>: line 188'. Zusaetzlich die generischen
        # ScriptBlock-Zeilen ohne Zeilenangabe.
        if ($line -match '^\s*(bei|at)\s+.+(:\s*(Zeile|line)\s+\d+|:\d+\s*$|<ScriptBlock>)') {
            continue
        }
        if ($line -match '^\s*\+\s*(CategoryInfo|FullyQualifiedErrorId)\b') {
            continue
        }
        $kept.Add($line)
    }

    return ($kept -join [Environment]::NewLine)
}

function Format-MaintenanceUpdateOutput {
    <#
    .SYNOPSIS
        Formatiert eine Ausgabezeile von PSWindowsUpdate fuer das Tageslog.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. PSWindowsUpdate liefert Objekte vom
        Typ 'PSWindowsUpdate.WindowsUpdate', deren ToString() nur
        'System.__ComObject' ergibt. Die Umwandlung mit [string] macht das Log
        dadurch unbrauchbar. Diese Funktion liest die bekannten Eigenschaften
        (ComputerName, Status, KB, Size, Title, Result, RebootRequired) und
        erzeugt daraus eine kompakte Zeile. Andere Objekte werden ueber
        Out-String formatiert; Zeichenketten und ErrorRecords bleiben
        unveraendert.

    .PARAMETER InputObject
        Das zu formatierende Ausgabeobjekt.

    .EXAMPLE
        Format-MaintenanceUpdateOutput -InputObject $update
        # liefert z. B. 'Status=Installed; KB=KB5143579; Title=...'

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0)]
        [AllowNull()]
        $InputObject
    )

    if ($null -eq $InputObject) {
        return ''
    }

    if ($InputObject -is [string]) {
        return $InputObject
    }

    if ($InputObject -is [System.Management.Automation.ErrorRecord]) {
        return $InputObject.ToString()
    }

    $properties = $null
    try {
        $properties = $InputObject.PSObject.Properties
    }
    catch {
        $properties = $null
    }

    $propertyNames = @('ComputerName', 'Status', 'KB', 'Size', 'Title', 'Result', 'RebootRequired')
    $parts = New-Object System.Collections.Generic.List[string]
    if ($null -ne $properties) {
        foreach ($name in $propertyNames) {
            $property = $properties[$name]
            if ($null -eq $property) {
                continue
            }

            try {
                $value = $property.Value
            }
            catch {
                continue
            }

            if ($null -eq $value) {
                continue
            }

            $valueText = [string]$value
            if ([string]::IsNullOrWhiteSpace($valueText)) {
                continue
            }

            $parts.Add("$name=$valueText")
        }
    }

    if ($parts.Count -gt 0) {
        return ($parts -join '; ')
    }

    $formatted = ''
    try {
        $formatted = ($InputObject | Out-String -Width 4096).TrimEnd()
    }
    catch {
        $formatted = ''
    }

    if ([string]::IsNullOrWhiteSpace($formatted)) {
        return [string]$InputObject
    }

    return $formatted
}

function ConvertTo-MaintenancePowerShellLiteral {
    <#
    .SYNOPSIS
        Formatiert einfache Werte als PowerShell-Literal fuer Kindprozesse.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Unterstuetzt $null, Wahrheitswerte,
        Zahlen, Zeichenketten, Arrays sowie einfache Objekte (PSCustomObject
        und Dictionaries) mit diesen Werten, auch verschachtelt. Nicht
        unterstuetzte Typen liefern $null; der Aufrufer protokolliert das als
        Warnung. Zeichenketten werden mit einfachen Anfuehrungszeichen
        maskiert, Zahlen immer invariant formatiert.

    .PARAMETER Value
        Zu formatierender Wert.

    .PARAMETER Depth
        Rekursionstiefe (Standard 0); ab 8 wird abgebrochen.

    .OUTPUTS
        System.String oder $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        $Value,

        [int]$Depth = 0
    )

    if ($Depth -gt 8) { return $null }
    if ($null -eq $Value) { return '$null' }
    if ($Value -is [bool]) {
        if ($Value) { return '$true' }
        return '$false'
    }
    if ($Value -is [int] -or $Value -is [long] -or $Value -is [int16] -or
        $Value -is [byte] -or $Value -is [sbyte] -or $Value -is [uint16] -or
        $Value -is [uint32] -or $Value -is [uint64] -or
        $Value -is [double] -or $Value -is [single] -or $Value -is [decimal]) {
        return [string]::Format([Globalization.CultureInfo]::InvariantCulture, '{0}', $Value)
    }
    if ($Value -is [string] -or $Value -is [char]) {
        return "'" + ([string]$Value).Replace("'", "''") + "'"
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $parts = @()
        foreach ($key in @($Value.Keys | Sort-Object)) {
            $literal = ConvertTo-MaintenancePowerShellLiteral -Value $Value[$key] -Depth ($Depth + 1)
            if ($null -eq $literal) { return $null }
            $keyText = [string]$key
            if ($keyText -match '^[A-Za-z_][A-Za-z0-9_]*$') {
                $name = $keyText
            }
            else {
                $name = "'" + $keyText.Replace("'", "''") + "'"
            }
            $parts += "$name = $literal"
        }
        return '[pscustomobject]@{ ' + ($parts -join '; ') + ' }'
    }
    if ($Value.GetType().FullName -eq 'System.Management.Automation.PSCustomObject') {
        $parts = @()
        foreach ($property in $Value.PSObject.Properties) {
            $literal = ConvertTo-MaintenancePowerShellLiteral -Value $property.Value -Depth ($Depth + 1)
            if ($null -eq $literal) { return $null }
            $name = [string]$property.Name
            if ($name -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
                $name = "'" + $name.Replace("'", "''") + "'"
            }
            $parts += "$name = $literal"
        }
        return '[pscustomobject]@{ ' + ($parts -join '; ') + ' }'
    }
    if ($Value -is [System.Array]) {
        $items = @()
        foreach ($item in @($Value)) {
            $literal = ConvertTo-MaintenancePowerShellLiteral -Value $item -Depth ($Depth + 1)
            if ($null -eq $literal) { return $null }
            $items += $literal
        }
        return '@(' + ($items -join ', ') + ')'
    }
    return $null
}

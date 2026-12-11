function Format-MaintenanceVersionText {
    <#
    .SYNOPSIS
        Formatiert einen Versionswert als 'Major.Minor.Build[.Revision]'.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Akzeptiert ein [version]-Objekt,
        eine Zeichenkette sowie die nach einem ConvertFrom-Json-Rundlauf
        verbliebenen Objekte mit den Eigenschaften Major, Minor, Build und
        Revision. Ohne diese Normalisierung stuende in der Pester-Logzeile
        '@{Major=6; Minor=3; Build=0; Revision=-1; ...}' statt '6.3.0'.

        Eine Revision kleiner 0 (wie bei [version]'6.3.0') wird weggelassen;
        fehlende Build-/Revisionsteile werden nicht ergaenzt, damit die
        Ausgabe der Version entspricht, die das Modul gepinnt hat.

    .PARAMETER Value
        Der zu formatierende Wert. $null oder ein leerer Wert ergibt ''.

    .EXAMPLE
        Format-MaintenanceVersionText -Value ([version]'6.3.0')
        # liefert '6.3.0'

    .EXAMPLE
        Format-MaintenanceVersionText -Value ([pscustomobject]@{ Major = 6; Minor = 3; Build = 0; Revision = -1 })
        # liefert '6.3.0'

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Position = 0)]
        $Value
    )

    if ($null -eq $Value) {
        return ''
    }

    if ($Value -is [version]) {
        return $Value.ToString()
    }

    if ($Value -is [string]) {
        return $Value.Trim()
    }

    $major = $null
    $minor = $null
    $build = $null
    $revision = $null

    if ($Value -is [System.Collections.IDictionary]) {
        $major = $Value['Major']
        $minor = $Value['Minor']
        $build = $Value['Build']
        $revision = $Value['Revision']
    }
    else {
        $properties = $Value.PSObject.Properties
        if ($null -ne $properties['Major']) { $major = $properties['Major'].Value }
        if ($null -ne $properties['Minor']) { $minor = $properties['Minor'].Value }
        if ($null -ne $properties['Build']) { $build = $properties['Build'].Value }
        if ($null -ne $properties['Revision']) { $revision = $properties['Revision'].Value }
    }

    if ($null -eq $major -or $null -eq $minor) {
        return ([string]$Value).Trim()
    }

    $buildValue = if ($null -eq $build) { 0 } else { [int]$build }
    $text = '{0}.{1}.{2}' -f [int]$major, [int]$minor, $buildValue
    if ($null -ne $revision -and [int]$revision -ge 0) {
        $text = '{0}.{1}' -f $text, [int]$revision
    }
    return $text
}

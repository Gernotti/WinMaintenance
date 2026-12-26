function Get-MaintenanceActionPrelude {
    <#
    .SYNOPSIS
        Erzeugt Zuweisungen fuer Skriptvariablen, die eine Aktion im Kindprozess braucht.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Die Wartungsschritte laufen bei
        aktivem Watchdog in einem Kindprozess (siehe 'Invoke-MaintenanceStep'
        im Wartungsskript). In den Kindprozess wird nur der Quelltext der
        Aktion geschrieben; Skriptvariablen des Hauptskripts ($script:...)
        existieren dort nicht.

        Diese Funktion sammelt die in der Aktion referenzierten
        Skriptvariablen, formatiert ihre Werte als PowerShell-Literale und
        liefert daraus Zuweisungen, die vor der Aktion in den Kindprozess
        geschrieben werden. Damit wirken Unteroptionen wie 'spybotScan' oder
        'windowsUpdateCacheClear' auch im Kindprozess.

        Unterstuetzt werden Wahrheitswerte, Zahlen und Zeichenketten. Fuer
        andere Typen bleibt Literal leer; der Aufrufer protokolliert das als
        Warnung, weil die Variable im Kindprozess dann nicht zur Verfuegung
        steht.

    .PARAMETER ScriptBlock
        Die Aktion, die im Kindprozess ausgefuehrt wird.

    .PARAMETER Values
        Werte der Skriptvariablen (Name -> Wert), z. B. aus
        'Get-Variable -Scope Script'.

    .EXAMPLE
        Get-MaintenanceActionPrelude -ScriptBlock { if ($script:spybotScan) { Get-Date } } -Values @{ spybotScan = $true }

    .OUTPUTS
        PSCustomObject je Variable mit Name, Literal und TypeName.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [scriptblock]$ScriptBlock,

        [hashtable]$Values = @{}
    )

    $names = @()
    $variableNodes = $ScriptBlock.Ast.FindAll(
        { param($Node) $Node -is [System.Management.Automation.Language.VariableExpressionAst] },
        $true)
    foreach ($node in $variableNodes) {
        $path = $node.VariablePath.UserPath
        if ($path -notlike 'script:*') { continue }
        $name = $path.Substring('script:'.Length)
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        if ($names -notcontains $name) { $names += $name }
    }

    $result = @()
    foreach ($name in $names) {
        # Nicht vorhandene Variablen werden nicht uebernommen; im Kindprozess
        # verhalten sie sich dann wie bisher (StrictMode greift nicht).
        if (-not $Values.ContainsKey($name)) { continue }

        $value = $Values[$name]
        $typeName = if ($null -eq $value) { 'null' } else { $value.GetType().Name }
        $literal = $null

        if ($null -eq $value) {
            $literal = '$null'
        }
        elseif ($value -is [bool]) {
            if ($value) { $literal = '$true' } else { $literal = '$false' }
        }
        elseif ($value -is [int] -or $value -is [long] -or $value -is [int16] -or
            $value -is [byte] -or $value -is [double] -or $value -is [single] -or
            $value -is [decimal]) {
            $literal = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0}', $value)
        }
        elseif ($value -is [string]) {
            $literal = "'" + $value.Replace("'", "''") + "'"
        }
        elseif ($value -is [System.Array]) {
            $arrayItems = @($value)
            $stringItems = @($arrayItems | Where-Object { $_ -is [string] })
            if ($stringItems.Count -eq $arrayItems.Count) {
                $formattedItems = @($arrayItems | ForEach-Object { "'" + ([string]$_).Replace("'", "''") + "'" })
                $literal = '@(' + ($formattedItems -join ', ') + ')'
            }
        }

        $result += [pscustomobject]@{
            Name = $name
            Literal = $literal
            TypeName = $typeName
        }
    }

    return $result
}

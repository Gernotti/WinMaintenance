function Test-IsUnderProgramFilesRoot {
    <#
    .SYNOPSIS
        Prueft, ob ein Installationsort unterhalb von Program Files liegt.
    .DESCRIPTION
        Erlaubt sind ausschliesslich Pfade unterhalb von $env:ProgramFiles und
        ${env:ProgramFiles(x86)}. Der Wurzelordner selbst zaehlt nicht.
        Vergleich ist unabhaengig von Gross-/Kleinschreibung.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowEmptyString()]
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return $false
    }

    $candidate = $Path.TrimEnd('\')
    $roots = @($env:ProgramFiles, ${env:ProgramFiles(x86)}) |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        ForEach-Object { $_.TrimEnd('\') }

    foreach ($root in $roots) {
        if ($candidate.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}

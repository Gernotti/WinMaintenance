function Get-CondaEnvironmentPath {
    <#
    .SYNOPSIS
        Ermittelt die Conda-Environments ohne base.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die Environments ueber
        'conda env list --json' und den Basisordner ueber 'conda info --json'.
        Der Basisordner (base) wird ausgeschlossen. Liefert die verbleibenden
        Environment-Pfade in der Reihenfolge von conda.

    .PARAMETER CondaPath
        Vollstaendiger Pfad zur conda.exe bzw. conda.bat.

    .EXAMPLE
        Get-CondaEnvironmentPath -CondaPath 'C:\ProgramData\anaconda3\Scripts\conda.exe'

    .OUTPUTS
        String[] mit den Pfaden der Nicht-base-Environments.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CondaPath
    )

    $infoJson = ((& $CondaPath info --json) -join "`n")
    $basePrefix = $null
    try {
        $basePrefix = ($infoJson | ConvertFrom-Json).root_prefix
    }
    catch {
        Write-Verbose "Conda-Info konnte nicht gelesen werden: $($_.Exception.Message)"
    }

    if (-not $basePrefix) {
        $basePrefix = Split-Path -Path (Split-Path -Path $CondaPath -Parent) -Parent
    }

    $envJson = ((& $CondaPath env list --json) -join "`n")
    $environmentPaths = @()
    try {
        $environmentPaths = @(($envJson | ConvertFrom-Json).envs)
    }
    catch {
        throw "Conda-Environments konnten nicht gelesen werden: $($_.Exception.Message)"
    }

    $normalizedBase = [IO.Path]::GetFullPath($basePrefix).TrimEnd('\')

    foreach ($environmentPath in $environmentPaths) {
        if (-not $environmentPath) {
            continue
        }

        $normalizedPath = [IO.Path]::GetFullPath($environmentPath).TrimEnd('\')
        if ($normalizedPath -ne $normalizedBase) {
            $normalizedPath
        }
    }
}

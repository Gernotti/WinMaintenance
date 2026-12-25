function Get-MaintenanceModuleVersion {
    <#
    .SYNOPSIS
        Liefert die Version des geladenen WinMaintenance-Moduls.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Bevorzugt wird die Version des
        geladenen Moduls; fehlt sie (z. B. beim Dot-Sourcing), wird die
        ModuleVersion aus dem Manifest im Modulordner gelesen.

    .OUTPUTS
        System.String - Versionsnummer ohne Single-File-Suffix, z. B. '0.64.0'.

    .EXAMPLE
        $version = Get-MaintenanceModuleVersion
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $module = Get-Module -Name 'WinMaintenance' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $module -and $null -ne $module.Version) {
        $moduleVersion = [string]$module.Version
        if (-not [string]::IsNullOrWhiteSpace($moduleVersion)) {
            return $moduleVersion
        }
    }

    $moduleRoot = Split-Path -Parent -Path $PSScriptRoot
    $manifestPath = Join-Path -Path $moduleRoot -ChildPath 'WinMaintenance.psd1'
    if (Test-Path -LiteralPath $manifestPath) {
        try {
            $manifest = Import-PowerShellDataFile -LiteralPath $manifestPath -ErrorAction Stop
            $manifestVersion = [string]$manifest.ModuleVersion
            if (-not [string]::IsNullOrWhiteSpace($manifestVersion)) {
                return $manifestVersion
            }
        }
        catch {
            Write-Verbose "ModuleVersion nicht aus Manifest lesbar: $($_.Exception.Message)"
        }
    }

    return '0.0.0'
}

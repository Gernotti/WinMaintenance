function Get-RequiredPesterVersion {
    <#
    .SYNOPSIS
        Liefert die projektweit gepinnte Pester-Version.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Die verbindliche Pester-Version
        steht im Modulmanifest unter
        'PrivateData.WinMaintenance.PesterVersion'. CLI-Aktualisierung,
        Test-Runner, Performance-Messung und Dokumentation verwenden diesen
        einen Wert, damit ein Versionswechsel im gesamten Projekt greift.

        Bevorzugt wird das bereits geladene Modulobjekt; fuer Kindprozesse ohne
        geladenes Modul wird der Wert aus dem Manifest gelesen. Windows
        PowerShell 5.1 stellt 'Import-PowerShellDataFile' nicht in allen
        Installationen bereit, deshalb gibt es einen Text-Fallback.

    .EXAMPLE
        Get-RequiredPesterVersion

    .OUTPUTS
        System.Version mit der gepinnten Pester-Version.
    #>
    [CmdletBinding()]
    [OutputType([version])]
    param()

    $module = Get-Module -Name 'WinMaintenance' -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -eq 'WinMaintenance' } |
        Select-Object -First 1
    if ($null -ne $module -and
        $module.PSObject.Properties.Name -contains 'PrivateData' -and
        $null -ne $module.PrivateData) {
        $privateData = $module.PrivateData
        if ($privateData -is [hashtable] -and $privateData.ContainsKey('WinMaintenance')) {
            $projectData = $privateData['WinMaintenance']
            if ($projectData -is [hashtable] -and $projectData.ContainsKey('PesterVersion')) {
                $value = [string]$projectData['PesterVersion']
                if (-not [string]::IsNullOrWhiteSpace($value)) {
                    return [version]$value
                }
            }
        }
    }

    $manifestPath = Join-Path -Path (Split-Path -Parent $PSScriptRoot) -ChildPath 'WinMaintenance.psd1'
    if (Test-Path -LiteralPath $manifestPath) {
        if (Get-Command -Name 'Import-PowerShellDataFile' -ErrorAction SilentlyContinue) {
            $data = Import-PowerShellDataFile -LiteralPath $manifestPath -ErrorAction Stop
            $privateData = $data['PrivateData']
            if ($privateData -is [hashtable] -and $privateData.ContainsKey('WinMaintenance')) {
                $projectData = $privateData['WinMaintenance']
                if ($projectData -is [hashtable] -and $projectData.ContainsKey('PesterVersion')) {
                    $value = [string]$projectData['PesterVersion']
                    if (-not [string]::IsNullOrWhiteSpace($value)) {
                        return [version]$value
                    }
                }
            }
        }

        $text = Get-Content -LiteralPath $manifestPath -Raw
        if ($text -match "(?m)^\s*PesterVersion\s*=\s*'([^']+)'") {
            return [version]$Matches[1]
        }
    }

    throw "Die Pester-Version ist im Modulmanifest nicht hinterlegt (PrivateData.WinMaintenance.PesterVersion)."
}

function Get-ReaAgentsInstalledVersion {
    <#
    .SYNOPSIS
        Liest die installierte Version des globalen npm-Pakets rea-agents.
    .OUTPUTS
        System.String oder $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $candidates = @()
    if ($env:APPDATA) {
        $candidates += Join-Path $env:APPDATA 'npm\node_modules\rea-agents\package.json'
    }
    $reaCommand = Get-Command -Name 'rea' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $reaCommand -and $reaCommand.CommandType -eq 'Application') {
        $source = [string]$reaCommand.Source
        if ($source -match '^(.+?\\node_modules\\rea-agents)\\') {
            $candidates += Join-Path $Matches[1] 'package.json'
        }
    }
    foreach ($path in $candidates) {
        if (-not (Test-Path -LiteralPath $path)) { continue }
        try {
            $package = Get-Content -LiteralPath $path -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
            if ($null -ne $package.PSObject.Properties['version'] -and -not [string]::IsNullOrWhiteSpace([string]$package.version)) {
                return [string]$package.version
            }
        }
        catch {
            continue
        }
    }
    return $null
}

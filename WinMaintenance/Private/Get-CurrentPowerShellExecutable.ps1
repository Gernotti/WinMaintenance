function Get-CurrentPowerShellExecutable {
    <#
    .SYNOPSIS
        Beschreibt die PowerShell-Engine des laufenden Prozesses.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Seit 0.49.0 gibt es keine
        bevorzugte Engine mehr: Ein Lauf bleibt bei der PowerShell-Version,
        aus der er gestartet wurde. Diese Funktion liefert den Pfad der
        laufenden Engine, ihre Version und den dazu passenden
        PSModulePath-Standard.

        Der Pfad stammt aus dem laufenden Prozess; damit funktionieren auch
        der UAC-Neustart und de-elevierte Kindprozesse mit derselben Engine.

    .PARAMETER Force
        Ermittlung erneut ausfuehren (Cache umgehen).

    .EXAMPLE
        (Get-CurrentPowerShellExecutable).Path

    .OUTPUTS
        PSCustomObject mit Path, Version, MajorVersion, IsPowerShell7,
        PSEdition, Engine und ModulePath.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [switch]$Force
    )

    if (-not $Force -and $null -ne $script:CurrentPowerShellCache) {
        return $script:CurrentPowerShellCache
    }

    $path = $null
    try {
        $path = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    }
    catch {
        Write-Verbose "Prozesspfad nicht lesbar: $($_.Exception.Message)"
    }
    if ([string]::IsNullOrWhiteSpace($path)) {
        try {
            $path = (Get-Process -Id $PID -ErrorAction Stop).Path
        }
        catch {
            Write-Verbose "Prozesspfad nicht ermittelbar: $($_.Exception.Message)"
        }
    }
    if ([string]::IsNullOrWhiteSpace($path)) {
        $executableName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
        $path = Join-Path $PSHOME $executableName
    }

    $version = [string]$PSVersionTable.PSVersion
    $majorVersion = [int]$PSVersionTable.PSVersion.Major
    $isPowerShell7 = ($PSVersionTable.PSEdition -eq 'Core' -and $majorVersion -ge 7)
    $engineLabel = if ($isPowerShell7) {
        "PowerShell $majorVersion"
    }
    elseif ($PSVersionTable.PSEdition -eq 'Core') {
        "PowerShell $majorVersion"
    }
    else {
        "Windows PowerShell $majorVersion"
    }

    $modulePath = Get-MaintenanceEngineModulePath -PowerShellPath $path

    $result = [pscustomobject]@{
        Path = $path
        Version = $version
        MajorVersion = $majorVersion
        IsPowerShell7 = $isPowerShell7
        PSEdition = [string]$PSVersionTable.PSEdition
        Engine = $engineLabel
        ModulePath = $modulePath
    }
    $script:CurrentPowerShellCache = $result
    return $result
}

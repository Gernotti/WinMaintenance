function Get-MaintenanceEngineModulePath {
    <#
    .SYNOPSIS
        Ermittelt den PSModulePath-Standardwert einer PowerShell-Engine.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Startet die angegebene Engine
        einmalig ohne geerbten PSModulePath und liest deren Standardwert aus.
        So enthaelt ein Kindprozess keinen Modulpfad einer fremden Engine
        (beispielsweise die WindowsApps-Module von PowerShell 7 in einer
        Windows-PowerShell-5.1-Sitzung); genau das liess am 14.12.2026 den
        Import von Microsoft.PowerShell.Security mit doppelten Typdaten
        scheitern.

        Ist ein Testaufruf nicht moeglich, liefert die Funktion einen
        dokumentierten Rueckfall aus PSHOME und den Standard-Modulordnern.

        Das Ergebnis wird je Engine-Pfad zwischengespeichert.

    .PARAMETER PowerShellPath
        Pfad der Engine. Ohne Angabe wird die laufende Engine verwendet.

    .PARAMETER Force
        Ermittlung erneut ausfuehren (Cache umgehen).

    .EXAMPLE
        Get-MaintenanceEngineModulePath -PowerShellPath 'C:\Program Files\PowerShell\7\pwsh.exe'

    .OUTPUTS
        System.String mit dem PSModulePath der Engine.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$PowerShellPath,

        [switch]$Force
    )

    if ([string]::IsNullOrWhiteSpace($PowerShellPath)) {
        $executableName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
        $PowerShellPath = Join-Path $PSHOME $executableName
    }

    $cacheKey = $PowerShellPath.ToLowerInvariant()
    if (-not $Force -and $null -ne $script:EngineModulePathCache -and $script:EngineModulePathCache.ContainsKey($cacheKey)) {
        return [string]$script:EngineModulePathCache[$cacheKey]
    }

    $modulePath = $null
    try {
        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = $PowerShellPath
        $startInfo.Arguments = '-NoProfile -NonInteractive -Command "$env:PSModulePath"'
        $startInfo.UseShellExecute = $false
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.CreateNoWindow = $true
        try {
            # Ohne geerbten Pfad berechnet die Engine ihren eigenen Standard
            # aus der Installationslage und den Registry-Eintraegen.
            $startInfo.EnvironmentVariables.Remove('PSModulePath')
        }
        catch {
            Write-Verbose "PSModulePath nicht aus der Kindumgebung entfernbar: $($_.Exception.Message)"
        }

        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $startInfo
        try {
            $null = $process.Start()
            $outTask = $process.StandardOutput.ReadToEndAsync()
            $errTask = $process.StandardError.ReadToEndAsync()
            if ($process.WaitForExit(15000)) {
                $modulePath = $outTask.GetAwaiter().GetResult().Trim()
                $null = $errTask.GetAwaiter().GetResult()
            }
            else {
                try { $process.Kill() } catch { Write-Verbose "Engine-Testaufruf nicht beendbar: $($_.Exception.Message)" }
                Write-Verbose "Engine '$PowerShellPath' hat den Modulpfad-Testaufruf nicht beantwortet."
            }
        }
        finally {
            try { $process.Dispose() } catch { Write-Verbose "Prozessobjekt nicht freigegeben: $($_.Exception.Message)" }
        }
    }
    catch {
        Write-Verbose "Modulpfad von '$PowerShellPath' nicht ermittelbar: $($_.Exception.Message)"
    }

    if ([string]::IsNullOrWhiteSpace($modulePath)) {
        $executableName = [IO.Path]::GetFileName($PowerShellPath)
        $parts = New-Object System.Collections.Generic.List[string]
        if ($executableName -ieq 'pwsh.exe') {
            $parts.Add((Join-Path $env:USERPROFILE 'Documents\PowerShell\Modules')) | Out-Null
            $parts.Add((Join-Path $env:ProgramFiles 'PowerShell\Modules')) | Out-Null
            $parts.Add((Join-Path $PSHOME 'Modules')) | Out-Null
        }
        else {
            $parts.Add((Join-Path $env:USERPROFILE 'Documents\WindowsPowerShell\Modules')) | Out-Null
            $parts.Add((Join-Path $env:ProgramFiles 'WindowsPowerShell\Modules')) | Out-Null
            $parts.Add((Join-Path $PSHOME 'Modules')) | Out-Null
        }
        $modulePath = ($parts | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join ';'
    }

    if ($null -eq $script:EngineModulePathCache) {
        $script:EngineModulePathCache = @{}
    }
    $script:EngineModulePathCache[$cacheKey] = $modulePath
    return [string]$modulePath
}

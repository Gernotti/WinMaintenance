function Invoke-UnelevatedScript {
    <#
    .SYNOPSIS
        Fuehrt ein PowerShell-Skript im Benutzerkontext aus.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Startet ein Skript ueber
        'powershell.exe -File' in einem de-elevierten Prozess (Task Scheduler)
        und liefert den Exit-Code zurueck. Die Ausgabe des Kindprozesses wird
        an die angegebene Logdatei angehaengt.

    .PARAMETER ScriptPath
        Vollstaendiger Pfad des auszufuehrenden PowerShell-Skripts.

    .PARAMETER LogFile
        Zieldatei fuer die Ausgabe des Kindprozesses.

    .PARAMETER WorkingDirectory
        Arbeitsverzeichnis des Kindprozesses.

    .PARAMETER TimeoutMinutes
        Maximale Wartezeit in Minuten (Standard 240).

    .OUTPUTS
        Int32. Exit-Code des Kindprozesses.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ScriptPath,

        [Parameter(Mandatory = $true)]
        [string]$LogFile,

        [string]$WorkingDirectory = $env:USERPROFILE,

        [int]$TimeoutMinutes = 240
    )

    $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    return Invoke-UnelevatedCommand -FilePath $powerShellPath -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $ScriptPath) -LogFile $LogFile -WorkingDirectory $WorkingDirectory -TimeoutMinutes $TimeoutMinutes
}

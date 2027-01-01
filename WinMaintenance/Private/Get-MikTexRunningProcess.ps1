function Get-MikTexRunningProcess {
    <#
    .SYNOPSIS
        Ermittelt laufende MiKTeX-Programme aus dem Binärverzeichnis.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Während eines laufenden MiKTeX-
        Kompiliervorgangs (z. B. xelatex oder miktex-dvipdfmx) hält MiKTeX
        die FNDB-Dateien gesperrt. 'miktex fndb refresh' scheitert dann mit
        Windows API error 32. Die Funktion liefert die laufenden Prozesse,
        deren Executable im selben Binärverzeichnis wie miktex.exe liegt,
        damit das Update die FNDB-Aktualisierung überspringen kann, statt den
        ganzen Schritt scheitern zu lassen.

    .PARAMETER MikTexCommand
        Pfad oder Befehlsname des gefundenen MiKTeX-Kommandos.

    .EXAMPLE
        Get-MikTexRunningProcess -MikTexCommand 'C:\LaTeX\MiKTeX\miktex\bin\x64\miktex.exe'

    .OUTPUTS
        PSCustomObject[] mit Name und Id der laufenden Prozesse.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$MikTexCommand
    )

    $mikTexPath = $null
    if (Test-Path -LiteralPath $MikTexCommand -PathType Leaf) {
        $mikTexPath = (Resolve-Path -LiteralPath $MikTexCommand).Path
    }
    else {
        $command = Get-Command -Name $MikTexCommand -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $command -and $command.CommandType -eq 'Application' -and $command.Source) {
            $mikTexPath = $command.Source
        }
    }
    if ([string]::IsNullOrWhiteSpace($mikTexPath)) { return @() }

    $binDirectory = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($mikTexPath))
    if ([string]::IsNullOrWhiteSpace($binDirectory)) { return @() }

    $result = @()
    try {
        $processes = @(Get-CimInstance -ClassName Win32_Process -ErrorAction Stop)
        foreach ($process in $processes) {
            if ([string]::IsNullOrWhiteSpace([string]$process.ExecutablePath)) { continue }
            $processDirectory = ''
            try { $processDirectory = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath([string]$process.ExecutablePath)) }
            catch { continue }
            if ($processDirectory -ine $binDirectory) { continue }
            $result += [pscustomobject]@{
                Name = [string]$process.Name
                Id = [int]$process.ProcessId
            }
        }
    }
    catch {
        Write-Verbose "MiKTeX-Prozesse nicht ermittelbar: $($_.Exception.Message)"
    }
    return @($result)
}

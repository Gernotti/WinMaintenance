function Get-MikTexCommand {
    <#
    .SYNOPSIS
        Ermittelt das MiKTeX-Kommando (miktex.exe) auf dem System.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liefert den Aufruf fuer MiKTeX in
        dieser Reihenfolge:

        1. Ein per Get-Command gefundenes Kommando 'miktex' (PATH oder
           Test-Stub). Bei Anwendungen wird der vollstaendige Pfad zurueck-
           gegeben, bei Funktionen/Cmdlets der Befehlsname, damit Test-Mocks
           greifen.
        2. Die ueblichen Installationspfade (Program Files, C:\LaTeX\MiKTeX,
           Benutzerinstallation).

        Ist MiKTeX nicht installiert, wird $null zurueckgegeben.

    .EXAMPLE
        Get-MikTexCommand

    .OUTPUTS
        String mit Pfad oder Befehlsname, sonst $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $command = Get-Command -Name 'miktex' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $command) {
        if ($command.CommandType -eq 'Application') {
            return $command.Source
        }

        return $command.Name
    }

    $candidates = @()
    if ($env:ProgramFiles) {
        $candidates += (Join-Path $env:ProgramFiles 'MiKTeX\miktex\bin\x64\miktex.exe')
    }
    $candidates += 'C:\LaTeX\MiKTeX\miktex\bin\x64\miktex.exe'
    if (${env:ProgramFiles(x86)}) {
        $candidates += (Join-Path ${env:ProgramFiles(x86)} 'MiKTeX\miktex\bin\miktex.exe')
    }
    if ($env:LOCALAPPDATA) {
        $candidates += (Join-Path $env:LOCALAPPDATA 'Programs\MiKTeX\miktex\bin\x64\miktex.exe')
    }

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) {
            return $candidate
        }
    }

    return $null
}

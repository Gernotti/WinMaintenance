function Get-WingetCommand {
    <#
    .SYNOPSIS
        Ermittelt das winget-Kommando (winget.exe) auf dem System.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liefert den Aufruf fuer winget in
        dieser Reihenfolge:

        1. Ein per Get-Command gefundenes Kommando 'winget' (PATH oder
           Test-Stub). Bei Anwendungen wird der vollstaendige Pfad zurueck-
           gegeben, bei Funktionen/Cmdlets der Befehlsname, damit Test-Mocks
           greifen.
        2. %LOCALAPPDATA%\Microsoft\WindowsApps\winget.exe (App-Installer-
           Shim, falls der Pfad nicht im PATH liegt).

        Ist winget nicht installiert, wird $null zurueckgegeben.

    .EXAMPLE
        Get-WingetCommand

    .OUTPUTS
        String mit Pfad oder Befehlsname, sonst $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $command = Get-Command -Name 'winget' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $command) {
        if ($command.CommandType -eq 'Application') {
            return $command.Source
        }

        return $command.Name
    }

    if ($env:LOCALAPPDATA) {
        $candidate = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
        if (Test-Path -LiteralPath $candidate) {
            return $candidate
        }
    }

    return $null
}

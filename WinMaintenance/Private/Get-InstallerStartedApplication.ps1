function Get-InstallerStartedApplication {
    <#
    .SYNOPSIS
        Liefert Anwendungen, die Paket-Installer nach einem Upgrade selbst starten.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ein Paket-Upgrade kann Programme
        starten, die der Benutzer nicht angefordert hat; sie bleiben sonst im
        Vordergrund oder im Infobereich stehen. Update-ChocolateyPackage beendet
        sie nach dem Schritt ueber Stop-InstallerStartedApplication wieder.

        Derzeit:

            Ollama  Das Setup startet die Tray-App ('ollama app') und den
                    Server ('ollama'). Beide laufen nach dem Upgrade weiter,
                    obwohl der Benutzer nur 'choco upgrade all' wollte.

        Erweiterung: Fuer ein weiteres Programm genuegt ein Eintrag in der
        Liste; Update-ChocolateyPackage muss nicht angepasst werden. 'Name'
        erscheint im Tageslog, 'ProcessName' enthaelt die Prozessnamen ohne
        Dateiendung.

    .EXAMPLE
        Get-InstallerStartedApplication

    .OUTPUTS
        PSCustomObject[] mit Name, ProcessName und Description.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    return @(
        [pscustomobject]@{
            Name = 'Ollama'
            ProcessName = @('ollama app', 'ollama')
            Description = 'Ollama-Tray-App und Server (das Setup startet beide)'
        }
    )
}

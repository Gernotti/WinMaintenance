function Get-DevCacheDefinition {
    <#
    .SYNOPSIS
        Liefert die konfigurierten Cache-Bereinigungen fuer Entwicklerwerkzeuge.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liefert eine Liste von
        Cache-Bereinigungen; jede Definition besteht aus Name, Command,
        Arguments und Description. 'Clear-DevCache' fuehrt die Eintraege der
        Reihe nach aus.

        Erweiterung: Fuer eine weitere Cache-Bereinigung genuegt ein
        zusaetzlicher Eintrag in der Liste unten. 'Clear-DevCache' muss dafuer
        nicht angepasst werden. Vorlage:

            [pscustomobject]@{
                Name        = 'eindeutiger Name'
                Command     = 'befehl-oder-pfad'
                Arguments   = @('argument1', 'argument2')
                Description = 'kurze Beschreibung'
            }

        Fehlt der Befehl auf dem System, wird der Eintrag uebersprungen.

    .EXAMPLE
        Get-DevCacheDefinition

    .OUTPUTS
        PSCustomObject[] mit den Eigenschaften Name, Command, Arguments und
        Description.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    @(
        [pscustomobject]@{
            Name = 'pip'
            Command = 'python'
            Arguments = @('-m', 'pip', 'cache', 'purge')
            Description = 'Python-pip-Paketcache'
        },
        [pscustomobject]@{
            Name = 'NuGet'
            Command = 'dotnet'
            Arguments = @('nuget', 'locals', 'all', '--clear')
            Description = 'NuGet-Caches der dotnet-CLI'
        }
    )
}

function Get-CliToolDefinition {
    <#
    .SYNOPSIS
        Liefert die konfigurierten Aktualisierungen fuer Kommandozeilentools.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liefert eine Liste von
        CLI-Aktualisierungen; jede Definition besteht aus Name, Command,
        Arguments und Description. 'Update-CliTool' fuehrt die Eintraege der
        Reihe nach aus.

        Erweiterung: Fuer ein weiteres Werkzeug genuegt ein zusaetzlicher
        Eintrag in der Liste unten. 'Update-CliTool' muss dafuer nicht
        angepasst werden. Vorlage:

            [pscustomobject]@{
                Name = 'eindeutiger Name'
                Command = 'befehl-oder-pfad'
                Arguments = @('argument1', 'argument2')
                Description = 'kurze Beschreibung'
            }

        Fehlt der Befehl auf dem System, wird der Eintrag uebersprungen.

    .EXAMPLE
        Get-CliToolDefinition

    .OUTPUTS
        PSCustomObject[] mit den Eigenschaften Name, Command, Arguments und
        Description.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    @(
        [pscustomobject]@{
            Name = 'opencode'
            Command = 'opencode'
            Arguments = @('update')
            Description = 'OpenCode-Kommandozeile'
        },
        [pscustomobject]@{
            Name = 'opencode-plugins'
            Command = 'opencode'
            Arguments = @('plugin', 'update')
            Description = 'OpenCode-Plugins'
        },
        [pscustomobject]@{
            Name = 'openspec'
            Command = 'npm.cmd'
            Arguments = @('install', '-g', '@fission-ai/openspec')
            Description = 'OpenSpec-CLI (npm, global)'
        },
        [pscustomobject]@{
            Name = 'llmfit'
            Command = 'llmfit.exe'
            Arguments = @('update')
            Description = 'llmfit-Modelldatenbank (HuggingFace)'
        },
        [pscustomobject]@{
            Name = 'pi'
            Command = 'pi'
            Arguments = @('update')
            Description = 'pi-Agent'
        },
        [pscustomobject]@{
            Name = 'pi-extensions'
            Command = 'pi'
            Arguments = @('update', '--extensions')
            Description = 'pi-Agent-Erweiterungen'
        }
    )
}

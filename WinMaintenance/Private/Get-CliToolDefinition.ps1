function Get-CliToolDefinition {
    <#
    .SYNOPSIS
        Liefert die konfigurierten Aktualisierungen fuer Kommandozeilentools.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liefert eine Liste von
        CLI-Aktualisierungen; jede Definition besteht aus Name, Command,
        Arguments, Description und UpToDatePattern. 'Update-CliTool' fuehrt die
        Eintraege der Reihe nach aus. Trifft ein Muster aus UpToDatePattern auf
        die Ausgabe des Werkzeugs zu, gilt der Eintrag als 'bereits aktuell'
        statt als 'aktualisiert'.

        Erweiterung: Fuer ein weiteres Werkzeug genuegt ein zusaetzlicher
        Eintrag in der Liste unten. 'Update-CliTool' muss dafuer nicht
        angepasst werden. Vorlage:

            [pscustomobject]@{
                Name = 'eindeutiger Name'
                Command = 'befehl-oder-pfad'
                Arguments = @('argument1', 'argument2')
                Description = 'kurze Beschreibung'
                UpToDatePattern = @('bereits aktuell')
            }

        Fehlt der Befehl auf dem System, wird der Eintrag uebersprungen.

    .EXAMPLE
        Get-CliToolDefinition

    .OUTPUTS
        PSCustomObject[] mit den Eigenschaften Name, Command, Arguments,
        Description und UpToDatePattern.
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
            UpToDatePattern = @('already installed', 'upgrade skipped')
        },
        [pscustomobject]@{
            Name = 'opencode-plugins'
            Command = 'opencode'
            Arguments = @('plugin', 'update')
            Description = 'OpenCode-Plugins'
            UpToDatePattern = @('No plugin updates available')
        },
        [pscustomobject]@{
            Name = 'openspec'
            Command = 'npm.cmd'
            Arguments = @('install', '-g', '@fission-ai/openspec')
            Description = 'OpenSpec-CLI (npm, global)'
            UpToDatePattern = @('(?m)^\s*up to date\b')
        },
        [pscustomobject]@{
            Name = 'llmfit'
            Command = 'llmfit.exe'
            Arguments = @('update')
            Description = 'llmfit-Modelldatenbank (HuggingFace)'
            UpToDatePattern = @('No new models found', 'cache is up to date')
        },
        [pscustomobject]@{
            Name = 'pi'
            Command = 'pi'
            Arguments = @('update')
            Description = 'pi-Agent'
            UpToDatePattern = @('already up to date')
        },
        [pscustomobject]@{
            Name = 'pi-extensions'
            Command = 'pi'
            Arguments = @('update', '--extensions')
            Description = 'pi-Agent-Erweiterungen'
            UpToDatePattern = @('already up to date')
        }
    )
}

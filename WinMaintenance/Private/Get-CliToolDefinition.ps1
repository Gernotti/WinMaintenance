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

        Optional kann ein Eintrag ein 'VersionCheck'-Objekt tragen. Dann
        vergleicht 'Update-CliTool' vor dem Update die installierte mit der
        verfuegbaren Version und ueberspringt den Update-Befehl, wenn keine
        neuere Version vorliegt. Fuer npm-Werkzeuge verhindert das die
        wiederholte Neuinstallation, die npm sonst als 'changed N packages'
        meldet. Fehlt die Pruefung oder schlaegt sie fehl, laeuft der
        Update-Befehl wie bisher.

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
            # npm install -g meldet auch ohne Versionsaenderung "changed 66
            # packages". Deshalb zuerst Versionen vergleichen und nur bei einer
            # neueren Fassung installieren.
            VersionCheck = [pscustomobject]@{
                InstalledCommand = 'npm.cmd'
                InstalledArguments = @('ls', '-g', '@fission-ai/openspec', '--depth=0', '--json')
                InstalledPattern = '"version"\s*:\s*"([^"]+)"'
                LatestCommand = 'npm.cmd'
                LatestArguments = @('view', '@fission-ai/openspec', 'version')
                LatestPattern = '(?m)^\s*([0-9]+\.[0-9]+\.[0-9]+[0-9A-Za-z.+-]*)\s*$'
            }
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

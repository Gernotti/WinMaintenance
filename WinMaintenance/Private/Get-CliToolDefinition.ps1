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
        verfuegbaren Version. Ist die installierte Version nicht ermittelbar,
        wird der Eintrag als nicht installiert beziehungsweise nicht
        feststellbar uebersprungen; es wird nie blind installiert oder
        aktualisiert. Eine Aktualisierung erfolgt nur bei nachweislich neuerer
        Version. Optional erzwingt 'AlwaysUpdate' den Primaerbefehl auch ohne
        neuere Version (z. B. 'openspec update' fuer die Skills), waehrend
        'NewerVersionArguments' zusaetzlich nur bei neuerer Version laeuft
        (z. B. 'openspec install' fuer die Standalone-Binaerdatei).
        'WorkingDirectory' setzt das Arbeitsverzeichnis (z. B. Benutzerprofil
        fuer globale Skills). 'NoopOutputPattern' mit 'NoopOutputReason' stuft
        eine erwartete Meldung wie 'No OpenSpec directory found' als
        uebersprungen statt als Fehler ein.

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
            Command = 'openspec'
            Arguments = @('update')
            Description = 'OpenSpec-CLI (Standalone)'
            UpToDatePattern = @('up to date')
            # 'openspec update' pflegt die Installations-/Skill-Dateien und
            # laeuft daher bei jedem Lauf. Die Standalone-Binaerdatei wird nur
            # bei nachweislich neuerer Version ueber 'openspec install'
            # ersetzt. Laeuft im Benutzerprofil, damit keine projektlokalen
            # Dateien veraendert werden.
            AlwaysUpdate = $true
            NewerVersionArguments = @('install')
            WorkingDirectory = $env:USERPROFILE
            NoopOutputPattern = @('No OpenSpec directory found')
            NoopOutputReason = 'Keine projektlokalen oder globalen OpenSpec-Installationsdateien gefunden'
            VersionCheck = [pscustomobject]@{
                InstalledCommand = 'openspec'
                InstalledArguments = @('version', '--json')
                InstalledPattern = '"version"\s*:\s*"([^"]+)"'
                LatestCommand = 'openspec'
                LatestArguments = @('version', '--check', '--json')
                LatestPattern = '"latest"\s*:\s*"([^"]+)"'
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

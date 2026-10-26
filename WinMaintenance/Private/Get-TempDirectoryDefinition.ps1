function Get-TempDirectoryDefinition {
    <#
    .SYNOPSIS
        Liefert die zu leerenden temporaeren Verzeichnisse.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liefert eine Liste von temporaeren
        Verzeichnissen; jede Definition besteht aus Name, Path und Description.
        'Clear-TempDirectory' leert die Eintraege der Reihe nach.

        Die Pfade enthalten Umgebungsvariablen (%SystemRoot%,
        %LOCALAPPDATA%) und werden erst beim Ausfuehren aufgeloest.
        Platzhalter wie * sind erlaubt; jeder Treffer wird einzeln geleert.

        Erweiterung: Fuer ein weiteres Verzeichnis genuegt ein zusaetzlicher
        Eintrag in der Liste unten. 'Clear-TempDirectory' muss dafuer nicht
        angepasst werden. Vorlage:

            [pscustomobject]@{
                Name        = 'eindeutiger Name'
                Path        = '%SystemRoot%\Beispiel\Temp'
                Description = 'kurze Beschreibung'
            }

        Fehlt der Pfad auf dem System, wird der Eintrag uebersprungen.

        Bewusst nicht enthalten sind Verzeichnisse, die bereits die
        Datentraegerbereinigung (cleanmgr) leert: Benutzer-Temp
        (%TEMP%), Windows-Temp, Windows-SystemTemp, die Windows-
        Fehlerberichte (WER) sowie Minidump und MEMORY.DMP. Sie liefen
        sonst doppelt. cleanmgr loescht dort allerdings nur Dateien, die
        seit mindestens 7 Tagen nicht mehr verwendet wurden.

        Fuer den Integrationstest ersetzt die Umgebungsvariable
        WINMAINTENANCE_TEST_TEMP_ROOT alle Pfade durch einen Sandkasten; so
        werden im Test keine echten Verzeichnisse geleert.

    .EXAMPLE
        Get-TempDirectoryDefinition

    .OUTPUTS
        PSCustomObject[] mit den Eigenschaften Name, Path und Description.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $testRoot = $env:WINMAINTENANCE_TEST_TEMP_ROOT
    if ($testRoot) {
        return @(
            [pscustomobject]@{
                Name = 'LocalService-Temp'
                Path = Join-Path $testRoot 'service-temp'
                Description = 'Temporaere Dateien des Dienstekontos LocalService (Test)'
            },
            [pscustomobject]@{
                Name = 'Windows-Update-Cache'
                Path = Join-Path $testRoot 'update-download'
                Description = 'Download-Cache von Windows Update (Test)'
            }
        )
    }

    @(
        [pscustomobject]@{
            Name = 'LocalService-Temp'
            Path = '%SystemRoot%\ServiceProfiles\LocalService\AppData\Local\Temp'
            Description = 'Temporaere Dateien des Dienstekontos LocalService'
        },
        [pscustomobject]@{
            Name = 'NetworkService-Temp'
            Path = '%SystemRoot%\ServiceProfiles\NetworkService\AppData\Local\Temp'
            Description = 'Temporaere Dateien des Dienstekontos NetworkService'
        },
        [pscustomobject]@{
            Name = 'UWP-TempStates'
            Path = '%LOCALAPPDATA%\Packages\*\LocalCache\TempState'
            Description = 'Temporaere Daten von Store- und UWP-Apps'
        },
        [pscustomobject]@{
            Name = 'Windows-Update-Cache'
            Path = '%SystemRoot%\SoftwareDistribution\Download'
            Description = 'Download-Cache von Windows Update'
        },
        [pscustomobject]@{
            Name = 'CrashDumps'
            Path = '%LOCALAPPDATA%\CrashDumps'
            Description = 'Absturzabbilder des angemeldeten Benutzers'
        }
    )
}

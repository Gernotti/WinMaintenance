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

        Enthalten sind auch die klassischen Temp-Verzeichnisse
        Benutzer-Temp (%TEMP%), Windows-Temp (%SystemRoot%\Temp) und
        Windows-SystemTemp (%SystemRoot%\SystemTemp), weil cleanmgr dort
        nur Dateien loescht, die seit mindestens 7 Tagen nicht mehr
        verwendet wurden und deshalb haeufig liegen bleiben.

        Bewusst nicht enthalten bleiben die Windows-Fehlerberichte (WER)
        sowie Minidump und MEMORY.DMP; sie bleiben cleanmgr vorbehalten.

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
                Name = 'Benutzer-Temp'
                Path = Join-Path $testRoot 'user-temp'
                Description = 'Temporaere Dateien des Benutzers (Test)'
            },
            [pscustomobject]@{
                Name = 'Windows-Temp'
                Path = Join-Path $testRoot 'windows-temp'
                Description = 'Temporaere Dateien von Windows (Test)'
            },
            [pscustomobject]@{
                Name = 'Windows-SystemTemp'
                Path = Join-Path $testRoot 'system-temp'
                Description = 'Systemweite temporaere Dateien (Test)'
            },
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
            Name = 'Benutzer-Temp'
            Path = '%TEMP%'
            Description = 'Temporaere Dateien des angemeldeten Benutzers'
        },
        [pscustomobject]@{
            Name = 'Windows-Temp'
            Path = '%SystemRoot%\Temp'
            Description = 'Temporaere Dateien von Windows'
        },
        [pscustomobject]@{
            Name = 'Windows-SystemTemp'
            Path = '%SystemRoot%\SystemTemp'
            Description = 'Systemweite temporaere Dateien'
        },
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

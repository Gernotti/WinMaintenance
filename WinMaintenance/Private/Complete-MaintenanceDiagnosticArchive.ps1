function Complete-MaintenanceDiagnosticArchive {
    <#
    .SYNOPSIS
        Fasst die Diagnose-Abschnitte zu einer ZIP neben dem Tageslog zusammen.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Zippt am Laufende alle Abschnitte
        aus dem Staging-Ordner in eine einzige Datei und legt sie unmittelbar
        neben das Tageslog:

          <Logbasis>.zip   z. B. WinMaintenance_2026-11-28_23-58.zip

        Die ZIP enthaelt je Fehler einen Ordner mit den Diagnosedateien sowie
        im Wurzelverzeichnis 'tageslog.txt' mit der vollstaendigen Tagesdatei.
        Ein vorhandenes Paket (etwa ein beim Sitzungsstart uebernommener
        Altbestand) wird einbezogen, nicht ueberschrieben. Danach wird der
        Staging-Ordner entfernt, damit keine Verzeichnisflut entsteht.

        Schlaegt das Zippen fehl, bleibt der Staging-Ordner fuer eine manuelle
        Auswertung liegen; EventID 2005 dokumentiert den Fehler. Die Funktion
        wirft nicht, damit die Abschlussmeldung des Laufs nicht scheitert.

    .PARAMETER LogPath
        Logdatei; die ZIP erhaelt denselben Basisnamen mit Endung '.zip'.

    .PARAMETER StagingRoot
        Ordner mit den Abschnitten; ohne Angabe der Staging-Ordner des Laufs.

    .EXAMPLE
        Complete-MaintenanceDiagnosticArchive -LogPath "$env:USERPROFILE\WinMaintenance_2026-11-17.log"

    .OUTPUTS
        System.String (Pfad der ZIP) oder $null, wenn keine Diagnose vorliegt.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Fasst nur bereits erhobene Diagnosedateien zusammen; der Lauf ist bereits bestaetigt.')]
    param(
        [string]$LogPath = $script:MaintenanceLogFile,

        [string]$StagingRoot
    )

    if ([string]::IsNullOrWhiteSpace($StagingRoot)) {
        $StagingRoot = $script:MaintenanceDiagnosticStagingRoot
    }
    if ([string]::IsNullOrWhiteSpace($StagingRoot) -or -not (Test-Path -LiteralPath $StagingRoot)) {
        return $null
    }

    $sections = @(Get-ChildItem -LiteralPath $StagingRoot -Directory -Force -ErrorAction SilentlyContinue)
    if ($sections.Count -eq 0) {
        Remove-Item -LiteralPath $StagingRoot -Recurse -Force -ErrorAction SilentlyContinue
        return $null
    }

    if ([string]::IsNullOrWhiteSpace($LogPath)) {
        $LogPath = $script:MaintenanceLogFile
    }
    $zipPath = [IO.Path]::ChangeExtension($LogPath, '.zip')

    $workDirectory = Join-Path ([IO.Path]::GetTempPath()) (
        'WinMaintenance_Diagnose_Zip_' + [guid]::NewGuid().ToString('N'))
    $stagedZip = $workDirectory + '.zip'

    try {
        New-Item -ItemType Directory -Path $workDirectory -Force | Out-Null

        Add-Type -AssemblyName System.IO.Compression -ErrorAction SilentlyContinue
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue

        # Ein bereits vorhandenes Paket (Altbestand aus einer frueheren
        # Version) einbeziehen, damit seine Eintraege erhalten bleiben.
        if (Test-Path -LiteralPath $zipPath) {
            [IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $workDirectory)
        }

        # Kopiert einen Verzeichnisbaum, ohne Verknuepfungen (Junctions,
        # Symlinks) zu folgen. Copy-Item -Recurse wuerde die Ziele der Links
        # mitkopieren; ein gepflanzter Link koennte so fremde Dateien in das
        # benutzerlesbare ZIP bringen.
        $copyTree = {
            param([string]$Source, [string]$Destination)
            New-Item -ItemType Directory -Path $Destination -Force | Out-Null
            foreach ($child in @(Get-ChildItem -LiteralPath $Source -Force -ErrorAction SilentlyContinue)) {
                if ([bool]($child.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                    continue
                }
                $childTarget = Join-Path $Destination $child.Name
                if ($child.PSIsContainer) {
                    & $copyTree $child.FullName $childTarget
                }
                else {
                    Copy-Item -LiteralPath $child.FullName -Destination $childTarget -Force
                }
            }
        }

        foreach ($section in $sections) {
            # Auch der Abschnittsordner selbst kann eine Verknuepfung sein.
            if ([bool]($section.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                continue
            }

            $targetName = $section.Name
            $target = Join-Path $workDirectory $targetName
            $suffix = 2
            while (Test-Path -LiteralPath $target) {
                $targetName = '{0}_{1}' -f $section.Name, $suffix
                $target = Join-Path $workDirectory $targetName
                $suffix++
            }
            & $copyTree $section.FullName $target
        }

        $logTarget = Join-Path $workDirectory 'tageslog.txt'
        if (-not [string]::IsNullOrWhiteSpace($LogPath) -and (Test-Path -LiteralPath $LogPath)) {
            Copy-Item -LiteralPath $LogPath -Destination $logTarget -Force
        }
        else {
            [IO.File]::WriteAllText($logTarget, 'Logdatei nicht vorhanden.', (New-Object Text.UTF8Encoding($true)))
        }

        if (Test-Path -LiteralPath $stagedZip) {
            Remove-Item -LiteralPath $stagedZip -Force
        }
        [IO.Compression.ZipFile]::CreateFromDirectory($workDirectory, $stagedZip,
            [IO.Compression.CompressionLevel]::Optimal, $false)
        Move-Item -LiteralPath $stagedZip -Destination $zipPath -Force

        "Diagnose-Paket: $zipPath" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message "Diagnose-Paket erstellt: $zipPath" -EventID 2004 -Type Information

        # Staging erst nach erfolgreichem Paket entfernen. Bei einem Fehler
        # bleibt es fuer eine manuelle Auswertung liegen.
        Remove-Item -LiteralPath $StagingRoot -Recurse -Force -ErrorAction SilentlyContinue

        return $zipPath
    }
    catch {
        $failureMessage = "Diagnose-Paket nicht erstellbar: $($_.Exception.Message)"
        $failureMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message $failureMessage -EventID 2005 -Type Warning
        return $null
    }
    finally {
        Remove-Item -LiteralPath $stagedZip -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $workDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
}

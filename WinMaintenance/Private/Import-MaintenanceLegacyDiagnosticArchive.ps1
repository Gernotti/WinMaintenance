function Import-MaintenanceLegacyDiagnosticArchive {
    <#
    .SYNOPSIS
        Uebernimmt das alte Diagnoseverzeichnis in die ZIP neben dem Tageslog.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fruehere Versionen legten fuer jeden
        Fehler eine eigene ZIP unter '%USERPROFILE%\WinMaintenance_Diagnose'
        ab. Damit keine Verzeichnis- und Dateiflut bestehen bleibt, werden die
        vorhandenen Eintraege in die ZIP neben dem Tageslog uebernommen:

          <Logbasis>.zip\Altbestand_WinMaintenance_Diagnose\<alte Pakete>

        Danach wird das alte Verzeichnis entfernt. Ein bereits vorhandenes
        Paket wird einbezogen, nicht ueberschrieben. Schlaegt die Uebernahme
        fehl, bleibt das Verzeichnis unangetastet und EventID 2005 nennt den
        Grund.

    .PARAMETER LogPath
        Tageslogdatei, neben der die ZIP liegt.

    .PARAMETER LegacyDirectory
        Altes Diagnoseverzeichnis; ohne Angabe
        '%USERPROFILE%\WinMaintenance_Diagnose'.

    .EXAMPLE
        Import-MaintenanceLegacyDiagnosticArchive -LogPath 'C:\Users\Michael\WinMaintenance_2026-11-17.log'

    .OUTPUTS
        System.String (Pfad der ZIP) oder $null, wenn kein Altbestand vorliegt.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Uebernimmt nur vorhandene Diagnosedateien; der Lauf ist bereits bestaetigt.')]
    param(
        [string]$LogPath = $script:MaintenanceLogFile,

        [string]$LegacyDirectory
    )

    if ([string]::IsNullOrWhiteSpace($LegacyDirectory)) {
        $LegacyDirectory = Join-Path $env:USERPROFILE 'WinMaintenance_Diagnose'
    }
    if (-not (Test-Path -LiteralPath $LegacyDirectory)) {
        return $null
    }

    $legacyItems = @(Get-ChildItem -LiteralPath $LegacyDirectory -Force -ErrorAction SilentlyContinue)
    if ($legacyItems.Count -eq 0) {
        # Leeres Verzeichnis bleibt sonst als Altlast stehen.
        Remove-Item -LiteralPath $LegacyDirectory -Recurse -Force -ErrorAction SilentlyContinue
        return $null
    }

    if ([string]::IsNullOrWhiteSpace($LogPath)) {
        $LogPath = $script:MaintenanceLogFile
    }
    $zipPath = [IO.Path]::ChangeExtension($LogPath, '.zip')

    $workDirectory = Join-Path ([IO.Path]::GetTempPath()) (
        'WinMaintenance_Diagnose_Altbestand_' + [guid]::NewGuid().ToString('N'))
    $stagedZip = $workDirectory + '.zip'

    try {
        New-Item -ItemType Directory -Path $workDirectory -Force | Out-Null

        Add-Type -AssemblyName System.IO.Compression -ErrorAction SilentlyContinue
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue

        if (Test-Path -LiteralPath $zipPath) {
            [IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $workDirectory)
        }

        $archiveName = 'Altbestand_' + (Split-Path -Leaf $LegacyDirectory)
        $target = Join-Path $workDirectory $archiveName
        $suffix = 2
        while (Test-Path -LiteralPath $target) {
            $target = Join-Path $workDirectory ('{0}_{1}' -f $archiveName, $suffix)
            $suffix++
        }
        New-Item -ItemType Directory -Path $target -Force | Out-Null

        foreach ($item in $legacyItems) {
            Copy-Item -LiteralPath $item.FullName -Destination $target -Recurse -Force
        }

        if (Test-Path -LiteralPath $stagedZip) {
            Remove-Item -LiteralPath $stagedZip -Force
        }
        [IO.Compression.ZipFile]::CreateFromDirectory($workDirectory, $stagedZip,
            [IO.Compression.CompressionLevel]::Optimal, $false)
        Move-Item -LiteralPath $stagedZip -Destination $zipPath -Force

        "Altbestand-Diagnose aus '$LegacyDirectory' nach '$zipPath' uebernommen." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        # Erst nach erfolgreicher Uebernahme entfernen.
        Remove-Item -LiteralPath $LegacyDirectory -Recurse -Force -ErrorAction Stop

        return $zipPath
    }
    catch {
        $failureMessage = "Altbestand-Diagnose nicht uebernommen: $($_.Exception.Message)"
        $failureMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message $failureMessage -EventID 2005 -Type Warning
        return $null
    }
    finally {
        Remove-Item -LiteralPath $stagedZip -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $workDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
}

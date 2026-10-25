function Update-StoreApplication {
    <#
    .SYNOPSIS
        Aktualisiert Microsoft-Store-Anwendungen ueber winget.

    .DESCRIPTION
        Ruft 'winget upgrade --source msstore --all' auf und schreibt die
        Ausgabe nach 'store_update.log'. Bestaetigungen fuer Paket- und
        Quellvereinbarungen werden automatisch akzeptiert.

        Der Aufruf erfolgt ohne erhoehte Rechte; das Wartungsskript fuehrt
        diesen Schritt in einem de-elevierten Kindprozess aus.

    .PARAMETER LogPath
        Vollstaendiger Pfad der Logdatei. Ohne Angabe wird
        'store_update.log' im Wartungs-Logverzeichnis verwendet.

    .EXAMPLE
        Update-StoreApplication

    .EXAMPLE
        Update-StoreApplication -LogPath 'C:\Temp\store_update.log'
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogPath
    )

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Microsoft Store Updates'

        if ($LogPath) {
            $target = $LogPath
        }
        else {
            $target = Join-Path $script:MaintenanceLogPath 'store_update.log'
        }

        if ($PSCmdlet.ShouldProcess('Microsoft Store', 'winget upgrade --source msstore')) {
            winget upgrade --source msstore --all --accept-package-agreements --accept-source-agreements |
                Tee-Object -FilePath $target
        }

        Complete-MaintenanceStep -Name 'Microsoft Store Updates' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Microsoft Store Update Fehler: $($_.Exception.Message)" -EventID 9910 -Type Error
        throw
    }
}

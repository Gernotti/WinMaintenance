function Update-StoreApplication {
    <#
    .SYNOPSIS
        Aktualisiert Microsoft-Store-Anwendungen ueber winget.

    .DESCRIPTION
        Ruft 'winget upgrade --source msstore --all' auf und schreibt die
        Ausgabe nach 'store_update.log'. Bestaetigungen fuer Paket- und
        Quellvereinbarungen werden automatisch akzeptiert.

    .EXAMPLE
        Update-StoreApplication
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    try {
        $stopwatch = Start-MaintenanceStep -Name 'Microsoft Store Updates'

        if ($PSCmdlet.ShouldProcess('Microsoft Store', 'winget upgrade --source msstore')) {
            winget upgrade --source msstore --all --accept-package-agreements --accept-source-agreements |
                Tee-Object -FilePath (Join-Path $script:MaintenanceLogPath 'store_update.log')
        }

        Complete-MaintenanceStep -Name 'Microsoft Store Updates' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceEvent -Message "Microsoft Store Update Fehler: $($_.Exception.Message)" -EventID 9910 -Type Error
        throw
    }
}

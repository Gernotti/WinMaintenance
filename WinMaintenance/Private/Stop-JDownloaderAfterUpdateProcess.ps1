function Stop-JDownloaderAfterUpdateProcess {
    <#
    .SYNOPSIS
        Beendet eine vom JDownloader-Updater gestartete Nachfolgeinstanz.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sucht java.exe/javaw.exe mit
        'JDownloader.jar' und '-afterupdate' in der Kommandozeile und beendet
        diese Prozesse. Der Updater startet nach einer Pruefung eine solche
        Nachfolgeinstanz, die die Ausgabe-Handles des Kindprozesses erbt und
        ohne Fenster weiterlaeuft. Ohne Bereinigung bleibt ein verwaister
        Headless-Prozess zurueck und der Kontext-Wrapper kann bis zum
        Watchdog blockieren (Vorfall 25.11.2026).

    .PARAMETER ExcludeProcessId
        Prozess-IDs, die nicht beendet werden, zum Beispiel der selbst
        gestartete Updater.

    .OUTPUTS
        Int32. Anzahl der beendeten Prozesse.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; der aufrufende Wartungsschritt prueft ShouldProcess.')]
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [int[]]$ExcludeProcessId = @()
    )

    $stopped = 0
    try {
        $processes = @(Get-CimInstance -ClassName Win32_Process -Filter "Name = 'java.exe' OR Name = 'javaw.exe'" -ErrorAction Stop |
                Where-Object {
                    $ExcludeProcessId -notcontains [int]$_.ProcessId -and
                    -not [string]::IsNullOrWhiteSpace($_.CommandLine) -and
                    $_.CommandLine -match 'JDownloader\.jar' -and
                    $_.CommandLine -match '-afterupdate'
                })
        foreach ($process in $processes) {
            try {
                Stop-Process -Id ([int]$process.ProcessId) -Force -ErrorAction Stop
                $stopped++
            }
            catch {
                Write-Verbose "JDownloader-Nachfolgeprozess $($process.ProcessId) konnte nicht beendet werden: $($_.Exception.Message)"
            }
        }
    }
    catch {
        Write-Verbose "JDownloader-Nachfolgeprozesse konnten nicht ermittelt werden: $($_.Exception.Message)"
    }

    return $stopped
}

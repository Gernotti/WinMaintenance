function Start-WindowsMaintenance {
    <#
    .SYNOPSIS
        Startet eine Windows-Wartungssitzung.

    .DESCRIPTION
        Bereitet die Wartungsumgebung vor: legt die EventLog-Quelle an,
        bestimmt die Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log' im
        Benutzerprofil, protokolliert den Start (EventID 1001) und liefert
        ein Sitzungsobjekt mit Logdatei und Gesamtstoppuhr zurueck.

    .EXAMPLE
        $session = Start-WindowsMaintenance
        $session.LogPath

    .OUTPUTS
        PSCustomObject mit den Eigenschaften LogPath, EventSource und Stopwatch.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    # Tagesdatei beim Sitzungsstart neu bestimmen (Datumswechsel).
    $script:MaintenanceLogFile = Join-Path -Path $env:USERPROFILE -ChildPath ("WinMaintenance_{0}.log" -f (Get-Date -Format 'yyyy-MM-dd'))

    # Ein bestehendes UTF-16-Log aus frueheren Versionen einmalig nach UTF-8 konvertieren.
    if (Test-Path -LiteralPath $script:MaintenanceLogFile) {
        $existingBytes = [IO.File]::ReadAllBytes($script:MaintenanceLogFile)
        $hasUtf16Bom = $existingBytes.Length -ge 2 -and (($existingBytes[0] -eq 0xFF -and $existingBytes[1] -eq 0xFE) -or ($existingBytes[0] -eq 0xFE -and $existingBytes[1] -eq 0xFF))
        if ($hasUtf16Bom) {
            $existingText = [IO.File]::ReadAllText($script:MaintenanceLogFile)
            [IO.File]::WriteAllText($script:MaintenanceLogFile, $existingText, (New-Object Text.UTF8Encoding($true)))
        }
    }

    if ($PSCmdlet.ShouldProcess('Wartungsumgebung', 'EventLog-Quelle und Tageslog vorbereiten')) {
        Initialize-MaintenanceEventLog
        "`n=== Windows-Wartung gestartet: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===" |
            Write-MaintenanceLogOutput | Out-Null
        Write-MaintenanceEvent -Message 'Vollwartung gestartet.' -EventID 1001
    }

    return [pscustomobject]@{
        LogPath = $script:MaintenanceLogFile
        EventSource = $script:MaintenanceEventSource
        Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    }
}

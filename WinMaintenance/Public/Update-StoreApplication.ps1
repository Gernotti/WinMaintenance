function Update-StoreApplication {
    <#
    .SYNOPSIS
        Aktualisiert Microsoft-Store-Anwendungen ueber winget.

    .DESCRIPTION
        Ruft 'winget upgrade --source msstore --all --include-unknown' auf und
        schreibt die Ausgabe in die Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log'
        im Benutzerprofil. '--include-unknown' beruecksichtigt auch Pakete,
        deren installierte Version nicht ermittelbar ist. Bestaetigungen fuer
        Paket- und Quellvereinbarungen werden automatisch akzeptiert. Die
        winget-Ausgabe wird als UTF-8 dekodiert, damit Umlaute korrekt im Log
        erscheinen.

        Der Aufruf erfolgt ohne erhoehte Rechte; das Wartungsskript fuehrt
        diesen Schritt in einem de-elevierten Kindprozess aus.

    .PARAMETER LogPath
        Optionaler vollstaendiger Pfad der Logdatei. Ohne Angabe wird die
        Tageslogdatei des Moduls verwendet.

    .EXAMPLE
        Update-StoreApplication

    .EXAMPLE
        Update-StoreApplication -LogPath 'C:\Users\Michael\WinMaintenance_2026-10-26.log'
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
            $target = $script:MaintenanceLogFile
        }

        $proceed = $PSCmdlet.ShouldProcess('Microsoft Store', 'winget upgrade --source msstore --include-unknown')
        if ($proceed) {
            Write-MaintenanceLogSection -Name 'Microsoft Store Updates' -LogPath $target | Out-Null

            $previousEncoding = [Console]::OutputEncoding
            try {
                try {
                    [Console]::OutputEncoding = [Text.Encoding]::UTF8
                }
                catch {
                    Write-Verbose "Konsolen-Codepage konnte nicht auf UTF-8 gesetzt werden: $($_.Exception.Message)"
                }
                winget upgrade --source msstore --all --include-unknown --accept-package-agreements --accept-source-agreements *>&1 |
                    Write-MaintenanceLogOutput -LogPath $target | Out-Null
            }
            finally {
                [Console]::OutputEncoding = $previousEncoding
            }
        }

        if ($proceed) {
            Complete-MaintenanceStep -Name 'Microsoft Store Updates' -Stopwatch $stopwatch -LogPath $target
        }
        else {
            Complete-MaintenanceStep -Name 'Microsoft Store Updates' -Stopwatch $stopwatch -LogPath $target -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        $outcomeLog = if ($LogPath) { $LogPath } else { $script:MaintenanceLogFile }
        Write-MaintenanceStepOutcome -Name 'Microsoft Store Updates' -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $outcomeLog
        Write-MaintenanceEvent -Message "Microsoft Store Update Fehler: $($_.Exception.Message)" -EventID 9910 -Type Error
        throw
    }
}

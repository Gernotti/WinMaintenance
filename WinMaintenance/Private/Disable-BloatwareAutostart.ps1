function Disable-BloatwareAutostart {
    <#
    .SYNOPSIS
        Deaktiviert die Autostart-Eintraege der Bloatware-Definitionen.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Verarbeitet ausschliesslich Eintraege
        vom Typ 'Autostart' aus Get-BloatwareDefinition (z. B. den Java Auto
        Updater jusched und JackettService); Programme, Dienste und Store-Pakete bleiben
        unangetastet. Damit wirken die Autostart-Unterpunkte in den
        Detaileinstellungen (einzeln ueber -ExcludeName) auch dann, wenn der
        Schritt 'Bloatware deinstallieren' abgewaehlt ist.

        Erfordert erhoehte Rechte, sobald Eintraege unter HKLM liegen; im
        eingeschraenkten Benutzermodus ist die Unteroption deshalb gesperrt.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe die Logdatei.

    .PARAMETER ExcludeName
        Optional: diese Eintraege nicht bearbeiten. Entspricht den einzeln
        abgewaehlten Autostart-Unterpunkten der Detaileinstellungen.

    .EXAMPLE
        Disable-BloatwareAutostart

    .OUTPUTS
        PSCustomObject mit Disabled und Failed.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$LogPath = $script:MaintenanceLogFile,

        [string[]]$ExcludeName
    )

    $definitions = @(Get-BloatwareDefinition | Where-Object { $_.Type -eq 'Autostart' })
    if ($ExcludeName) {
        $definitions = @($definitions | Where-Object { $ExcludeName -notcontains $_.Name })
    }
    $disabled = 0
    $failed = 0

    Write-MaintenanceLogSection -Name 'Bloatware-Autostarts' -LogPath $LogPath | Out-Null

    foreach ($definition in $definitions) {
        try {
            $installations = @(Get-BloatwareInstallation -Definition $definition)
        }
        catch {
            $failed++
            "$($definition.Name): Pruefung fehlgeschlagen - $($_.Exception.Message)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            continue
        }

        foreach ($installation in $installations) {
            try {
                $result = Uninstall-BloatwareInstallation -Installation $installation
                "$($definition.Name): $($result.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                $disabled++
            }
            catch {
                $failed++
                "$($definition.Name): fehlgeschlagen - $($_.Exception.Message)" |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }
    }

    $summary = "Bloatware-Autostarts: $disabled deaktiviert, $failed fehlgeschlagen."
    $summary | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

    if ($failed -gt 0) {
        throw $summary
    }

    return [pscustomobject]@{
        Disabled = $disabled
        Failed = $failed
    }
}

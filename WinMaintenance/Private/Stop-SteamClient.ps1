function Stop-SteamClient {
    <#
    .SYNOPSIS
        Beendet den gestarteten Steam-Client.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ruft 'steam.exe -shutdown' auf und
        wartet, bis kein Steam-Prozess mehr laeuft. Ein bereits beendeter
        Client ist kein Fehler. Nach Ablauf des Zeitlimits wird nicht
        gewaltsam beendet; die Funktion liefert dann $false.

    .PARAMETER SteamExe
        Pfad zu 'steam.exe'.

    .PARAMETER TimeoutSeconds
        Maximale Wartezeit auf das Ende (Standard 10).

    .EXAMPLE
        Stop-SteamClient -SteamExe 'C:\Program Files (x86)\Steam\steam.exe'

    .OUTPUTS
        System.Boolean - $true, wenn kein Steam-Prozess mehr laeuft.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SteamExe,

        [int]$TimeoutSeconds = 10
    )

    $running = @(Get-Process -Name 'steam' -ErrorAction SilentlyContinue)
    if ($running.Count -eq 0) {
        return $true
    }

    try {
        Start-Process -FilePath $SteamExe -ArgumentList '-shutdown' -WindowStyle Hidden | Out-Null
    }
    catch {
        Write-Verbose "Steam-Shutdown konnte nicht gestartet werden: $($_.Exception.Message)"
    }

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 2
        $running = @(Get-Process -Name 'steam' -ErrorAction SilentlyContinue)
        if ($running.Count -eq 0) {
            return $true
        }
    }

    return $false
}

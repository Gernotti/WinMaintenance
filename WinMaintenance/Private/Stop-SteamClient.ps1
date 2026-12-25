function Stop-SteamClient {
    <#
    .SYNOPSIS
        Beendet den gestarteten Steam-Client.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ruft 'steam.exe -shutdown' auf und
        wartet, bis kein Steam-Prozess mehr laeuft. Ein bereits beendeter
        Client ist kein Fehler. Reagiert Steam nicht innerhalb des Zeitlimits
        (typisch bei einem offenen Anmeldefenster), werden die von
        WinMaintenance gestarteten Prozesse 'steam' und 'steamwebhelper'
        zwangsweise beendet; der Aufrufer hat vor dem Start geprueft, dass
        kein Steam lief. Die Funktion liefert $false nur, wenn danach noch
        Steam-Prozesse laufen.

    .PARAMETER SteamExe
        Pfad zu 'steam.exe'.

    .PARAMETER TimeoutSeconds
        Maximale Wartezeit auf das regulaere Ende (Standard 10).

    .PARAMETER LogPath
        Optionaler Pfad der Tageslogdatei fuer die Meldung ueber das
        zwangsweise Beenden.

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

        [int]$TimeoutSeconds = 10,

        [string]$LogPath = ''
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

    # Steam hat auf -shutdown nicht reagiert (z. B. offenes Anmeldefenster).
    # Es lief vor dem Start nachweislich nicht; alle Steam-Prozesse stammen
    # aus diesem Lauf und koennen zwangsweise beendet werden.
    $remaining = @(Get-Process -Name 'steam', 'steamwebhelper' -ErrorAction SilentlyContinue)
    if ($remaining.Count -gt 0) {
        $forcedMessage = 'Steam reagierte nicht auf -shutdown; die von WinMaintenance gestarteten Steam-Prozesse werden beendet.'
        if (-not [string]::IsNullOrWhiteSpace($LogPath)) {
            try { $forcedMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null } catch { Write-Verbose "Steam-Meldung nicht protokollierbar: $($_.Exception.Message)" }
        }
        else {
            Write-Verbose $forcedMessage
        }
        foreach ($process in $remaining) {
            try {
                Stop-Process -Id $process.Id -Force -ErrorAction Stop
            }
            catch {
                Write-Verbose "Steam-Prozess $($process.Id) nicht beendbar: $($_.Exception.Message)"
            }
        }
        $forceDeadline = (Get-Date).AddSeconds(10)
        while ((Get-Date) -lt $forceDeadline) {
            Start-Sleep -Milliseconds 500
            $stillRunning = @(Get-Process -Name 'steam', 'steamwebhelper' -ErrorAction SilentlyContinue)
            if ($stillRunning.Count -eq 0) {
                return $true
            }
        }
    }

    return (@(Get-Process -Name 'steam', 'steamwebhelper' -ErrorAction SilentlyContinue).Count -eq 0)
}

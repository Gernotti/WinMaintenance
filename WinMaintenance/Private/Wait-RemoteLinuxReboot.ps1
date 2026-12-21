function Wait-RemoteLinuxReboot {
    <#
    .SYNOPSIS
        Wartet auf die Rueckkehr eines neu gestarteten Remote-Linux-Geraets.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fragt in Abstaenden die
        Boot-ID ueber SSH ab und gilt als erfolgreich, sobald das Geraet
        erreichbar ist und eine andere Boot-ID als vor dem Neustart
        liefert.

    .PARAMETER SshAlias
        Alias aus '~/.ssh/config', z. B. 'pi3' oder 'docker'.

    .PARAMETER PreviousBootId
        Boot-ID vor dem ausgeloesten Neustart.

    .PARAMETER TimeoutSeconds
        Maximale Wartezeit in Sekunden (Standard 180).

    .PARAMETER PollSeconds
        Abstand der Abfragen in Sekunden (Standard 5).

    .EXAMPLE
        Wait-RemoteLinuxReboot -SshAlias 'pi3' -PreviousBootId $bootId

    .OUTPUTS
        PSCustomObject mit Rebooted, NewBootId, ElapsedSeconds, Message.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SshAlias,

        [Parameter(Mandatory = $true)]
        [string]$PreviousBootId,

        [ValidateRange(1, 1800)]
        [int]$TimeoutSeconds = 180,

        [ValidateRange(1, 60)]
        [int]$PollSeconds = 5
    )

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        while ($stopwatch.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
            Start-Sleep -Seconds $PollSeconds
            $probe = Invoke-RemoteLinuxSshProcess -SshAlias $SshAlias -RemoteCommand 'cat /proc/sys/kernel/random/boot_id' -TimeoutSeconds 15
            if ($probe.Started -and -not $probe.TimedOut -and $probe.ExitCode -eq 0) {
                $newBootId = [string](@($probe.Output -split "`r?`n") | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
                $newBootId = $newBootId.Trim()
                if (-not [string]::IsNullOrWhiteSpace($newBootId) -and $newBootId -ne $PreviousBootId) {
                    return [pscustomobject]@{
                        Rebooted = $true
                        NewBootId = $newBootId
                        ElapsedSeconds = [math]::Round($stopwatch.Elapsed.TotalSeconds, 1)
                        Message = "Neustart bestaetigt (Boot-ID $newBootId)."
                    }
                }
            }
        }
    }
    finally {
        $stopwatch.Stop()
    }

    return [pscustomobject]@{
        Rebooted = $false
        NewBootId = ''
        ElapsedSeconds = [math]::Round($stopwatch.Elapsed.TotalSeconds, 1)
        Message = "Neustart innerhalb von $TimeoutSeconds Sekunden nicht bestaetigt."
    }
}

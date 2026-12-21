function Invoke-RemoteLinuxReboot {
    <#
    .SYNOPSIS
        Loest einen Neustart auf einem Remote-Linux-Geraet aus und bestaetigt ihn.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Startet den Neustart ueber ein
        kurzes Remote-Skript verzoegert mit 'systemctl reboot' und wartet
        anschliessend ueber Wait-RemoteLinuxReboot auf eine neue Boot-ID.
        Das Passwort wird wie bei den uebrigen Remote-Aufrufen nur ueber
        die Standardeingabe uebergeben.

    .PARAMETER SshAlias
        Alias aus '~/.ssh/config', z. B. 'pi3' oder 'docker'.

    .PARAMETER StandardInput
        sudo-Passwort im Klartext (leer bei NOPASSWD). Wird nie protokolliert.

    .PARAMETER PreviousBootId
        Boot-ID vor dem Neustart.

    .PARAMETER TimeoutSeconds
        Maximale Wartezeit auf die neue Boot-ID (Standard 180).

    .PARAMETER PollSeconds
        Abstand der Abfragen in Sekunden (Standard 5).

    .EXAMPLE
        Invoke-RemoteLinuxReboot -SshAlias 'pi3' -StandardInput '' -PreviousBootId $bootId

    .OUTPUTS
        PSCustomObject mit Triggered, Rebooted, NewBootId, Message.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SshAlias,

        [AllowEmptyString()]
        [string]$StandardInput = '',

        [Parameter(Mandatory = $true)]
        [string]$PreviousBootId,

        [ValidateRange(1, 1800)]
        [int]$TimeoutSeconds = 180,

        [ValidateRange(1, 60)]
        [int]$PollSeconds = 5
    )

    $rebootScript = @'
#!/usr/bin/env bash
set -u
if [ "$(id -u)" -ne 0 ]; then
  echo "Rootrechte erforderlich." >&2
  exit 90
fi
nohup sh -c 'sleep 2; systemctl reboot' >/dev/null 2>&1 &
echo "REBOOT_SCHEDULED=yes"
exit 0
'@

    $trigger = Invoke-RemoteLinuxSshScript -SshAlias $SshAlias -ScriptText $rebootScript -StandardInput $StandardInput -TimeoutSeconds 60
    if (-not $trigger.Started -or $trigger.TimedOut -or $trigger.ExitCode -ne 0 -or ([string]$trigger.Output) -notmatch 'REBOOT_SCHEDULED=yes') {
        $reasonText = if ($trigger.TimedOut) {
            'Zeitlimit beim Ausloesen des Neustarts.'
        }
        elseif (-not [string]::IsNullOrWhiteSpace([string]$trigger.ErrorOutput)) {
            ([string]$trigger.ErrorOutput).Trim()
        }
        else {
            "Exit-Code $($trigger.ExitCode)."
        }
        return [pscustomobject]@{
            Triggered = $false
            Rebooted = $false
            NewBootId = ''
            Message = "Neustart konnte nicht ausgeloest werden: $reasonText"
        }
    }

    if ([string]::IsNullOrWhiteSpace($PreviousBootId)) {
        return [pscustomobject]@{
            Triggered = $true
            Rebooted = $false
            NewBootId = ''
            Message = 'Neustart ausgeloest, Bestaetigung ohne vorherige Boot-ID nicht moeglich.'
        }
    }

    $wait = Wait-RemoteLinuxReboot -SshAlias $SshAlias -PreviousBootId $PreviousBootId -TimeoutSeconds $TimeoutSeconds -PollSeconds $PollSeconds
    return [pscustomobject]@{
        Triggered = $true
        Rebooted = [bool]$wait.Rebooted
        NewBootId = [string]$wait.NewBootId
        Message = [string]$wait.Message
    }
}

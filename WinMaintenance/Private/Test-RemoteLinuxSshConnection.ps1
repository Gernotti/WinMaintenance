function Test-RemoteLinuxSshConnection {
    <#
    .SYNOPSIS
        Prueft die SSH-Verbindung zu einem Remote-Linux-Geraet.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fuehrt auf dem Ziel 'true' aus
        und wertet Exit-Code 0 ohne Zeitueberschreitung als erreichbar.
        Der Aufruf nutzt BatchMode und baut keine Passwort- oder
        Hostkey-Abfrage auf.

    .PARAMETER SshAlias
        Alias aus '~/.ssh/config', z. B. 'pi3' oder 'docker'.

    .PARAMETER TimeoutSeconds
        Maximale Laufzeit in Sekunden (Standard 20).

    .EXAMPLE
        Test-RemoteLinuxSshConnection -SshAlias 'pi3'

    .OUTPUTS
        PSCustomObject mit Success, Message.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SshAlias,

        [double]$TimeoutSeconds = 20
    )

    $result = Invoke-RemoteLinuxSshProcess -SshAlias $SshAlias -RemoteCommand 'true' -TimeoutSeconds $TimeoutSeconds
    if (-not $result.Started) {
        return [pscustomobject]@{
            Success = $false
            Message = if ([string]::IsNullOrWhiteSpace($result.ErrorOutput)) { "SSH zu '$SshAlias' nicht startbar." } else { $result.ErrorOutput }
        }
    }
    if ($result.TimedOut) {
        return [pscustomobject]@{
            Success = $false
            Message = "SSH zu '$SshAlias' hat das Zeitlimit ueberschritten."
        }
    }
    if ($result.ExitCode -ne 0) {
        $detail = ([string]$result.ErrorOutput).Trim()
        if ([string]::IsNullOrWhiteSpace($detail)) { $detail = "Exit-Code $($result.ExitCode)" }
        return [pscustomobject]@{
            Success = $false
            Message = "SSH zu '$SshAlias' nicht moeglich: $detail"
        }
    }
    return [pscustomobject]@{
        Success = $true
        Message = "SSH zu '$SshAlias' erreichbar."
    }
}

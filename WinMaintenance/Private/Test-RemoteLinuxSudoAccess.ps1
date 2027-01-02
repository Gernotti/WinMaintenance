function Test-RemoteLinuxSudoAccess {
    <#
    .SYNOPSIS
        Prueft den sudo-Zugang auf einem Remote-Linux-Geraet.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fuehrt ein leeres Hilfsskript
        ('exit 0') ueber die Remote-Bash aus. Mit uebergebenem Passwort wird
        die erste Zeile an 'sudo -k -S' uebergeben; ohne Passwort wird
        NOPASSWD getestet. Exit-Code 0 ohne Zeitueberschreitung gilt als
        Erfolg.

    .PARAMETER SshAlias
        Alias aus '~/.ssh/config', z. B. 'pi3' oder 'docker'.

    .PARAMETER Password
        Optionales sudo-Passwort als SecureString. Ohne Angabe wird
        NOPASSWD geprueft.

    .PARAMETER Detailed
        Liefert ein Objekt mit Success, Unreachable, Message, ExitCode und
        TimedOut. Damit laesst sich neben dem sudo-Ergebnis auch eine nicht
        erreichbare SSH-Verbindung ohne zusaetzlichen Verbindungstest erkennen.

    .PARAMETER TimeoutSeconds
        Zeitlimit fuer den SSH-Aufruf in Sekunden (Standard 60).

    .EXAMPLE
        Test-RemoteLinuxSudoAccess -SshAlias 'pi3'

    .OUTPUTS
        System.Boolean oder mit -Detailed ein PSCustomObject.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SshAlias,

        [AllowNull()]
        [Security.SecureString]$Password,

        [switch]$Detailed,

        [double]$TimeoutSeconds = 60
    )

    $plain = ''
    if ($null -ne $Password) {
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password)
        try {
            $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
        }
        finally {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }
    }

    try {
        $result = Invoke-RemoteLinuxSshScript -SshAlias $SshAlias -ScriptText 'exit 0' -StandardInput $plain -TimeoutSeconds $TimeoutSeconds
        $success = [bool]($result.Started -and -not $result.TimedOut -and $result.ExitCode -eq 0)
        if (-not $Detailed) {
            return $success
        }

        $unreachable = $false
        $message = ''
        if ($success) {
            $message = 'sudo-Zugang erfolgreich.'
        }
        elseif (-not $result.Started) {
            $unreachable = $true
            $message = if ([string]::IsNullOrWhiteSpace($result.ErrorOutput)) {
                "SSH zu '$SshAlias' nicht startbar."
            }
            else {
                [string]$result.ErrorOutput
            }
        }
        elseif ($result.TimedOut) {
            $unreachable = $true
            $message = "SSH zu '$SshAlias' hat das Zeitlimit ueberschritten."
        }
        elseif ($result.ExitCode -eq 255) {
            $unreachable = $true
            $detail = ([string]$result.ErrorOutput).Trim()
            if ([string]::IsNullOrWhiteSpace($detail)) { $detail = 'Exit-Code 255' }
            $message = "SSH zu '$SshAlias' nicht moeglich: $detail"
        }
        else {
            $detail = ([string]$result.ErrorOutput).Trim()
            if ([string]::IsNullOrWhiteSpace($detail)) {
                $message = "sudo-Zugang nicht moeglich (Exit-Code $($result.ExitCode))."
            }
            else {
                $message = "sudo-Zugang nicht moeglich (Exit-Code $($result.ExitCode)): $detail"
            }
        }

        return [pscustomobject]@{
            Success = $success
            Unreachable = $unreachable
            Message = $message
            ExitCode = [int]$result.ExitCode
            TimedOut = [bool]$result.TimedOut
        }
    }
    finally {
        $plain = $null
    }
}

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

    .EXAMPLE
        Test-RemoteLinuxSudoAccess -SshAlias 'pi3'

    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SshAlias,

        [AllowNull()]
        [Security.SecureString]$Password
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
        $result = Invoke-RemoteLinuxSshScript -SshAlias $SshAlias -ScriptText 'exit 0' -StandardInput $plain -TimeoutSeconds 60
        return [bool]($result.Started -and -not $result.TimedOut -and $result.ExitCode -eq 0)
    }
    finally {
        $plain = $null
    }
}

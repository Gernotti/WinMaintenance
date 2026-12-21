function Invoke-RemoteLinuxSshScript {
    <#
    .SYNOPSIS
        Fuehrt ein Bash-Skript als root auf einem Remote-Linux-Geraet aus.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Uebergibt Passwortzeile und
        Skripttext ausschliesslich ueber die Standardeingabe an ssh.exe.
        Bei gesetztem Passwort startet der Remote-Befehl direkt
        'sudo -k -S -p "" bash -s': sudo liest die erste Zeile als Passwort,
        bash fuehrt den Rest der Standardeingabe als Skript als root aus.
        Bei leerem Passwort wird NOPASSWD per 'sudo -n bash -s' genutzt.
        Passwort und Skript erscheinen nie in der Kommandozeile und werden
        nie protokolliert.

        Das Skript wird vor der Uebergabe auf LF-Zeilenenden normalisiert.

    .PARAMETER SshAlias
        Alias aus '~/.ssh/config', z. B. 'pi3' oder 'docker'.

    .PARAMETER ScriptText
        Auszufuehrender Bash-Skripttext.

    .PARAMETER StandardInput
        Optionales sudo-Passwort im Klartext (nur im Speicher, nie loggen).
        Leer, wenn das Geraet sudo ohne Passwort erlaubt.

    .PARAMETER TimeoutSeconds
        Maximale Laufzeit in Sekunden.

    .EXAMPLE
        Invoke-RemoteLinuxSshScript -SshAlias 'pi3' -ScriptText "uname -r" -StandardInput $plain -TimeoutSeconds 120

    .OUTPUTS
        PSCustomObject mit Started, ExitCode, Output, ErrorOutput, TimedOut,
        ElapsedSeconds.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SshAlias,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$ScriptText,

        [AllowEmptyString()]
        [string]$StandardInput = '',

        [double]$TimeoutSeconds = 60
    )

    $normalizedScript = $ScriptText.Replace("`r`n", "`n").Replace("`r", "`n")
    if (-not $normalizedScript.EndsWith("`n")) {
        $normalizedScript += "`n"
    }

    if ([string]::IsNullOrEmpty($StandardInput)) {
        # NOPASSWD: Skript direkt an 'sudo -n bash -s' uebergeben.
        $remoteCommand = 'exec sudo -n bash -s'
        $combinedInput = $normalizedScript
    }
    else {
        # sudo liest die erste Zeile als Passwort; der Rest ist das Skript.
        $remoteCommand = 'exec sudo -k -S -p '''' bash -s'
        $combinedInput = $StandardInput + "`n" + $normalizedScript
    }
    return Invoke-RemoteLinuxSshProcess -SshAlias $SshAlias -RemoteCommand $remoteCommand -StandardInput $combinedInput -TimeoutSeconds $TimeoutSeconds
}

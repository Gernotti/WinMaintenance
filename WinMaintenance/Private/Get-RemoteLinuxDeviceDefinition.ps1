function Get-RemoteLinuxDeviceDefinition {
    <#
    .SYNOPSIS
        Liefert die bekannten Remote-Linux-Geraete.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Die Eintraege werden ueber die
        SSH-Aliase aus '~/.ssh/config' angesprochen. Jeder Eintrag nennt
        Id, SSH-Alias, Anzeigename, Hostname, Benutzer und die Datei fuer
        das DPAPI-verschluesselte sudo-Passwort.

    .EXAMPLE
        Get-RemoteLinuxDeviceDefinition

    .OUTPUTS
        System.Object[]. Hashtable je Geraet.
    #>
    [CmdletBinding()]
    [OutputType([hashtable[]])]
    param()

    return @(
        @{
            Id = 'RPi3'
            SshAlias = 'pi3'
            DisplayName = 'Raspberry Pi 3B (pi3)'
            HostName = 'ras01-pi3b.local'
            User = 'pi3'
            CredentialFileName = 'remote-linux-rpi3-sudo.credential'
        },
        @{
            Id = 'RPi5'
            SshAlias = 'docker'
            DisplayName = 'Raspberry Pi 5 (docker)'
            HostName = 'ras02-pi5.local'
            User = 'pi5'
            CredentialFileName = 'remote-linux-rpi5-sudo.credential'
        }
    )
}

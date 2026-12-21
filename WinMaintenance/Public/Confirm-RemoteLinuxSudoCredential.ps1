function Confirm-RemoteLinuxSudoCredential {
    <#
    .SYNOPSIS
        Stellt einen gueltigen sudo-Zugang fuer ein Remote-Linux-Geraet sicher.

    .DESCRIPTION
        Prueft zunaechst die SSH-Verbindung und ob sudo ohne Passwort
        (NOPASSWD) funktioniert. Andernfalls wird ein gespeichertes
        sudo-Passwort (DPAPI-verschluesselt unter '.secrets') geprueft oder
        bei Bedarf einmalig interaktiv abgefragt, validiert und gespeichert.
        Das Passwort wird nie protokolliert und nur ueber die Standardeingabe
        an sudo uebergeben.

        Mit -NoPasswordPrompt wird nicht gefragt; ein fehlendes oder
        ungueltiges Passwort liefert Success = $false.

    .PARAMETER DeviceId
        Id des Geraets: 'RPi3' (SSH-Alias pi3) oder 'RPi5' (SSH-Alias docker).

    .PARAMETER CredentialDirectory
        Verzeichnis der DPAPI-verschluesselten Passwortdateien. Ohne Angabe
        das .secrets-Verzeichnis des Laufs.

    .PARAMETER NoPasswordPrompt
        Fragt kein Passwort ab; ohne gueltigen Zugang ist Success = $false.

    .EXAMPLE
        $status = Confirm-RemoteLinuxSudoCredential -DeviceId 'RPi5'

    .EXAMPLE
        Confirm-RemoteLinuxSudoCredential -DeviceId 'RPi3' -NoPasswordPrompt

    .OUTPUTS
        PSCustomObject mit Success, Source, DeviceId, Device, SshAlias, Message.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '',
        Justification = 'CredentialDirectory ist der Pfad zum Verzeichnis der DPAPI-verschluesselten Passwortdateien, kein Klartextpasswort.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DeviceId,

        [string]$CredentialDirectory = $script:RemoteLinuxCredentialDirectory,

        [switch]$NoPasswordPrompt
    )

    $device = Get-RemoteLinuxDeviceDefinition | Where-Object { $_.Id -eq $DeviceId } | Select-Object -First 1
    if ($null -eq $device) {
        return [pscustomobject]@{
            Success = $false
            Source = 'UnknownDevice'
            DeviceId = $DeviceId
            Device = $DeviceId
            SshAlias = ''
            Message = "Unbekanntes Remote-Linux-Geraet '$DeviceId'."
        }
    }

    if ($script:RemoteLinuxPasswordlessDevices.ContainsKey($device.Id)) {
        return [pscustomobject]@{
            Success = $true
            Source = 'Passwordless'
            DeviceId = $device.Id
            Device = $device.DisplayName
            SshAlias = $device.SshAlias
            Message = "sudo ohne Passwort moeglich ($($device.DisplayName))."
        }
    }
    if ($script:RemoteLinuxSudoPasswordCache.ContainsKey($device.Id)) {
        return [pscustomobject]@{
            Success = $true
            Source = 'Cache'
            DeviceId = $device.Id
            Device = $device.DisplayName
            SshAlias = $device.SshAlias
            Message = "sudo-Zugang ist bereits geprueft ($($device.DisplayName))."
        }
    }

    $connection = Test-RemoteLinuxSshConnection -SshAlias $device.SshAlias
    if (-not $connection.Success) {
        return [pscustomobject]@{
            Success = $false
            Source = 'Unreachable'
            DeviceId = $device.Id
            Device = $device.DisplayName
            SshAlias = $device.SshAlias
            Message = $connection.Message
        }
    }

    if (Test-RemoteLinuxSudoAccess -SshAlias $device.SshAlias) {
        $script:RemoteLinuxPasswordlessDevices[$device.Id] = $true
        return [pscustomobject]@{
            Success = $true
            Source = 'Passwordless'
            DeviceId = $device.Id
            Device = $device.DisplayName
            SshAlias = $device.SshAlias
            Message = "sudo ohne Passwort moeglich ($($device.DisplayName))."
        }
    }

    if ([string]::IsNullOrWhiteSpace($CredentialDirectory)) {
        $CredentialDirectory = $script:RemoteLinuxCredentialDirectory
    }
    $passwordPath = Join-Path $CredentialDirectory $device.CredentialFileName
    $storedPassword = Get-WslSudoPassword -Path $passwordPath
    if ($null -ne $storedPassword -and (Test-RemoteLinuxSudoAccess -SshAlias $device.SshAlias -Password $storedPassword)) {
        $script:RemoteLinuxSudoPasswordCache[$device.Id] = $storedPassword
        return [pscustomobject]@{
            Success = $true
            Source = 'Stored'
            DeviceId = $device.Id
            Device = $device.DisplayName
            SshAlias = $device.SshAlias
            Message = "sudo-Passwort aus Datei geprueft ($($device.DisplayName))."
        }
    }

    if ($NoPasswordPrompt) {
        return [pscustomobject]@{
            Success = $false
            Source = 'NoPasswordPrompt'
            DeviceId = $device.Id
            Device = $device.DisplayName
            SshAlias = $device.SshAlias
            Message = "Kein gueltiges gespeichertes sudo-Passwort vorhanden ($($device.DisplayName))."
        }
    }

    $enteredPassword = $null
    try {
        $enteredPassword = Read-Host -AsSecureString "sudo-Passwort fuer $($device.DisplayName)"
    }
    catch {
        Write-Verbose "Passwortabfrage abgebrochen: $($_.Exception.Message)"
    }
    if ($null -eq $enteredPassword -or $enteredPassword.Length -eq 0) {
        Write-Warning "Remote-Linux-sudo-Passwort fuer '$($device.DisplayName)' wurde nicht eingegeben - das Geraet wird uebersprungen."
        return [pscustomobject]@{
            Success = $false
            Source = 'Cancelled'
            DeviceId = $device.Id
            Device = $device.DisplayName
            SshAlias = $device.SshAlias
            Message = "sudo-Passwort fuer $($device.DisplayName) wurde nicht eingegeben."
        }
    }

    if (-not (Test-RemoteLinuxSudoAccess -SshAlias $device.SshAlias -Password $enteredPassword)) {
        Write-Warning "Das eingegebene sudo-Passwort fuer '$($device.DisplayName)' ist ungueltig - das Geraet wird uebersprungen."
        return [pscustomobject]@{
            Success = $false
            Source = 'Invalid'
            DeviceId = $device.Id
            Device = $device.DisplayName
            SshAlias = $device.SshAlias
            Message = "Das eingegebene sudo-Passwort fuer $($device.DisplayName) ist ungueltig."
        }
    }

    $null = Set-WslSudoPassword -Password $enteredPassword -Path $passwordPath -Confirm:$false
    $script:RemoteLinuxSudoPasswordCache[$device.Id] = $enteredPassword
    return [pscustomobject]@{
        Success = $true
        Source = 'Prompted'
        DeviceId = $device.Id
        Device = $device.DisplayName
        SshAlias = $device.SshAlias
        Message = "sudo-Passwort geprueft und gespeichert ($($device.DisplayName))."
    }
}

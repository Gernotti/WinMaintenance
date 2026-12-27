function Confirm-RemoteLinuxSudoCredential {
    <#
    .SYNOPSIS
        Stellt einen gueltigen sudo-Zugang fuer ein Remote-Linux-Geraet sicher.

    .DESCRIPTION
        Prueft zunaechst die SSH-Verbindung und ein gespeichertes sudo-Passwort
        (DPAPI-verschluesselt in WinMaintenance.secrets). Nur wenn kein
        gespeichertes Passwort vorliegt oder es ungueltig ist, wird getestet,
        ob sudo ohne Passwort (NOPASSWD) funktioniert. Andernfalls wird bei
        Bedarf einmalig interaktiv ein Passwort abgefragt, validiert und
        gespeichert. Das Passwort wird nie protokolliert und nur ueber die
        Standardeingabe an sudo uebergeben.

        Mit -NoPasswordPrompt wird nicht gefragt; ein fehlendes oder
        ungueltiges Passwort liefert Success = $false.

    .PARAMETER DeviceId
        Id des Geraets: 'RPi3' (SSH-Alias pi3) oder 'RPi5' (SSH-Alias docker).

    .PARAMETER SecretsFile
        Pfad der gemeinsamen Secrets-Datei. Ohne Angabe WinMaintenance.secrets
        neben dem aufrufenden Skript.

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
        Justification = 'SecretsFile ist der Pfad zur DPAPI-verschluesselten Secrets-Datei, kein Klartextpasswort.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DeviceId,

        [string]$SecretsFile = $script:MaintenanceSecretsFile,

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
            Message = 'sudo ohne Passwort moeglich.'
        }
    }
    if ($script:RemoteLinuxSudoPasswordCache.ContainsKey($device.Id)) {
        return [pscustomobject]@{
            Success = $true
            Source = 'Cache'
            DeviceId = $device.Id
            Device = $device.DisplayName
            SshAlias = $device.SshAlias
            Message = 'sudo-Zugang ist bereits geprueft.'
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

    if ([string]::IsNullOrWhiteSpace($SecretsFile)) {
        $SecretsFile = $script:MaintenanceSecretsFile
    }
    $storedPassword = Get-MaintenanceSecret -SecretsFile $SecretsFile -Name $device.SecretName
    if ($null -ne $storedPassword -and (Test-RemoteLinuxSudoAccess -SshAlias $device.SshAlias -Password $storedPassword)) {
        $script:RemoteLinuxSudoPasswordCache[$device.Id] = $storedPassword
        return [pscustomobject]@{
            Success = $true
            Source = 'Stored'
            DeviceId = $device.Id
            Device = $device.DisplayName
            SshAlias = $device.SshAlias
            Message = 'sudo-Passwort aus Datei geprueft.'
        }
    }

    # Gespeichertes Passwort fehlt oder ist ungueltig: NOPASSWD testen, um
    # festzustellen, ob ueberhaupt eine neue Passwortabfrage noetig ist.
    if (Test-RemoteLinuxSudoAccess -SshAlias $device.SshAlias) {
        $script:RemoteLinuxPasswordlessDevices[$device.Id] = $true
        return [pscustomobject]@{
            Success = $true
            Source = 'Passwordless'
            DeviceId = $device.Id
            Device = $device.DisplayName
            SshAlias = $device.SshAlias
            Message = 'sudo ohne Passwort moeglich.'
        }
    }

    if ($NoPasswordPrompt) {
        return [pscustomobject]@{
            Success = $false
            Source = 'NoPasswordPrompt'
            DeviceId = $device.Id
            Device = $device.DisplayName
            SshAlias = $device.SshAlias
            Message = 'Kein gueltiges gespeichertes sudo-Passwort vorhanden.'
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
            Message = 'sudo-Passwort wurde nicht eingegeben.'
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
            Message = 'Das eingegebene sudo-Passwort ist ungueltig.'
        }
    }

    $null = Set-MaintenanceSecret -SecretsFile $SecretsFile -Name $device.SecretName -Password $enteredPassword -Confirm:$false
    $script:RemoteLinuxSudoPasswordCache[$device.Id] = $enteredPassword
    return [pscustomobject]@{
        Success = $true
        Source = 'Prompted'
        DeviceId = $device.Id
        Device = $device.DisplayName
        SshAlias = $device.SshAlias
        Message = 'sudo-Passwort geprueft und gespeichert.'
    }
}

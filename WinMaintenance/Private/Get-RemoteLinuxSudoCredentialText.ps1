function Get-RemoteLinuxSudoCredentialText {
    <#
    .SYNOPSIS
        Liefert das zwischengespeicherte sudo-Passwort fuer ein Geraet.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Gibt fuer NOPASSWD-Geraete einen
        leeren String und fuer Geraete mit geprueftem Passwort den
        Klartext im Speicher zurueck. Ist kein Zugang geprueft, ist das
        Ergebnis $null. Der Aufrufer setzt die Variable nach Gebrauch auf
        $null; es wird nie protokolliert.

    .PARAMETER DeviceId
        Id des Geraets aus Get-RemoteLinuxDeviceDefinition (z. B. 'RPi3').

    .EXAMPLE
        $plain = Get-RemoteLinuxSudoCredentialText -DeviceId 'RPi3'

    .OUTPUTS
        System.String oder $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DeviceId
    )

    if ($script:RemoteLinuxPasswordlessDevices.ContainsKey($DeviceId)) {
        return ''
    }
    if (-not $script:RemoteLinuxSudoPasswordCache.ContainsKey($DeviceId)) {
        return $null
    }

    $secureString = $script:RemoteLinuxSudoPasswordCache[$DeviceId]
    if ($null -eq $secureString) {
        return $null
    }

    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureString)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    }
    finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Set-WslSudoPassword {
    <#
    .SYNOPSIS
        Speichert das sudo-Passwort fuer WSL verschluesselt.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Verschlüsselt das Passwort mit
        'ConvertFrom-SecureString' (DPAPI, an Benutzer und Rechner gebunden)
        und schreibt es in die angegebene Datei. Eine bestehende Datei wird
        ersetzt. Die Rechte der Datei werden auf den aktuellen Benutzer
        beschraenkt (Vererbung aus).

        Das Klartext-Passwort wird nie geschrieben und nie protokolliert.

    .PARAMETER Password
        Das zu speichernde Passwort als SecureString.

    .PARAMETER Path
        Vollstaendiger Pfad der Passwortdatei.

    .EXAMPLE
        Set-WslSudoPassword -Password $secure -Path 'C:\...\.secrets\wsl-sudo.credential'

    .OUTPUTS
        String mit dem Pfad der geschriebenen Datei.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [Security.SecureString]$Password,

        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $directory = Split-Path -Parent -Path $Path
    if (-not $directory) {
        throw "Ungueltiger Pfad fuer die Passwortdatei: '$Path'."
    }

    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    if (-not $PSCmdlet.ShouldProcess($Path, 'sudo-Passwort verschluesselt speichern')) {
        return $Path
    }

    $encrypted = ConvertFrom-SecureString -SecureString $Password
    $tempPath = $Path + '.tmp'

    [IO.File]::WriteAllText($tempPath, $encrypted, (New-Object Text.UTF8Encoding($false)))

    # Zugriff auf den aktuellen Benutzer beschraenken.
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $acl = New-Object Security.AccessControl.FileSecurity
    $acl.SetAccessRuleProtection($true, $false)
    $rule = New-Object Security.AccessControl.FileSystemAccessRule(
        $identity,
        [Security.AccessControl.FileSystemRights]::FullControl,
        [Security.AccessControl.AccessControlType]::Allow)
    $acl.AddAccessRule($rule)
    Set-Acl -LiteralPath $tempPath -AclObject $acl

    Move-Item -LiteralPath $tempPath -Destination $Path -Force

    return $Path
}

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

    # Die Datei in einem eigenen, sofort gesperrten Staging-Ordner anlegen.
    # Ein nachtraegliches Set-Acl auf der Zieldatei liesse ein kurzes
    # Zeitfenster mit geerbten Rechten offen; im gesperrten Ordner ist die
    # Datei von der ersten Sekunde an nur fuer den aktuellen Benutzer lesbar.
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $stagingDirectory = $Path + '.staging'

    if (Test-Path -LiteralPath $stagingDirectory) {
        Remove-Item -LiteralPath $stagingDirectory -Recurse -Force
    }
    New-Item -ItemType Directory -Path $stagingDirectory -Force | Out-Null

    $directoryAcl = New-Object Security.AccessControl.DirectorySecurity
    $directoryAcl.SetAccessRuleProtection($true, $false)
    $directoryAcl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
                $identity,
                [Security.AccessControl.FileSystemRights]::FullControl,
                [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
                [Security.AccessControl.PropagationFlags]::None,
                [Security.AccessControl.AccessControlType]::Allow)))
    Set-Acl -LiteralPath $stagingDirectory -AclObject $directoryAcl

    $tempPath = Join-Path $stagingDirectory 'credential.tmp'
    try {
        [IO.File]::WriteAllText($tempPath, $encrypted, (New-Object Text.UTF8Encoding($false)))

        # Die geerbten Rechte als explizite, geschuetzte Regel festschreiben;
        # Move-Item behaelt diesen Deskriptor bei.
        $fileAcl = New-Object Security.AccessControl.FileSecurity
        $fileAcl.SetAccessRuleProtection($true, $false)
        $fileAcl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
                    $identity,
                    [Security.AccessControl.FileSystemRights]::FullControl,
                    [Security.AccessControl.AccessControlType]::Allow)))
        Set-Acl -LiteralPath $tempPath -AclObject $fileAcl

        Move-Item -LiteralPath $tempPath -Destination $Path -Force
    }
    finally {
        Remove-Item -LiteralPath $stagingDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }

    return $Path
}

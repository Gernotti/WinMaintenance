function Set-MaintenanceSecret {
    <#
    .SYNOPSIS
        Speichert ein DPAPI-verschluesseltes Geheimnis in WinMaintenance.secrets.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Verschluesselt das Passwort mit
        'ConvertFrom-SecureString' (DPAPI, an Benutzer und Rechner gebunden)
        und aktualisiert den Eintrag in der gemeinsamen Secrets-Datei. Andere
        Eintraege bleiben unveraendert erhalten. Die Kopfzeile nennt die
        erstellende und die aendernde WinMaintenance-Version samt Zeitpunkt;
        beim ersten Anlegen sind beide identisch. Die Datei wird in einem
        gesperrten Staging-Ordner mit expliziter Benutzer-ACL angelegt und
        atomar an den Zielort verschoben.

    .PARAMETER SecretsFile
        Pfad zu WinMaintenance.secrets.

    .PARAMETER Name
        Schluessel des Eintrags.

    .PARAMETER Password
        Zu speicherndes Passwort als SecureString.

    .PARAMETER RuntimeVersion
        Optional: zu protokollierende WinMaintenance-Version (fuer Tests).
        Ohne Angabe die Version des geladenen Moduls.

    .PARAMETER Timestamp
        Optional: zu protokollierender Zeitpunkt (fuer Tests) im Format
        'yyyy-MM-dd HH:mm:ss'. Ohne Angabe der aktuelle Zeitpunkt.

    .OUTPUTS
        System.String - Pfad der Secrets-Datei.

    .EXAMPLE
        Set-MaintenanceSecret -SecretsFile 'C:\...\WinMaintenance.secrets' -Name 'wsl' -Password $secure
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SecretsFile,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9._-]*$')]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [Security.SecureString]$Password,

        [string]$RuntimeVersion = '',

        [string]$Timestamp = ''
    )

    if ([string]::IsNullOrWhiteSpace($SecretsFile)) {
        throw 'Ungueltiger Pfad fuer die Secrets-Datei.'
    }
    if ([string]::IsNullOrWhiteSpace($RuntimeVersion)) {
        $RuntimeVersion = Get-MaintenanceModuleVersion
    }
    if ([string]::IsNullOrWhiteSpace($Timestamp)) {
        $Timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    }

    if (-not $PSCmdlet.ShouldProcess($SecretsFile, "Geheimnis '$Name' verschluesselt speichern")) {
        return $SecretsFile
    }

    $existingText = ''
    if (Test-Path -LiteralPath $SecretsFile) {
        try {
            $existingText = [IO.File]::ReadAllText($SecretsFile, [Text.Encoding]::UTF8)
        }
        catch {
            throw "Bestehende Secrets-Datei konnte nicht gelesen werden: $($_.Exception.Message)"
        }
    }

    $parsed = ConvertFrom-MaintenanceSecretsText -Text $existingText
    if ($parsed.HeaderValid) {
        $createdVersion = $parsed.CreatedVersion
        $createdAt = $parsed.CreatedAt
    }
    else {
        $createdVersion = $RuntimeVersion
        $createdAt = $Timestamp
    }

    $encrypted = ConvertFrom-SecureString -SecureString $Password
    $entries = $parsed.Entries
    $updated = $false
    foreach ($key in @($entries.Keys)) {
        if ($key -ieq $Name) {
            $entries[$key] = $encrypted
            $updated = $true
            break
        }
    }
    if (-not $updated) {
        $entries[$Name] = $encrypted
    }

    $content = ConvertTo-MaintenanceSecretsText -CreatedVersion $createdVersion -CreatedAt $createdAt `
        -ModifiedVersion $RuntimeVersion -ModifiedAt $Timestamp -Entries $entries

    $directory = Split-Path -Parent -Path $SecretsFile
    if ([string]::IsNullOrWhiteSpace($directory)) {
        throw "Ungueltiger Pfad fuer die Secrets-Datei: '$SecretsFile'."
    }
    if (-not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    # Wie bisher: Datei im gesperrten Staging-Ordner mit Benutzer-ACL anlegen
    # und erst dann atomar an den Zielort verschieben; kein Zeitfenster mit
    # geerbten Rechten.
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $stagingDirectory = $SecretsFile + '.staging'
    if (Test-Path -LiteralPath $stagingDirectory) {
        Remove-Item -LiteralPath $stagingDirectory -Recurse -Force
    }
    New-Item -ItemType Directory -Path $stagingDirectory -Force | Out-Null

    try {
        $directoryAcl = New-Object Security.AccessControl.DirectorySecurity
        $directoryAcl.SetAccessRuleProtection($true, $false)
        $directoryAcl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
                    $identity,
                    [Security.AccessControl.FileSystemRights]::FullControl,
                    [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
                    [Security.AccessControl.PropagationFlags]::None,
                    [Security.AccessControl.AccessControlType]::Allow)))
        Set-Acl -LiteralPath $stagingDirectory -AclObject $directoryAcl

        $tempPath = Join-Path $stagingDirectory 'secrets.tmp'
        [IO.File]::WriteAllText($tempPath, $content, (New-Object Text.UTF8Encoding($false)))

        $fileAcl = New-Object Security.AccessControl.FileSecurity
        $fileAcl.SetAccessRuleProtection($true, $false)
        $fileAcl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
                    $identity,
                    [Security.AccessControl.FileSystemRights]::FullControl,
                    [Security.AccessControl.AccessControlType]::Allow)))
        Set-Acl -LiteralPath $tempPath -AclObject $fileAcl

        Move-Item -LiteralPath $tempPath -Destination $SecretsFile -Force
    }
    finally {
        Remove-Item -LiteralPath $stagingDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }

    return $SecretsFile
}

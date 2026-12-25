function Get-MaintenanceSecret {
    <#
    .SYNOPSIS
        Liest ein DPAPI-verschluesseltes Geheimnis aus WinMaintenance.secrets.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die gemeinsame Secrets-Datei,
        sucht den Eintrag mit dem angegebenen Schluessel und entschluesselt den
        Wert per DPAPI ('ConvertTo-SecureString'). Fehlt die Datei, fehlt der
        Schluessel oder ist der Wert ungueltig, ist das Ergebnis $null.

    .PARAMETER SecretsFile
        Pfad zu WinMaintenance.secrets.

    .PARAMETER Name
        Schluessel des Eintrags, z. B. 'wsl'.

    .OUTPUTS
        System.Security.SecureString oder $null.

    .EXAMPLE
        $password = Get-MaintenanceSecret -SecretsFile 'C:\...\WinMaintenance.secrets' -Name 'wsl'
    #>
    [CmdletBinding()]
    [OutputType([Security.SecureString])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$SecretsFile,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Name
    )

    if ([string]::IsNullOrWhiteSpace($SecretsFile) -or [string]::IsNullOrWhiteSpace($Name)) {
        return $null
    }
    if (-not (Test-Path -LiteralPath $SecretsFile)) {
        return $null
    }

    try {
        $text = [IO.File]::ReadAllText($SecretsFile, [Text.Encoding]::UTF8)
    }
    catch {
        Write-Verbose "Secrets-Datei konnte nicht gelesen werden: $($_.Exception.Message)"
        return $null
    }

    $parsed = ConvertFrom-MaintenanceSecretsText -Text $text
    $encrypted = $null
    foreach ($key in @($parsed.Entries.Keys)) {
        if ($key -ieq $Name) {
            $encrypted = [string]$parsed.Entries[$key]
            break
        }
    }
    if ([string]::IsNullOrWhiteSpace($encrypted)) {
        return $null
    }

    try {
        return (ConvertTo-SecureString -String $encrypted -ErrorAction Stop)
    }
    catch {
        Write-Verbose "Geheimnis '$Name' konnte nicht entschluesselt werden: $($_.Exception.Message)"
        return $null
    }
}

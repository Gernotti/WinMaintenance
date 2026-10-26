function Get-WslSudoPassword {
    <#
    .SYNOPSIS
        Liest das gespeicherte sudo-Passwort fuer WSL.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die Datei mit dem
        DPAPI-verschluesselten Passwort (Ergebnis von
        'ConvertFrom-SecureString') und entschluesselt sie. Fehlt die Datei,
        ist sie leer oder kann sie nicht entschluesselt werden (anderer
        Benutzer/Rechner), ist das Ergebnis $null.

    .PARAMETER Path
        Vollstaendiger Pfad der Passwortdatei.

    .EXAMPLE
        Get-WslSudoPassword -Path 'C:\...\.secrets\wsl-sudo.credential'

    .OUTPUTS
        System.Security.SecureString oder $null.
    #>
    [CmdletBinding()]
    [OutputType([Security.SecureString])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }

    try {
        $encrypted = (Get-Content -LiteralPath $Path -Raw -ErrorAction Stop).Trim()
    }
    catch {
        Write-Verbose "Passwortdatei konnte nicht gelesen werden: $($_.Exception.Message)"
        return $null
    }

    if ([string]::IsNullOrWhiteSpace($encrypted)) {
        return $null
    }

    try {
        return (ConvertTo-SecureString -String $encrypted -ErrorAction Stop)
    }
    catch {
        Write-Verbose "Gespeichertes sudo-Passwort konnte nicht entschluesselt werden: $($_.Exception.Message)"
        return $null
    }
}

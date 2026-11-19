function Test-WslSudoPassword {
    <#
    .SYNOPSIS
        Prueft ein sudo-Passwort in einer WSL-Distribution.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Uebergibt das Passwort ueber die
        Standardeingabe an 'sudo -S -k -v' und prueft die Rueckmeldung.
        '-k' erzwingt eine echte Authentifizierung (kein zwischengespeicherter
        Zeitstempel); die Prompt-Ausgabe wird mit '-p ""' unterdrueckt.

        Das Passwort wird weder als Argument uebergeben noch protokolliert.

    .PARAMETER Distribution
        Name der WSL-Distribution, z. B. 'Ubuntu'.

    .PARAMETER Password
        Das zu pruefende Passwort als SecureString.

    .EXAMPLE
        Test-WslSudoPassword -Distribution 'Ubuntu' -Password $secure

    .OUTPUTS
        Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Distribution,

        [Parameter(Mandatory = $true)]
        [Security.SecureString]$Password
    )

    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password)
    $plain = $null
    $exitCode = 1

    $previousEncoding = [Console]::OutputEncoding
    $previousUtf8 = $env:WSL_UTF8
    $previousOutputEncoding = $OutputEncoding

    try {
        $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)

        [Console]::OutputEncoding = [Text.Encoding]::UTF8
        $env:WSL_UTF8 = '1'
        $OutputEncoding = New-Object Text.UTF8Encoding($false)

        Get-NativeCommandOutput -FilePath 'wsl.exe' -ArgumentList @('-d', $Distribution, '--', 'sudo', '-S', '-k', '-p', '', '-v') -InputObject $plain | Out-Null
        $exitCode = $LASTEXITCODE
    }
    catch {
        Write-Verbose "sudo-Passwort konnte nicht geprueft werden: $($_.Exception.Message)"
        return $false
    }
    finally {
        $plain = $null
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        [Console]::OutputEncoding = $previousEncoding
        $env:WSL_UTF8 = $previousUtf8
        $OutputEncoding = $previousOutputEncoding
    }

    return ($exitCode -eq 0)
}

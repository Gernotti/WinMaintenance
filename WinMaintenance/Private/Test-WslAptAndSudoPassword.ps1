function Test-WslAptAndSudoPassword {
    <#
    .SYNOPSIS
        Prueft apt-Verfuegbarkeit und sudo-Passwort in einem WSL-Aufruf.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fuehrt in der Distribution in einem
        einzigen bash-Aufruf zuerst 'command -v apt-get' und danach
        'sudo -S -k -v' aus. Das Passwort wird ueber die Standardeingabe
        uebergeben und nie protokolliert. Exit-Code 21 bedeutet: kein apt-get
        vorhanden; Exit-Code 0: apt-get vorhanden und Passwort gueltig.

    .PARAMETER Distribution
        Name der WSL-Distribution, z. B. 'Ubuntu'.

    .PARAMETER Password
        Zu pruefendes sudo-Passwort als SecureString.

    .EXAMPLE
        Test-WslAptAndSudoPassword -Distribution 'Ubuntu' -Password $secure

    .OUTPUTS
        PSCustomObject mit AptAvailable, Success und ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Distribution,

        [Parameter(Mandatory = $true)]
        [Security.SecureString]$Password
    )

    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password)
    $plain = $null
    $exitCode = 1
    $invocationFailed = $false

    $previousEncoding = [Console]::OutputEncoding
    $previousUtf8 = $env:WSL_UTF8
    $previousOutputEncoding = $OutputEncoding

    try {
        $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)

        [Console]::OutputEncoding = [Text.Encoding]::UTF8
        $env:WSL_UTF8 = '1'
        $OutputEncoding = New-Object Text.UTF8Encoding($false)

        $probeScript = 'command -v apt-get >/dev/null 2>&1 || exit 21; sudo -S -k -p "" -v'
        Get-NativeCommandOutput -FilePath 'wsl.exe' -ArgumentList @('-d', $Distribution, '--', 'bash', '-lc', $probeScript) -InputObject $plain | Out-Null
        $exitCode = $LASTEXITCODE
    }
    catch {
        Write-Verbose "WSL-Pruefung (apt/sudo) fehlgeschlagen: $($_.Exception.Message)"
        $invocationFailed = $true
    }
    finally {
        $plain = $null
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        [Console]::OutputEncoding = $previousEncoding
        $env:WSL_UTF8 = $previousUtf8
        $OutputEncoding = $previousOutputEncoding
    }

    return [pscustomobject]@{
        AptAvailable = (-not $invocationFailed -and $exitCode -ne 21)
        Success = (-not $invocationFailed -and $exitCode -eq 0)
        ExitCode = $exitCode
    }
}

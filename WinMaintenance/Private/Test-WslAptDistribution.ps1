function Test-WslAptDistribution {
    <#
    .SYNOPSIS
        Prueft, ob eine WSL-Distribution apt-get bereitstellt.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fuehrt in der angegebenen Distribution
        'command -v apt-get' aus. Nur wenn apt-get gefunden wird, kann der
        WSL-Wartungsschritt die Pakete aktualisieren.

    .PARAMETER Name
        Name der WSL-Distribution, z. B. 'Ubuntu'.

    .EXAMPLE
        Test-WslAptDistribution -Name 'Ubuntu'

    .OUTPUTS
        Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    if (-not (Get-Variable -Name WslAptDistributionCache -Scope Script -ErrorAction SilentlyContinue)) {
        $script:WslAptDistributionCache = @{}
    }
    if ($script:WslAptDistributionCache.ContainsKey($Name)) {
        return [bool]$script:WslAptDistributionCache[$Name]
    }

    $previousEncoding = [Console]::OutputEncoding
    $previousUtf8 = $env:WSL_UTF8
    $aptPath = ''
    $exitCode = 1

    try {
        [Console]::OutputEncoding = [Text.Encoding]::UTF8
        $env:WSL_UTF8 = '1'
        $aptPath = ((Get-NativeCommandOutput -FilePath 'wsl.exe' -ArgumentList @('-d', $Name, '--', 'bash', '-lc', 'command -v apt-get')) -join [Environment]::NewLine).Trim()
        $exitCode = $LASTEXITCODE
    }
    catch {
        Write-Verbose "apt-get-Pruefung in '$Name' fehlgeschlagen: $($_.Exception.Message)"
        return $false
    }
    finally {
        [Console]::OutputEncoding = $previousEncoding
        $env:WSL_UTF8 = $previousUtf8
    }

    if ($exitCode -ne 0) {
        $script:WslAptDistributionCache[$Name] = $false
        return $false
    }

    $result = ($aptPath -like '*/apt-get')
    $script:WslAptDistributionCache[$Name] = $result
    return $result
}

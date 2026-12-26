function Get-WingetInstalledVersion {
    <#
    .SYNOPSIS
        Ermittelt den Installationsstatus eines winget-Pakets.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ruft 'winget list --id <ID> --exact
        --source winget --disable-interactivity --accept-source-agreements'
        auf und liest die installierte Version aus der Ausgabe. Der
        Exit-Code -1978335212 bedeutet, dass kein installiertes Paket zu
        den Eingabekriterien gefunden wurde.

    .PARAMETER WingetCommand
        Aufruf oder Pfad des winget-Kommandos.

    .PARAMETER PackageId
        Exakte winget-Paket-ID.

    .EXAMPLE
        Get-WingetInstalledVersion -WingetCommand 'winget' -PackageId '7zip.7zip'

    .OUTPUTS
        PSCustomObject mit Installed, Version, ExitCode und Error.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$WingetCommand,

        [Parameter(Mandatory = $true)]
        [string]$PackageId
    )

    $noInstalledExitCode = -1978335212
    $output = ''
    $exitCode = 0
    try {
        $output = [string](& $WingetCommand list --id $PackageId --exact --source winget --disable-interactivity --accept-source-agreements 2>&1 | Out-String)
        if (Test-Path -LiteralPath variable:LASTEXITCODE) {
            $exitCode = [int]$LASTEXITCODE
        }
    }
    catch {
        return [pscustomobject]@{
            Installed = $false
            Version = ''
            ExitCode = -1
            Error = $_.Exception.Message
        }
    }

    if ($exitCode -eq $noInstalledExitCode) {
        return [pscustomobject]@{
            Installed = $false
            Version = ''
            ExitCode = $exitCode
            Error = ''
        }
    }

    if ($exitCode -ne 0) {
        return [pscustomobject]@{
            Installed = $false
            Version = ''
            ExitCode = $exitCode
            Error = "winget list meldet Exit-Code $exitCode."
        }
    }

    $version = ''
    $pattern = '(?im)^.*?\s+' + [regex]::Escape($PackageId) + '\s+(\S+)\s*$'
    $match = [regex]::Match($output, $pattern)
    if ($match.Success) {
        $version = $match.Groups[1].Value.Trim()
    }

    return [pscustomobject]@{
        Installed = $true
        Version = $version
        ExitCode = $exitCode
        Error = ''
    }
}

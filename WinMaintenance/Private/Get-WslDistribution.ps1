function Get-WslDistribution {
    <#
    .SYNOPSIS
        Liefert die installierten WSL-Distributionen.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die Ausgabe von
        'wsl.exe -l -v' und liefert je Distribution Name, Status, Version und
        die Information, ob es sich um die Standarddistribution handelt.

        Ist wsl.exe nicht vorhanden, WSL nicht nutzbar oder die Umgebungsvariable
        WINMAINTENANCE_TEST_NO_WSL auf '1' gesetzt (Integrationstests), ist das
        Ergebnis eine leere Liste.

    .EXAMPLE
        Get-WslDistribution

    .OUTPUTS
        PSCustomObject[] mit Name, IsDefault, State und Version.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    if ($env:WINMAINTENANCE_TEST_NO_WSL -eq '1') {
        return @()
    }

    $wslCommand = Get-Command -Name 'wsl.exe' -ErrorAction SilentlyContinue
    if (-not $wslCommand) {
        return @()
    }

    $previousEncoding = [Console]::OutputEncoding
    $previousUtf8 = $env:WSL_UTF8
    $lines = @()

    try {
        [Console]::OutputEncoding = [Text.Encoding]::UTF8
        $env:WSL_UTF8 = '1'
        $lines = @(Get-NativeCommandOutput -FilePath 'wsl.exe' -ArgumentList @('-l', '-v') | ForEach-Object { [string]$_ })
    }
    catch {
        Write-Verbose "WSL-Distributionen konnten nicht ermittelt werden: $($_.Exception.Message)"
        return @()
    }
    finally {
        [Console]::OutputEncoding = $previousEncoding
        $env:WSL_UTF8 = $previousUtf8
    }

    $distributions = @()
    foreach ($line in $lines) {
        # Spalten: [*] Name <2+ Leerzeichen> Status <Leerzeichen> Version
        if ($line -match '^\s*(?<default>\*)?\s*(?<name>.+?)\s{2,}(?<state>\S+)\s+(?<version>\d+)\s*$') {
            $distributions += [pscustomobject]@{
                Name = $Matches['name'].Trim()
                IsDefault = [bool]$Matches['default']
                State = $Matches['state']
                Version = [int]$Matches['version']
            }
        }
    }

    return $distributions
}

function Get-InstalledApplicationEntry {
    <#
    .SYNOPSIS
        Liest die Uninstall-Registrierungseintraege einer Anwendung.
    .DESCRIPTION
        Sucht in den Uninstall-Schluesseln (HKLM 64/32 Bit und HKCU) nach
        einem exakt passenden DisplayName. Geliefert werden Version und
        InstallLocation ohne abschliessenden Backslash.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DisplayName
    )

    $uninstallPaths = @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    $entries = Get-ItemProperty -Path $uninstallPaths -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -eq $DisplayName }

    foreach ($entry in @($entries)) {
        [pscustomobject]@{
            DisplayName = [string]$entry.DisplayName
            DisplayVersion = [string]$entry.DisplayVersion
            InstallLocation = ([string]$entry.InstallLocation).TrimEnd('\')
        }
    }
}

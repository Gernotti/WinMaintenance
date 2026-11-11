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

    # Unter StrictMode werfen fehlende Registrierungswerte eine Exception;
    # deshalb Eigenschaften vor dem Zugriff pruefen (wie in
    # Get-BloatwareInstallation).
    $entries = @()
    foreach ($uninstallPath in $uninstallPaths) {
        foreach ($item in @(Get-ItemProperty -Path $uninstallPath -ErrorAction SilentlyContinue)) {
            if (-not $item.PSObject.Properties['DisplayName']) {
                continue
            }
            if ($item.DisplayName -ne $DisplayName) {
                continue
            }

            $displayVersion = ''
            if ($item.PSObject.Properties['DisplayVersion']) {
                $displayVersion = [string]$item.DisplayVersion
            }
            $installLocation = ''
            if ($item.PSObject.Properties['InstallLocation']) {
                $installLocation = ([string]$item.InstallLocation).TrimEnd('\')
            }

            $entries += [pscustomobject]@{
                DisplayName = [string]$item.DisplayName
                DisplayVersion = $displayVersion
                InstallLocation = $installLocation
            }
        }
    }
    $entries
}

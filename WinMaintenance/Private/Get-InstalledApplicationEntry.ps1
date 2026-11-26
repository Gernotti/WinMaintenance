function Get-InstalledApplicationEntry {
    <#
    .SYNOPSIS
        Liest die Uninstall-Registrierungseintraege einer Anwendung.

    .DESCRIPTION
        Sucht in den Uninstall-Schluesseln (HKLM 64/32 Bit und HKCU) nach
        einem exakt passenden DisplayName. Liefert hoechstens einen Eintrag je
        DisplayName mit Version und InstallLocation ohne abschliessenden
        Backslash.

        Existieren mehrere Eintraege - etwa eine alte MSI-Version neben einer
        neuen - gilt der Eintrag mit der hoechsten Version. Die abweichenden
        Eintraege werden protokolliert, sofern ein Logpfad angegeben ist. So
        verhindert eine veraltete Registrierung nicht mehr die Erkennung einer
        erfolgreichen Aktualisierung.

    .PARAMETER DisplayName
        Exakter Anzeigename des Programms.

    .PARAMETER LogPath
        Optionale Protokolldatei fuer Hinweise auf doppelte Eintraege.

    .EXAMPLE
        Get-InstalledApplicationEntry -DisplayName 'KeePassXC'

    .OUTPUTS
        PSCustomObject mit DisplayName, DisplayVersion und InstallLocation.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DisplayName,

        [string]$LogPath
    )

    $uninstallPaths = @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    # Unter StrictMode werfen fehlende Registrierungswerte eine Exception;
    # deshalb Eigenschaften vor dem Zugriff pruefen (wie in
    # Get-BloatwareInstallation).
    $best = $null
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

            $candidate = [pscustomobject]@{
                DisplayName = [string]$item.DisplayName
                DisplayVersion = $displayVersion
                InstallLocation = $installLocation
            }

            if ($null -eq $best) {
                $best = $candidate
                continue
            }

            $comparison = Compare-ApplicationVersion -Left $candidate.DisplayVersion -Right $best.DisplayVersion
            if (-not [string]::IsNullOrWhiteSpace($LogPath)) {
                $kept = if ($comparison -gt 0) { $candidate.DisplayVersion } else { $best.DisplayVersion }
                "${DisplayName}: mehrere Uninstall-Eintraege ($($best.DisplayVersion), $($candidate.DisplayVersion)) - es gilt die hoechste Version $kept." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            if ($comparison -gt 0) {
                $best = $candidate
            }
        }
    }

    if ($null -ne $best) {
        $best
    }
}

function Get-LyXInstallation {
    <#
    .SYNOPSIS
        Ermittelt die lokale LyX-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest den Deinstallationseintrag
        'LyX ...' (Publisher 'LyX Team') und die ausfuehrbare Datei
        'bin\LyX.exe'. Auf dem Referenzsystem liegt LyX unter
        'C:\LaTeX\LyX'; dieser Ort wird auch ohne Registry-Eintrag geprueft.

        Im Integrationstest (WINMAINTENANCE_TEST_LYX=1) wird nichts geliefert,
        damit der Wartungslauf keine echte LyX-Installation veraendert.

    .EXAMPLE
        Get-LyXInstallation

    .OUTPUTS
        PSCustomObject mit InstallPath, ExePath, Version und UninstallPath
        oder $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    if ($env:WINMAINTENANCE_TEST_LYX -eq '1') {
        return
    }

    $entry = Get-ItemProperty -Path @(
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    ) -ErrorAction SilentlyContinue |
        Where-Object {
            $displayName = if ($null -ne $_.PSObject.Properties['DisplayName']) { [string]$_.DisplayName } else { '' }
            $publisher = if ($null -ne $_.PSObject.Properties['Publisher']) { [string]$_.Publisher } else { '' }
            return ($displayName -match '^LyX(?:\s|$)' -or $publisher -eq 'LyX Team')
        } |
        Select-Object -First 1

    $candidates = @()
    if ($null -ne $entry -and $null -ne $entry.PSObject.Properties['InstallLocation'] -and
        -not [string]::IsNullOrWhiteSpace([string]$entry.InstallLocation)) {
        $registeredPath = ([string]$entry.InstallLocation).Trim().Trim([char]'"').Trim([char]"'")
        if (-not [string]::IsNullOrWhiteSpace($registeredPath)) {
            $candidates += $registeredPath
        }
    }
    $candidates += 'C:\LaTeX\LyX'

    $installPath = ''
    $exePath = ''
    foreach ($candidate in $candidates) {
        $normalized = $candidate.Replace('/', '\').TrimEnd('\')
        if ([string]::IsNullOrWhiteSpace($normalized)) { continue }
        $candidateExe = Join-Path $normalized 'bin\LyX.exe'
        if (Test-Path -LiteralPath $candidateExe -PathType Leaf) {
            $installPath = $normalized
            $exePath = $candidateExe
            break
        }
    }
    if ([string]::IsNullOrWhiteSpace($exePath)) {
        return
    }

    $version = ''
    try {
        $version = [string](Get-Item -LiteralPath $exePath).VersionInfo.ProductVersion
    }
    catch {
        $version = ''
    }
    if ([string]::IsNullOrWhiteSpace($version) -or $version -match 'VERSION') {
        $version = ''
    }
    if ([string]::IsNullOrWhiteSpace($version) -and $null -ne $entry -and
        $null -ne $entry.PSObject.Properties['DisplayVersion']) {
        $version = [string]$entry.DisplayVersion
    }
    $version = $version.Trim()

    $uninstallPath = Join-Path $installPath 'Uninstall-LyX.exe'
    if (-not (Test-Path -LiteralPath $uninstallPath)) {
        $uninstallPath = ''
    }

    [pscustomobject]@{
        InstallPath = $installPath
        ExePath = $exePath
        Version = $version
        UninstallPath = $uninstallPath
    }
}

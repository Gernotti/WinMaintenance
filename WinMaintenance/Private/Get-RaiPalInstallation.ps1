function Get-RaiPalInstallation {
    <#
    .SYNOPSIS
        Ermittelt die lokale Rai-Pal-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest den Deinstallationseintrag
        'Rai Pal' und die ausfuehrbare Datei. Der Installationsordner kann
        vom Standard abweichen (im Referenzsystem
        'C:\\Program Files\\Hardware\\VR\\RaiPal').

        Im Integrationstest (WINMAINTENANCE_TEST_GAME_LAUNCHERS=1) wird nichts
        geliefert, damit der Wartungslauf Rai Pal nicht startet.

    .EXAMPLE
        Get-RaiPalInstallation

    .OUTPUTS
        PSCustomObject mit InstallPath, ExePath, Version, DataPath und
        LogPath oder $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    if ($env:WINMAINTENANCE_TEST_GAME_LAUNCHERS -eq '1') {
        return
    }

    $entry = Get-ItemProperty -Path @(
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    ) -ErrorAction SilentlyContinue |
        Where-Object {
            $null -ne $_.PSObject.Properties['DisplayName'] -and
            $_.DisplayName -eq 'Rai Pal'
        } |
        Select-Object -First 1

    $installPath = ''
    if ($null -ne $entry -and $null -ne $entry.PSObject.Properties['InstallLocation'] -and
        -not [string]::IsNullOrWhiteSpace([string]$entry.InstallLocation)) {
        $installPath = [string]$entry.InstallLocation
    }
    $installPath = $installPath.Trim().Trim([char]'"').Trim([char]"'").Replace('/', '\').TrimEnd('\')

    $candidates = @()
    if (-not [string]::IsNullOrWhiteSpace($installPath)) {
        $candidates += (Join-Path $installPath 'Rai-Pal.exe')
    }
    $candidates += 'C:\Program Files\Hardware\VR\RaiPal\Rai-Pal.exe'
    $candidates += (Join-Path $env:LOCALAPPDATA 'Programs\RaiPal\Rai-Pal.exe')

    $exePath = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($exePath)) { return }

    $installPath = Split-Path -Parent $exePath
    $version = ''
    try {
        $version = (Get-Item -LiteralPath $exePath).VersionInfo.ProductVersion
    }
    catch {
        $version = ''
    }
    if ([string]::IsNullOrWhiteSpace($version) -and $null -ne $entry -and
        $null -ne $entry.PSObject.Properties['DisplayVersion']) {
        $version = [string]$entry.DisplayVersion
    }

    $dataPath = Join-Path $env:APPDATA 'raicuparta\rai-pal\data'

    [pscustomobject]@{
        InstallPath = $installPath
        ExePath = $exePath
        Version = $version
        DataPath = $dataPath
        LogPath = Join-Path $dataPath 'logs\Rai Pal.log'
    }
}

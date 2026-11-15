function Get-EpicGamesLauncherInstallation {
    <#
    .SYNOPSIS
        Ermittelt die lokale Epic-Games-Launcher-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest den Deinstallationseintrag
        'Epic Games Launcher' und den Pfad der ausfuehrbaren Datei. Der
        Launcher kann an einem frei gewaehlten Ort liegen (im Referenzsystem
        unter 'D:\\SteamLibrary\\Epic Games').

        Im Integrationstest (WINMAINTENANCE_TEST_GAME_LAUNCHERS=1) wird nichts
        geliefert, damit der Wartungslauf keinen Launcher startet.

    .EXAMPLE
        Get-EpicGamesLauncherInstallation

    .OUTPUTS
        PSCustomObject mit InstallPath, LauncherPath, Version, ManifestPath
        oder $null.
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
            $_.DisplayName -eq 'Epic Games Launcher'
        } |
        Select-Object -First 1

    $installPath = ''
    if ($null -ne $entry -and $null -ne $entry.PSObject.Properties['InstallLocation'] -and
        -not [string]::IsNullOrWhiteSpace([string]$entry.InstallLocation)) {
        $installPath = [string]$entry.InstallLocation
    }
    $installPath = $installPath.Replace('/', '\').TrimEnd('\')

    $candidates = @()
    if (-not [string]::IsNullOrWhiteSpace($installPath)) {
        $candidates += (Join-Path $installPath 'Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe')
        $candidates += (Join-Path $installPath 'Portal\Binaries\Win64\EpicGamesLauncher.exe')
    }
    $candidates += (Join-Path ${env:ProgramFiles(x86)} 'Epic Games\Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe')
    $candidates += (Join-Path $env:ProgramFiles 'Epic Games\Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe')

    $launcherPath = $candidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($launcherPath)) { return }

    if ([string]::IsNullOrWhiteSpace($installPath)) {
        $installPath = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $launcherPath))))
    }

    $version = ''
    if ($null -ne $entry -and $null -ne $entry.PSObject.Properties['DisplayVersion']) {
        $version = [string]$entry.DisplayVersion
    }

    $launcherVersion = ''
    try {
        $launcherVersion = (Get-Item -LiteralPath $launcherPath).VersionInfo.ProductVersion
    }
    catch {
        $launcherVersion = ''
    }

    $manifestPath = Join-Path $env:ProgramData 'Epic\UnrealEngineLauncher\LauncherInstalled.dat'

    [pscustomobject]@{
        InstallPath = $installPath
        LauncherPath = $launcherPath
        Version = $version
        LauncherVersion = $launcherVersion
        ManifestPath = $manifestPath
    }
}

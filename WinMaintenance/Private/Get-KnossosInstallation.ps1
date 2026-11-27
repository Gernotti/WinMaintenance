function Get-KnossosInstallation {
    <#
    .SYNOPSIS
        Ermittelt die lokale Knossos.NET-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest den Deinstallationseintrag
        'Knossos.NET' und die ausfuehrbare Datei. Der Launcher kann an einem
        frei gewaehlten Ort liegen (im Referenzsystem unter
        'D:\SteamLibrary\Knossos_FreeSpace').

        Im Integrationstest (WINMAINTENANCE_TEST_GAME_LAUNCHERS=1) wird nichts
        geliefert, damit der Wartungslauf Knossos.NET nicht startet.

    .EXAMPLE
        Get-KnossosInstallation

    .OUTPUTS
        PSCustomObject mit InstallPath, ExePath, Version und LogPath oder $null.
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
            $_.DisplayName -eq 'Knossos.NET'
        } |
        Select-Object -First 1

    $installPath = ''
    if ($null -ne $entry -and $null -ne $entry.PSObject.Properties['InstallLocation'] -and
        -not [string]::IsNullOrWhiteSpace([string]$entry.InstallLocation)) {
        $installPath = [string]$entry.InstallLocation
    }

    $iconPath = ''
    if ($null -ne $entry -and $null -ne $entry.PSObject.Properties['DisplayIcon'] -and
        -not [string]::IsNullOrWhiteSpace([string]$entry.DisplayIcon)) {
        $iconPath = ([string]$entry.DisplayIcon).Split(',')[0]
        $iconPath = $iconPath.Trim().Trim([char]'"').Trim([char]"'")
    }
    if ([string]::IsNullOrWhiteSpace($installPath) -and -not [string]::IsNullOrWhiteSpace($iconPath)) {
        $installPath = Split-Path -Parent $iconPath
    }
    $installPath = $installPath.Replace('/', '\').TrimEnd('\')

    $candidates = @()
    if (-not [string]::IsNullOrWhiteSpace($installPath)) {
        $candidates += (Join-Path $installPath 'Knossos.NET.exe')
    }
    if (-not [string]::IsNullOrWhiteSpace($iconPath)) {
        $candidates += $iconPath
    }
    $candidates += 'D:\SteamLibrary\Knossos_FreeSpace\Knossos.NET.exe'
    $candidates += (Join-Path $env:ProgramFiles 'Knossos.NET\Knossos.NET.exe')
    $candidates += (Join-Path ${env:ProgramFiles(x86)} 'Knossos.NET\Knossos.NET.exe')
    $candidates += (Join-Path $env:LOCALAPPDATA 'Programs\Knossos.NET\Knossos.NET.exe')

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

    [pscustomobject]@{
        InstallPath = $installPath
        ExePath = $exePath
        Version = $version
        LogPath = (Join-Path $env:APPDATA 'KnossosNET\Knossos.log')
    }
}

# Namensvariante fuer Aufrufer, die den Produktnamen 'Knossos.NET' ausgeschrieben
# verwenden. Zeigt auf dieselbe Implementierung.
Set-Alias -Name 'Get-KnossosNetInstallation' -Value 'Get-KnossosInstallation' -Force

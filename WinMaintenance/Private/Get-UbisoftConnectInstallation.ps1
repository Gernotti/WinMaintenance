function Get-UbisoftConnectInstallation {
    <#
    .SYNOPSIS
        Ermittelt die lokale Ubisoft-Connect-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest den Deinstallationseintrag
        'Ubisoft Connect', den Installationsordner und die Einstellungsdatei
        '%LOCALAPPDATA%\\Ubisoft Game Launcher\\settings.yaml'. Zusaetzlich
        werden die bekannten Spielordner aus der Launcher-Registrierung
        gesammelt.

        Im Integrationstest (WINMAINTENANCE_TEST_GAME_LAUNCHERS=1) wird nichts
        geliefert, damit der Wartungslauf keinen Launcher startet.

    .PARAMETER LocalAppData
        Ordner fuer die Launcher-Einstellungen. Standard ist
        '%LOCALAPPDATA%'; der Test uebergibt einen eigenen Ordner, damit er
        keine prozessweite Umgebungsvariable aendern muss.

    .EXAMPLE
        Get-UbisoftConnectInstallation

    .OUTPUTS
        PSCustomObject mit InstallPath, LauncherPath, Version, SettingsPath,
        AutoPatchingEnabled und GameDirectories oder $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$LocalAppData = $env:LOCALAPPDATA
    )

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
            $_.DisplayName -match '^Ubisoft Connect$|^Ubisoft Game Launcher$'
        } |
        Select-Object -First 1

    $installPath = ''
    if ($null -ne $entry -and $null -ne $entry.PSObject.Properties['InstallLocation'] -and
        -not [string]::IsNullOrWhiteSpace([string]$entry.InstallLocation)) {
        $installPath = [string]$entry.InstallLocation
    }
    if ([string]::IsNullOrWhiteSpace($installPath)) {
        $defaultPath = Join-Path ${env:ProgramFiles(x86)} 'Ubisoft\Ubisoft Game Launcher'
        if (Test-Path -LiteralPath $defaultPath) { $installPath = $defaultPath }
    }

    $installPath = $installPath.Replace('/', '\').TrimEnd('\')
    if ([string]::IsNullOrWhiteSpace($installPath)) { return }

    $launcherPath = Join-Path $installPath 'UbisoftConnect.exe'
    if (-not (Test-Path -LiteralPath $launcherPath)) { return }

    $version = ''
    if ($null -ne $entry -and $null -ne $entry.PSObject.Properties['DisplayVersion']) {
        $version = [string]$entry.DisplayVersion
    }
    if ([string]::IsNullOrWhiteSpace($version)) {
        $version = (Get-Item -LiteralPath $launcherPath).VersionInfo.ProductVersion
    }

    $settingsPath = ''
    if (-not [string]::IsNullOrWhiteSpace($LocalAppData)) {
        $settingsPath = Join-Path $LocalAppData 'Ubisoft Game Launcher\settings.yaml'
    }
    $autoPatching = $null
    if (Test-Path -LiteralPath $settingsPath) {
        $settingsText = Get-Content -LiteralPath $settingsPath -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
        if ($null -ne $settingsText) {
            $match = [regex]::Match($settingsText,
                '(?ms)^autoPatching:\s*\r?\n(?:[ \t]+[^\r\n]*(?:\r?\n|$))*?[ \t]+enabled:\s*(true|false)')
            if ($match.Success) {
                $autoPatching = $match.Groups[1].Value -eq 'true'
            }
        }
    }

    $gameDirectories = @()
    foreach ($root in @(
            'HKLM:\SOFTWARE\WOW6432Node\Ubisoft\Launcher\Installs',
            'HKCU:\SOFTWARE\Ubisoft\Launcher\Installs')) {
        foreach ($install in @(Get-ChildItem -Path $root -ErrorAction SilentlyContinue)) {
            $properties = Get-ItemProperty -Path $install.PSPath -ErrorAction SilentlyContinue
            if ($null -ne $properties -and $null -ne $properties.PSObject.Properties['InstallDir']) {
                $directory = [string]$properties.InstallDir
                if (-not [string]::IsNullOrWhiteSpace($directory) -and (Test-Path -LiteralPath $directory)) {
                    $gameDirectories += $directory.Replace('/', '\').TrimEnd('\')
                }
            }
        }
    }

    $defaultGames = Join-Path $installPath 'games'
    if (Test-Path -LiteralPath $defaultGames) {
        foreach ($directory in @(Get-ChildItem -LiteralPath $defaultGames -Directory -ErrorAction SilentlyContinue)) {
            $gameDirectories += $directory.FullName
        }
    }

    $gameDirectories = @($gameDirectories | Select-Object -Unique)

    [pscustomobject]@{
        InstallPath = $installPath
        LauncherPath = $launcherPath
        Version = $version
        SettingsPath = $settingsPath
        AutoPatchingEnabled = $autoPatching
        GameDirectories = $gameDirectories
    }
}

function Get-MetaHorizonInstallation {
    <#
    .SYNOPSIS
        Ermittelt die lokale Meta-Horizon-Link-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest den Deinstallationseintrag
        'Meta Horizon Link' (frueher 'Oculus'), den Installationsordner und
        die enthaltenen Programme Setup.exe, Client.exe und OVRLibrarian.exe.
        Auf dem Referenzsystem liegt die Installation unter
        'C:\Program Files\Meta Horizon'.

        Im Integrationstest (WINMAINTENANCE_TEST_GAME_LAUNCHERS=1) wird
        nichts geliefert, damit der Wartungslauf Meta Horizon Link nicht
        startet oder aktualisiert.

    .PARAMETER LocalAppData
        Ordner fuer die Oculus-Protokolldateien. Standard ist
        '%LOCALAPPDATA%'.

    .EXAMPLE
        Get-MetaHorizonInstallation

    .OUTPUTS
        PSCustomObject mit InstallPath, SetupPath, ClientPath,
        LibrarianPath, Version, ClientVersion, LibraryPath, ManifestPath
        und LogPath oder $null.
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
            $displayName = if ($null -ne $_.PSObject.Properties['DisplayName']) { [string]$_.DisplayName } else { '' }
            $publisher = if ($null -ne $_.PSObject.Properties['Publisher']) { [string]$_.Publisher } else { '' }
            return ($displayName -match '^Meta Horizon Link$|^Oculus$' -or $publisher -match 'Facebook Technologies|Meta Platforms')
        } |
        Select-Object -First 1

    $installPath = ''
    if ($null -ne $entry -and $null -ne $entry.PSObject.Properties['InstallLocation'] -and
        -not [string]::IsNullOrWhiteSpace([string]$entry.InstallLocation)) {
        $installPath = ([string]$entry.InstallLocation).Trim().Trim([char]'"').Trim([char]"'")
    }
    if ([string]::IsNullOrWhiteSpace($installPath) -and -not [string]::IsNullOrWhiteSpace($env:ProgramFiles)) {
        $installPath = Join-Path $env:ProgramFiles 'Meta Horizon'
    }
    $installPath = $installPath.Replace('/', '\').TrimEnd('\')
    if ([string]::IsNullOrWhiteSpace($installPath)) { return }

    $setupPath = Join-Path $installPath 'Setup.exe'
    $clientPath = Join-Path $installPath 'Support\oculus-client\Client.exe'
    $librarianPath = Join-Path $installPath 'Support\oculus-librarian\OVRLibrarian.exe'
    if (-not (Test-Path -LiteralPath $clientPath -PathType Leaf) -and
        -not (Test-Path -LiteralPath $setupPath -PathType Leaf)) {
        return
    }

    $version = ''
    if ($null -ne $entry -and $null -ne $entry.PSObject.Properties['DisplayVersion']) {
        $version = [string]$entry.DisplayVersion
    }

    $clientVersion = ''
    $clientVersionPath = Join-Path $installPath 'Support\oculus-client\version'
    if (Test-Path -LiteralPath $clientVersionPath -PathType Leaf) {
        try {
            $clientVersion = (Get-Content -LiteralPath $clientVersionPath -Raw -ErrorAction Stop).Trim()
        }
        catch {
            $clientVersion = ''
        }
    }

    $libraryPath = Join-Path $installPath 'Software\Software'
    $manifestPath = Join-Path $installPath 'Software\Manifests'
    $logPath = ''
    if (-not [string]::IsNullOrWhiteSpace($LocalAppData)) {
        $logPath = Join-Path $LocalAppData 'Oculus\OVRLibrarian.log'
    }

    [pscustomobject]@{
        InstallPath = $installPath
        SetupPath = if (Test-Path -LiteralPath $setupPath -PathType Leaf) { $setupPath } else { '' }
        ClientPath = if (Test-Path -LiteralPath $clientPath -PathType Leaf) { $clientPath } else { '' }
        LibrarianPath = if (Test-Path -LiteralPath $librarianPath -PathType Leaf) { $librarianPath } else { '' }
        Version = $version
        ClientVersion = $clientVersion
        LibraryPath = $libraryPath
        ManifestPath = $manifestPath
        LogPath = $logPath
    }
}

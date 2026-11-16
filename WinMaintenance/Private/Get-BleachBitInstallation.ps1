function Get-BleachBitInstallation {
    <#
    .SYNOPSIS
        Ermittelt die BleachBit-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sucht in den ueblichen
        Installationsordnern und im Deinstallationszweig nach
        'bleachbit_console.exe' und liefert Pfad, Version und die
        benutzerspezifische 'winapp2.ini' unter
        '%APPDATA%\BleachBit\cleaners'.

    .PARAMETER Path
        Optionaler Installationsordner.

    .EXAMPLE
        Get-BleachBitInstallation

    .OUTPUTS
        PSCustomObject mit Path, ConsolePath, Version, Winapp2Path und
        Winapp2Exists; oder $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Path
    )

    if ($env:WINMAINTENANCE_TEST_BLEACHBIT -eq '1') { return $null }

    $candidates = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($Path)) {
        $candidates.Add($Path)
    }
    else {
        if ($env:ProgramFiles) {
            $candidates.Add((Join-Path $env:ProgramFiles 'BleachBit'))
            $candidates.Add((Join-Path $env:ProgramFiles 'Zubehoer\BleachBit'))
        }
        if (${env:ProgramFiles(x86)}) {
            $candidates.Add((Join-Path ${env:ProgramFiles(x86)} 'BleachBit'))
            $candidates.Add((Join-Path ${env:ProgramFiles(x86)} 'Zubehoer\BleachBit'))
        }
        if ($env:LOCALAPPDATA) {
            $candidates.Add((Join-Path $env:LOCALAPPDATA 'BleachBit'))
        }

        $uninstallRoots = @(
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
            'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
        )
        foreach ($root in $uninstallRoots) {
            if (-not (Test-Path -LiteralPath $root)) {
                continue
            }
            foreach ($entry in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
                try {
                    $properties = Get-ItemProperty -LiteralPath $entry.PSPath -ErrorAction Stop
                }
                catch {
                    continue
                }
                $displayName = $null
                if ($null -ne $properties.PSObject.Properties['DisplayName']) {
                    $displayName = [string]$properties.DisplayName
                }
                $installLocation = $null
                if ($null -ne $properties.PSObject.Properties['InstallLocation']) {
                    $installLocation = [string]$properties.InstallLocation
                }
                if ($displayName -like 'BleachBit*' -and -not [string]::IsNullOrWhiteSpace($installLocation)) {
                    $candidates.Add($installLocation)
                }
            }
        }
    }

    $installPath = $null
    $consolePath = $null
    foreach ($candidate in $candidates) {
        if ([string]::IsNullOrWhiteSpace($candidate)) {
            continue
        }
        $probe = Join-Path $candidate 'bleachbit_console.exe'
        if (Test-Path -LiteralPath $probe) {
            $installPath = (Resolve-Path -LiteralPath $candidate).Path
            $consolePath = $probe
            break
        }
    }

    if ($null -eq $installPath) {
        return $null
    }

    $version = $null
    try {
        $version = (Get-Item -LiteralPath $consolePath).VersionInfo.FileVersion
    }
    catch {
        $version = $null
    }

    $winapp2Path = $null
    if ($env:APPDATA) {
        $winapp2Path = Join-Path $env:APPDATA 'BleachBit\cleaners\winapp2.ini'
    }

    return [pscustomobject]@{
        Path = $installPath
        ConsolePath = $consolePath
        Version = $version
        Winapp2Path = $winapp2Path
        Winapp2Exists = ($null -ne $winapp2Path -and (Test-Path -LiteralPath $winapp2Path))
    }
}

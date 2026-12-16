function Get-OcctInstallation {
    <#
    .SYNOPSIS
        Ermittelt die lokale OCCT-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sucht die portable Datei
        'OCCT.exe' standardmaessig unter
        '%ProgramFiles%\Zubehoer\OCCT.exe'. Alternativ kann ein
        Installationsordner oder der vollstaendige Pfad zur EXE uebergeben
        werden. Liefert Installationsordner, EXE-Pfad, Konfigurationspfad und
        die Dateiversion (sofern die EXE eine traegt).

        Im Integrationstest (WINMAINTENANCE_TEST_OCCT=1) wird nichts
        geliefert, damit der Wartungslauf keine echte OCCT-Installation
        veraendert.

    .PARAMETER Path
        Optionaler Installationsordner oder Pfad zu 'OCCT.exe'.

    .EXAMPLE
        Get-OcctInstallation

    .OUTPUTS
        PSCustomObject mit Path, ExePath, ConfigPath, ConfigExists und Version
        oder $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Path
    )

    if ($env:WINMAINTENANCE_TEST_OCCT -eq '1') {
        return
    }

    $candidates = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($Path)) {
        $trimmed = $Path.Trim().Trim([char]'"').Trim([char]"'")
        if ($trimmed -match '(?i)\.exe$') {
            $candidates.Add($trimmed)
        }
        else {
            $candidates.Add((Join-Path $trimmed 'OCCT.exe'))
        }
    }
    elseif ($env:ProgramFiles) {
        $candidates.Add((Join-Path $env:ProgramFiles 'Zubehoer\OCCT.exe'))
    }

    $exePath = $null
    foreach ($candidate in $candidates) {
        if ([string]::IsNullOrWhiteSpace($candidate)) {
            continue
        }
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $exePath = (Resolve-Path -LiteralPath $candidate).Path
            break
        }
    }

    if ($null -eq $exePath) {
        return
    }

    $installPath = Split-Path -Path $exePath -Parent
    $configPath = Join-Path $installPath 'OCCT.config.json'
    $version = ''
    try {
        $versionInfo = (Get-Item -LiteralPath $exePath).VersionInfo
        foreach ($candidateVersion in @($versionInfo.FileVersion, $versionInfo.ProductVersion)) {
            if (-not [string]::IsNullOrWhiteSpace([string]$candidateVersion)) {
                $version = ([string]$candidateVersion).Trim()
                break
            }
        }
    }
    catch {
        $version = ''
    }

    [pscustomobject]@{
        Path = $installPath
        ExePath = $exePath
        ConfigPath = $configPath
        ConfigExists = (Test-Path -LiteralPath $configPath -PathType Leaf)
        Version = $version
    }
}

function Get-EpicStagedLauncherVersion {
    <#
    .SYNOPSIS
        Liest die Version eines vom Epic-Launcher bereitgestellten Updates.

    .DESCRIPTION
        Der Epic Games Launcher legt ein Selbstupdate unter
        'C:\ProgramData\Epic\EpicGamesLauncher\Data\Update\Install' ab, bevor
        es beim naechsten Start aktiv wird. Die Dateiversion der dortigen
        EpicGamesLauncher.exe zeigt die neue Build-Nummer. Je nach Layout
        liegt die Datei direkt im Install-Ordner (EGLv2) oder unter
        'Portal\Binaries\Win64' (aelteres Layout). Fehlen die Dateien oder
        sind die Versionen nicht lesbar, ist das Ergebnis leer.

    .PARAMETER StagedLauncherPath
        Optionaler abweichender Pfad (fuer Tests), aelteres Layout.

    .PARAMETER StagedLauncherDirectPath
        Optionaler abweichender Pfad (fuer Tests), neues Layout mit der EXE
        direkt im Install-Ordner.

    .EXAMPLE
        Get-EpicStagedLauncherVersion

    .OUTPUTS
        System.String - Produktversion der bereitgestellten Launcher-Datei
        oder ein leerer String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$StagedLauncherPath = (Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Update\Install\Portal\Binaries\Win64\EpicGamesLauncher.exe'),

        [string]$StagedLauncherDirectPath = (Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Update\Install\EpicGamesLauncher.exe')
    )

    $candidates = @()
    foreach ($candidate in @($StagedLauncherDirectPath, $StagedLauncherPath)) {
        if (-not [string]::IsNullOrWhiteSpace($candidate)) {
            $candidates += [string]$candidate
        }
    }

    $bestVersion = ''
    foreach ($candidate in $candidates) {
        if (-not (Test-Path -LiteralPath $candidate)) { continue }
        try {
            $item = Get-Item -LiteralPath $candidate -ErrorAction Stop
            $version = [string]$item.VersionInfo.ProductVersion
            if ([string]::IsNullOrWhiteSpace($version)) { continue }
            if ([string]::IsNullOrWhiteSpace($bestVersion) -or
                (Compare-ApplicationVersion -Left $version -Right $bestVersion) -gt 0) {
                $bestVersion = $version
            }
        }
        catch {
            Write-Verbose "Staged Epic-Launcher nicht lesbar: $($_.Exception.Message)"
        }
    }

    return $bestVersion
}

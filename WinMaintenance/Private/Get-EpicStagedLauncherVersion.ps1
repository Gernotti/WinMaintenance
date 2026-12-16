function Get-EpicStagedLauncherVersion {
    <#
    .SYNOPSIS
        Liest die Version eines vom Epic-Launcher bereitgestellten Updates.

    .DESCRIPTION
        Der Epic Games Launcher legt ein Selbstupdate unter
        'C:\ProgramData\Epic\EpicGamesLauncher\Data\Update\Install' ab, bevor
        es beim naechsten Start aktiv wird. Die Dateiversion der dortigen
        EpicGamesLauncher.exe zeigt die neue Build-Nummer. Fehlt die Datei
        oder ist die Version nicht lesbar, ist das Ergebnis leer.

    .PARAMETER StagedLauncherPath
        Optionaler abweichender Pfad (fuer Tests).

    .EXAMPLE
        Get-EpicStagedLauncherVersion

    .OUTPUTS
        System.String - Produktversion der bereitgestellten Launcher-Datei
        oder ein leerer String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$StagedLauncherPath = (Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Update\Install\Portal\Binaries\Win64\EpicGamesLauncher.exe')
    )

    if ([string]::IsNullOrWhiteSpace($StagedLauncherPath)) { return '' }
    try {
        $item = Get-Item -LiteralPath $StagedLauncherPath -ErrorAction Stop
        return [string]$item.VersionInfo.ProductVersion
    }
    catch {
        return ''
    }
}

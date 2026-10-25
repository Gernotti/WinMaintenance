function Update-CondaEnvironment {
    <#
    .SYNOPSIS
        Aktualisiert ein einzelnes Conda-Environment.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fuehrt
        'conda update --all -y -p <Pfad>' aus, schreibt die Ausgabe in die
        Tageslogdatei und liefert das Ergebnis zurueck. Ein Fehler wird nicht
        geworfen, damit der Aufrufer alle Environments versuchen kann.

    .PARAMETER CondaPath
        Vollstaendiger Pfad zur conda.exe bzw. conda.bat.

    .PARAMETER EnvironmentPath
        Pfad des zu aktualisierenden Environments.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .EXAMPLE
        Update-CondaEnvironment -CondaPath 'C:\ProgramData\anaconda3\Scripts\conda.exe' -EnvironmentPath 'C:\ProgramData\anaconda3\envs\WetterApp'

    .OUTPUTS
        PSCustomObject mit Name, Path, ExitCode und Success.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; die aufrufende Funktion prueft ShouldProcess.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CondaPath,

        [Parameter(Mandatory = $true)]
        [string]$EnvironmentPath,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $name = Split-Path -Path $EnvironmentPath -Leaf
    Write-MaintenanceLogSection -Name "Conda Environment: $name ($EnvironmentPath)" -LogPath $LogPath | Out-Null

    & $CondaPath update --all -y -p $EnvironmentPath *>&1 | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

    $exitCode = 0
    if (Test-Path -LiteralPath variable:LASTEXITCODE) {
        $exitCode = $LASTEXITCODE
    }

    if ($exitCode -ne 0) {
        "Conda-Environment '$name' fehlgeschlagen (Exit-Code $exitCode)." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
    }

    return [pscustomobject]@{
        Name = $name
        Path = $EnvironmentPath
        ExitCode = $exitCode
        Success = ($exitCode -eq 0)
    }
}

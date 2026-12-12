function Update-CondaEnvironment {
    <#
    .SYNOPSIS
        Aktualisiert ein einzelnes Conda-Environment.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fuehrt
        'conda update --all -y -p <Pfad>' aus, schreibt die Ausgabe in die
        Logdatei und liefert das Ergebnis zurueck. Ein Fehler wird nicht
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
    $progressName = "Conda: $name"
    $progressWatch = [System.Diagnostics.Stopwatch]::StartNew()
    Write-MaintenanceLogSection -Name $progressName -LogPath $LogPath | Out-Null

    $previousErrorAction = $ErrorActionPreference
    try {
        # Fehlerausgaben externer Werkzeuge kommen als ErrorRecord an.
        # Windows PowerShell 5.1 macht aus einer native stderr-Zeile bei
        # $ErrorActionPreference='Stop' eine abbrechende Ausnahme. Conda
        # schreibt auch Fortschritt und Wiederholungshinweise nach stderr
        # (z. B. urllib3-Retry bei einem Verbindungsabbruch); der Lauf wurde
        # dadurch vorzeitig beendet, obwohl conda weiter versucht haette.
        # Die Bewertung erfolgt deshalb ueber $LASTEXITCODE.
        $ErrorActionPreference = 'Continue'
        & $CondaPath update --all -y -p $EnvironmentPath *>&1 |
            ForEach-Object { ConvertTo-MaintenanceLogText -InputObject $_ } |
            Write-MaintenanceLogOutput -LogPath $LogPath -CollapseConsecutiveDuplicates | Out-Null
    }
    finally {
        $ErrorActionPreference = $previousErrorAction
    }

    $exitCode = 0
    if (Test-Path -LiteralPath variable:LASTEXITCODE) {
        $exitCode = $LASTEXITCODE
    }

    if ($exitCode -ne 0) {
        "Conda-Environment '$name' fehlgeschlagen (Exit-Code $exitCode)." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $progressName -Status 'gescheitert' -Reason "Exit-Code $exitCode." -ElapsedSeconds $progressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
    }
    else {
        Write-MaintenanceStepOutcome -Name $progressName -Status 'erledigt' -ElapsedSeconds $progressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
    }

    return [pscustomobject]@{
        Name = $name
        Path = $EnvironmentPath
        ExitCode = $exitCode
        Success = ($exitCode -eq 0)
    }
}

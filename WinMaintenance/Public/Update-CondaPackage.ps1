function Update-CondaPackage {
    <#
    .SYNOPSIS
        Aktualisiert Conda und optional alle eingerichteten Environments.

    .DESCRIPTION
        Aktualisiert zuerst das Conda-Paket selbst ('conda update conda -y')
        und danach alle registrierten Environments ausser 'base' mit
        'conda update --all -y -p <Pfad>'. Mit -SkipEnvironments bleibt es
        beim Update von Conda selbst. Die Ausgabe wird in die Logdatei
        'WinMaintenance_YYYY-MM-DD_HH-mm.log' im Benutzerprofil geschrieben.

        Alle Conda-Aktionen laufen im Benutzerkontext. Ist der Aufrufer
        erhoeht, wird der gesamte Ablauf in einem de-elevierten Kindprozess
        ausgefuehrt. Faellt ein Environment aus, werden die uebrigen weiterhin
        versucht; der Schritt schlaegt am Ende fehl.

        Fehlerausgaben von conda (auch Fortschritts- und Retry-Hinweise)
        werden protokolliert und beenden den Aufruf nicht; bewertet wird der
        Exit-Code. Unter Windows PowerShell 5.1 wuerde eine native
        stderr-Zeile bei $ErrorActionPreference='Stop' sonst als abbrechende
        Ausnahme wirken.

        Die Conda-Installation wird ueber CONDA_EXE, _CONDA_ROOT, den PATH
        und bekannte Anaconda-/Miniconda-Installationsorte ermittelt. Fehlt
        conda, wird der Schritt mit einer Warnung uebersprungen.

    .PARAMETER CondaRoot
        Optionaler Installationsordner von Conda, z. B.
        'C:\ProgramData\anaconda3'. Sinnvoll bei einem abweichenden
        Installationsort.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute De-Elevation im Kindprozess.

    .PARAMETER SkipEnvironments
        Aktualisiert nur Conda selbst und laesst die Environments aus.
        Entspricht der TUI-Unteroption 'Alle Environments vollstaendig
        aktualisieren' im ausgeschalteten Zustand.

    .EXAMPLE
        Update-CondaPackage

    .EXAMPLE
        Update-CondaPackage -CondaRoot 'C:\ProgramData\anaconda3'
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$CondaRoot,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipElevation,

        [switch]$SkipEnvironments
    )

    $condaPath = Resolve-CondaExecutable -CondaRoot $CondaRoot
    if (-not $condaPath) {
        $message = 'Conda nicht gefunden - Schritt uebersprungen. Installationsort ggf. mit -CondaRoot angeben.'
        Write-MaintenanceLogSection -Name 'Conda Update (Python)' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'Conda Update (Python)' -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 15 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    $shouldProcessTarget = if ($SkipEnvironments) {
        'conda update conda -y (Environments ueberspringen)'
    }
    else {
        'conda update conda -y und alle Environments ausser base aktualisieren'
    }
    if (-not $PSCmdlet.ShouldProcess('Conda', $shouldProcessTarget)) {
        Write-MaintenanceLogSection -Name 'Conda Update (Python)' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'Conda Update (Python)' -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    if (-not $SkipElevation -and (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        # Gesamten Ablauf im Benutzerkontext ausfuehren.
        $tempDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_Conda_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'conda-update.ps1'
        $childLog = Join-Path $tempDirectory 'child.log'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path

        $childParameters = @{
            SkipElevation = $true
            LogPath = $LogPath
        }
        if ($SkipEnvironments) {
            $childParameters.SkipEnvironments = $true
        }
        if ($CondaRoot) {
            $childParameters.CondaRoot = $CondaRoot
        }

        $childText = Get-MaintenanceChildScriptText -ManifestPath $moduleManifest -CommandName 'Update-CondaPackage' -Parameters $childParameters -LogPath $LogPath
        [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

        try {
            $exitCode = Invoke-UnelevatedScript -ScriptPath $childScript -LogFile $childLog -TimeoutMinutes 240
            if ($exitCode -ne 0) {
                throw (New-MaintenanceContextFailureException -FunctionName 'Conda-Update' -ExitCode $exitCode -ChildLog $childLog)
            }
        }
        finally {
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -StepId 15 -Name 'Conda Update (Python)'
        Write-MaintenanceLogSection -Name 'Conda Update (Python)' -LogPath $LogPath | Out-Null
        $condaProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
        Write-MaintenanceLogSection -Name 'conda update conda' -LogPath $LogPath | Out-Null

        $previousErrorAction = $ErrorActionPreference
        try {
            # Native stderr-Zeilen duerfen unter Windows PowerShell 5.1 bei
            # $ErrorActionPreference='Stop' nicht als Abbruch wirken; conda
            # schreibt Fortschritt und Retry-Hinweise nach stderr. Die
            # Bewertung erfolgt ueber $LASTEXITCODE.
            $ErrorActionPreference = 'Continue'
            & $condaPath update conda -y *>&1 |
                ForEach-Object { ConvertTo-MaintenanceLogText -InputObject $_ } |
                Write-MaintenanceLogOutput -LogPath $LogPath -CollapseConsecutiveDuplicates | Out-Null
        }
        finally {
            $ErrorActionPreference = $previousErrorAction
        }

        $condaExitCode = 0
        if (Test-Path -LiteralPath variable:LASTEXITCODE) {
            $condaExitCode = $LASTEXITCODE
        }
        if ($condaExitCode -ne 0) {
            throw (New-MaintenanceFailureException -Message "conda update conda -y ist mit Exit-Code $condaExitCode fehlgeschlagen." -Part @('Conda') -FailedPart @('Conda'))
        }
        Write-MaintenanceStepOutcome -Name 'conda update conda' -Status 'erledigt' -ElapsedSeconds $condaProgressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null

        if ($SkipEnvironments) {
            'Conda-Environments werden auf Wunsch nicht aktualisiert (Unteroption aus).' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            $environmentPaths = @(Get-CondaEnvironmentPath -CondaPath $condaPath)
            $environmentNames = @($environmentPaths | ForEach-Object { Split-Path -Path $_ -Leaf })
            $partNames = @('Conda') + $environmentNames
            if ($environmentPaths.Count -eq 0) {
                'Keine weiteren Conda-Environments vorhanden.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            else {
                $failedEnvironments = @()
                $abortParts = Test-MaintenanceAbortRequested
                foreach ($environmentPath in $environmentPaths) {
                    if ($abortParts) { break }
                    $result = Update-CondaEnvironment -CondaPath $condaPath -EnvironmentPath $environmentPath -LogPath $LogPath
                    if (-not $result.Success) {
                        $failedEnvironments += $result
                    }
                }

                if ($abortParts) {
                    'Conda: restliche Environments wegen Benutzerabbruch uebersprungen.' |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    Write-MaintenanceStepOutcome -Name 'Conda Update (Python)' -Status 'abgebrochen' -Reason 'Benutzerabbruch: restliche Environments uebersprungen.' -LogPath $LogPath
                    return
                }

                if ($failedEnvironments.Count -gt 0) {
                    $failedNames = @($failedEnvironments | ForEach-Object { $_.Name })
                    throw (New-MaintenanceFailureException -Message "Conda-Update fuer folgende Environments fehlgeschlagen: $($failedNames -join ', ')" -Part $partNames -FailedPart $failedNames)
                }
            }
        }

        Complete-MaintenanceStep -StepId 15 -Name 'Conda Update (Python)' -Stopwatch $stopwatch
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'Conda Update (Python)' -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Conda Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 15 -Kind Error) -Type Error
        throw
    }
}

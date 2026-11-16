function Update-BleachBitWinapp2 {
    <#
    .SYNOPSIS
        Aktualisiert die winapp2.ini von BleachBit.

    .DESCRIPTION
        Fuehrt 'bleachbit_console.exe --update-winapp2' aus und protokolliert
        Exit-Code, Dauer sowie Groesse und Stand der Datei vorher/nachher.
        BleachBit legt die Datei im Benutzerprofil unter
        '%APPDATA%\BleachBit\cleaners\winapp2.ini' ab; der Schritt laeuft
        deshalb im Benutzerkontext und wird bei erhoehtem Aufrufer de-eleviert.
        Ist BleachBit nicht installiert, wird der Schritt mit einer Warnung
        uebersprungen. Das Log nennt die vollstaendige Kommandozeilenausgabe.

    .PARAMETER Path
        Optionaler Installationsordner von BleachBit.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Tageslogdatei verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute De-Elevation im Kindprozess.

    .EXAMPLE
        Update-BleachBitWinapp2
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$Path,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipElevation
    )

    $stepName = 'BleachBit winapp2.ini'
    $installation = Get-BleachBitInstallation -Path $Path
    if ($null -eq $installation) {
        $message = 'BleachBit nicht gefunden - Schritt uebersprungen.'
        $skipStopwatch = Start-MaintenanceStep -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Complete-MaintenanceStep -Name $stepName -Stopwatch $skipStopwatch -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID 9761 -Type Warning
        Write-Warning $message
        return
    }

    if (-not $PSCmdlet.ShouldProcess('BleachBit', 'winapp2.ini ueber bleachbit_console.exe --update-winapp2 aktualisieren')) {
        $skipStopwatch = Start-MaintenanceStep -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Complete-MaintenanceStep -Name $stepName -Stopwatch $skipStopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    if (-not $SkipElevation -and (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        $tempDirectory = Join-Path $env:TEMP ('WinMaintenance_BleachBit_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'bleachbit-winapp2.ps1'
        $childLog = Join-Path $tempDirectory 'child.log'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path
        $escapedManifest = $moduleManifest.Replace("'", "''")
        $escapedLogPath = $LogPath.Replace("'", "''")

        $pathArgument = ''
        if ($Path) {
            $escapedPath = $Path.Replace("'", "''")
            $pathArgument = "-Path '$escapedPath'"
        }

        $childText = @"
Import-Module '$escapedManifest' -Force
Update-BleachBitWinapp2 -SkipElevation $pathArgument -LogPath '$escapedLogPath'
"@
        [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

        try {
            $exitCode = Invoke-UnelevatedScript -ScriptPath $childScript -LogFile $childLog -TimeoutMinutes 5
            if ($exitCode -ne 0) {
                $details = ''
                if (Test-Path -LiteralPath $childLog) {
                    $details = ((Get-Content -LiteralPath $childLog -Tail 20 -ErrorAction SilentlyContinue) -join [Environment]::NewLine)
                }
                throw "BleachBit-winapp2-Update im Benutzerkontext fehlgeschlagen (Exit-Code $exitCode). $details"
            }
        }
        finally {
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -Name $stepName
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

        $versionText = if ([string]::IsNullOrWhiteSpace($installation.Version)) { 'unbekannt' } else { $installation.Version }
        "BleachBit: $($installation.Path) (Version $versionText)" |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        $sizeBefore = $null
        $dateBefore = $null
        if ($installation.Winapp2Exists) {
            $before = Get-Item -LiteralPath $installation.Winapp2Path
            $sizeBefore = $before.Length
            $dateBefore = $before.LastWriteTime
        }

        $stdoutPath = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_bleachbit_' + [guid]::NewGuid().ToString('N') + '.out')
        $stderrPath = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_bleachbit_' + [guid]::NewGuid().ToString('N') + '.err')
        $exitCode = 0
        try {
            # Ausgabe ueber Dateien einsammeln: *>&1 macht aus stderr
            # NativeCommandError-Records, die sonst mit Kategorie und
            # Aufrufzeile im Tageslog landen.
            $process = Start-Process -FilePath $installation.ConsolePath -ArgumentList @('--update-winapp2') `
                -WindowStyle Hidden -Wait -PassThru `
                -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
            $exitCode = $process.ExitCode

            foreach ($file in @($stdoutPath, $stderrPath)) {
                if (Test-Path -LiteralPath $file) {
                    foreach ($line in @(Get-Content -LiteralPath $file -ErrorAction SilentlyContinue)) {
                        if (-not [string]::IsNullOrWhiteSpace($line)) {
                            $line | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                        }
                    }
                }
            }
        }
        finally {
            Remove-Item -LiteralPath $stdoutPath, $stderrPath -Force -ErrorAction SilentlyContinue
        }

        $sizeAfter = $null
        $dateAfter = $null
        if (Test-Path -LiteralPath $installation.Winapp2Path) {
            $after = Get-Item -LiteralPath $installation.Winapp2Path
            $sizeAfter = $after.Length
            $dateAfter = $after.LastWriteTime
        }

        if ($exitCode -ne 0) {
            throw "bleachbit_console.exe --update-winapp2 ist mit Exit-Code $exitCode fehlgeschlagen."
        }

        if ($null -eq $sizeAfter) {
            throw "winapp2.ini wurde nicht gefunden: $($installation.Winapp2Path)"
        }

        if ($sizeBefore -eq $sizeAfter -and $dateBefore -eq $dateAfter) {
            "winapp2.ini unveraendert ($sizeAfter Bytes, Stand $dateAfter)." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            $beforeText = if ($null -eq $sizeBefore) { 'nicht vorhanden' } else { "$sizeBefore Bytes, Stand $dateBefore" }
            "winapp2.ini aktualisiert: $beforeText -> $sizeAfter Bytes, Stand $dateAfter." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message "BleachBit winapp2.ini aktualisiert ($sizeAfter Bytes)." -EventID 9760 -Type Information
        }

        Complete-MaintenanceStep -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "BleachBit winapp2.ini Fehler: $($_.Exception.Message)" -EventID 9760 -Type Error
        throw
    }
}

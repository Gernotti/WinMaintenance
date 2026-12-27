function Invoke-ExternalCommandWithTimeout {
    <#
    .SYNOPSIS
        Fuehrt einen externen Befehl mit Zeitlimit aus.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fuehrt einen Befehl aus und bricht ihn
        nach dem angegebenen Zeitlimit ab. Bei Anwendungen (z. B. defrag.exe)
        laeuft der Befehl als eigener Prozess; nach dem Zeitlimit wird zuerst
        ein sanfter Abbruch versucht, dann die Karenzzeit abgewartet und
        anschliessend der Prozessbaum gewaltsam beendet. Ist der Befehl keine
        Anwendung (z. B. eine Funktion oder ein Test-Mock), wird er direkt
        aufgerufen; ein Zeitlimit ist dann nicht wirksam.

        Die Ausgabe wird in die Logdatei geschrieben. Watchdog-Ereignisse
        werden mit EventID 2002 (Warnung) und EventID 2003 (Fehler)
        protokolliert.

    .PARAMETER FilePath
        Name oder Pfad des Befehls (z. B. 'defrag').

    .PARAMETER ArgumentList
        Argumente fuer den Befehl. Sie werden vor dem Start einzeln gequotet,
        damit Pfade mit Leerzeichen (z. B. 'C:\Program Files (x86)\...') als
        ein Argument beim Werkzeug ankommen.

    .PARAMETER TimeoutMinutes
        Maximale Laufzeit in Minuten. 0 oder negativ: kein Zeitlimit.

    .PARAMETER GraceSeconds
        Karenzzeit nach dem sanften Abbruch in Sekunden (Standard 30).

    .PARAMETER StepName
        Anzeigename fuer die Watchdog-Ereignisse.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe die Logdatei des Moduls.

    .PARAMETER DirectOutput
        Startet die Anwendung ohne umgeleitete Standardausgabe in einem
        eigenen, versteckten Fenster. Noetig fuer Werkzeuge, die bei
        umgeleiteter Ausgabe haengen (gemessen bei Spybots SDScanCmd.exe:
        ohne Umleitung beendet es sich, mit Umleitung lief es ohne Ergebnis
        ueber 30 Minuten).

    .PARAMETER WorkingDirectory
        Arbeitsverzeichnis des Prozesses. Ohne Angabe das Benutzerprofil.

    .PARAMETER StandardOutputEncoding
        Optionale Codepage fuer die umgeleitete Standardausgabe und
        -fehlerausgabe des Prozesses. Ohne Angabe die Console.OutputEncoding
        des aufrufenden Prozesses.

    .OUTPUTS
        PSCustomObject mit Completed, TimedOut, Killed, ExitCode und
        ElapsedSeconds.

    .EXAMPLE
        Invoke-ExternalCommandWithTimeout -FilePath 'defrag' -ArgumentList @('C:', '/D', '/V') -TimeoutMinutes 15 -StepName 'Defragmentierung: C: (HDD)'
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [string[]]$ArgumentList = @(),

        [double]$TimeoutMinutes = 0,

        [int]$GraceSeconds = 30,

        [string]$StepName = '',

        [string]$LogPath = $script:MaintenanceLogFile,

        [string]$WorkingDirectory = $env:USERPROFILE,

        [System.Text.Encoding]$StandardOutputEncoding,

        [switch]$DirectOutput
    )

    $result = [pscustomobject]@{
        Completed = $false
        TimedOut = $false
        Killed = $false
        ExitCode = $null
        ElapsedSeconds = 0
    }

    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $resolved = Get-Command -Name $FilePath -ErrorAction SilentlyContinue | Select-Object -First 1

    # Keine Anwendung oder kein Zeitlimit: direkt aufrufen. Das erhaelt auch
    # Test-Mocks (Funktionen), die sich nicht als Prozess starten lassen.
    if ($null -eq $resolved -or $resolved.CommandType -ne 'Application' -or $TimeoutMinutes -le 0) {
        try {
            if ($null -ne $resolved -and $resolved.CommandType -eq 'Application') {
                $commandPath = $resolved.Source
            }
            else {
                $commandPath = $FilePath
            }
            Write-NativeCommandOutput -FilePath $commandPath -ArgumentList $ArgumentList -LogPath $LogPath
            $result.Completed = $true
        }
        finally {
            $stopwatch.Stop()
            $result.ElapsedSeconds = [math]::Round($stopwatch.Elapsed.TotalSeconds, 1)
        }
        return $result
    }

    # Anwendung mit Zeitlimit: als eigenen Prozess ausfuehren.
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $resolved.Source
    # Argumente einzeln quoten: 'Arguments' ist eine einzige Kommandozeile.
    # Ohne Quoting zerfaellt z. B. 'C:\Program Files (x86)\...' in mehrere
    # Argumente und das Werkzeug arbeitet auf dem falschen Pfad.
    $quotedArguments = @()
    foreach ($argument in $ArgumentList) {
        $quotedArguments += ConvertTo-ProcessArgumentString -Argument $argument
    }
    $startInfo.Arguments = ($quotedArguments -join ' ')
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.CreateNoWindow = $true
    $startInfo.WorkingDirectory = $WorkingDirectory
    if ($null -ne $StandardOutputEncoding) {
        $startInfo.StandardOutputEncoding = $StandardOutputEncoding
        $startInfo.StandardErrorEncoding = $StandardOutputEncoding
    }

    if ($DirectOutput) {
        # Eigenes (verstecktes) Konsolenfenster statt umgeleiteter Ausgabe.
        $startInfo.UseShellExecute = $true
        $startInfo.RedirectStandardOutput = $false
        $startInfo.RedirectStandardError = $false
        $startInfo.RedirectStandardInput = $false
        $startInfo.CreateNoWindow = $false
        $startInfo.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
        $applicationDirectory = Split-Path -Parent $resolved.Source
        if (-not [string]::IsNullOrWhiteSpace($applicationDirectory)) {
            # Relative Pfade (INI, Reports) gehoeren zum Programmverzeichnis.
            $startInfo.WorkingDirectory = $applicationDirectory
        }
    }

    $process = $null
    $outTask = $null
    $errTask = $null
    try {
        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $startInfo
        $null = $process.Start()
        if (-not $DirectOutput) {
            try { $process.StandardInput.Close() } catch { Write-Verbose "Standardeingabe nicht schliessbar: $($_.Exception.Message)" }

            $outTask = $process.StandardOutput.ReadToEndAsync()
            $errTask = $process.StandardError.ReadToEndAsync()
        }

        $timeoutMs = [int]([TimeSpan]::FromMinutes($TimeoutMinutes).TotalMilliseconds)
        $completed = $false
        while (-not $completed) {
            if ($process.WaitForExit(1000)) {
                $completed = $true
                break
            }

            # Fortschrittsbalken weiterbewegen (Zeitschaetzung).
            try { Write-MaintenanceProgress } catch { Write-Verbose "Fortschritt nicht aktualisierbar: $($_.Exception.Message)" }

            if (-not (Test-MaintenanceWatchdogDisabled) -and $stopwatch.Elapsed.TotalMilliseconds -ge $timeoutMs) {
                break
            }
        }

        if (-not $completed) {
            $result.TimedOut = $true
            $watchdogMessage = "Watchdog: '$StepName' ueberschreitet das Zeitlimit von $TimeoutMinutes Minuten. Versuche sanften Abbruch (Karenz $GraceSeconds Sekunden)..."
            Write-MaintenanceEvent -Message $watchdogMessage -EventID 2002 -Type Warning
            try { $null = $process.CloseMainWindow() } catch { Write-Verbose "CloseMainWindow nicht moeglich: $($_.Exception.Message)" }

            # Karenzzeit: der Prozess darf sich noch selbst beenden.
            $graceStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
            while (-not $process.HasExited -and $graceStopwatch.Elapsed.TotalSeconds -lt $GraceSeconds) {
                Start-Sleep -Milliseconds 500
                try { Write-MaintenanceProgress } catch { Write-Verbose "Fortschritt nicht aktualisierbar: $($_.Exception.Message)" }
            }
            $graceStopwatch.Stop()

            if (-not $process.HasExited) {
                $forceMessage = "Watchdog: Sanfter Abbruch fuer '$StepName' nach $GraceSeconds Sekunden fehlgeschlagen. Beende Prozessbaum gewaltsam."
                Write-MaintenanceEvent -Message $forceMessage -EventID 2003 -Type Error
                $result.Killed = $true
                try { & taskkill.exe /PID $process.Id /T /F *> $null } catch { Write-Verbose "taskkill fehlgeschlagen: $($_.Exception.Message)" }
                if (-not $process.HasExited) {
                    try { $process.Kill() } catch { Write-Verbose "Kill nicht moeglich: $($_.Exception.Message)" }
                }
                $null = $process.WaitForExit(10000)
            }
            else {
                $result.Completed = $true
                Write-MaintenanceEvent -Message "Watchdog: '$StepName' hat sich innerhalb der Karenzzeit selbst beendet." -EventID 2002 -Type Warning
            }
        }
        else {
            $result.Completed = $true
        }

        # Standardausgabe und -fehlerausgabe einsammeln und protokollieren.
        $capturedOut = ''
        $capturedErr = ''
        try { if ($null -ne $outTask) { $capturedOut = $outTask.GetAwaiter().GetResult() } } catch { Write-Verbose "Standardausgabe nicht lesbar: $($_.Exception.Message)" }
        try { if ($null -ne $errTask) { $capturedErr = $errTask.GetAwaiter().GetResult() } } catch { Write-Verbose "Standardfehlerausgabe nicht lesbar: $($_.Exception.Message)" }

        if (-not [string]::IsNullOrWhiteSpace($capturedOut)) {
            $capturedOut | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        if (-not [string]::IsNullOrWhiteSpace($capturedErr)) {
            $capturedErr | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if ($process.HasExited) {
            try { $result.ExitCode = $process.ExitCode } catch { Write-Verbose "ExitCode nicht lesbar: $($_.Exception.Message)" }
        }
    }
    finally {
        $stopwatch.Stop()
        $result.ElapsedSeconds = [math]::Round($stopwatch.Elapsed.TotalSeconds, 1)
        if ($null -ne $process) { $process.Dispose() }
    }

    return $result
}

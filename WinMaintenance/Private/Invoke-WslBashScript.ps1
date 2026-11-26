function Invoke-WslBashScript {
    <#
    .SYNOPSIS
        Fuehrt ein Bash-Skript in einer WSL-Distribution aus.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Schreibt den Skripttext als Datei mit
        LF-Zeilenenden in ein temporaeres Verzeichnis, ruft sie ueber
        'wsl.exe -d <Distribution> -- bash <Pfad>' auf und liefert Ausgabe,
        Fehlerausgabe und Exit-Code zurueck.

        Ueber -StandardInput kann eine Zeile an die Standardeingabe des
        Skripts uebergeben werden (z. B. das sudo-Passwort). Der Wert wird
        nicht protokolliert. Die Ausgabe wird als UTF-8 dekodiert.

    .PARAMETER Distribution
        Name der WSL-Distribution, z. B. 'Ubuntu'.

    .PARAMETER ScriptText
        Inhalt des auszufuehrenden Bash-Skripts.

    .PARAMETER StandardInput
        Optionaler Text, der als erste Zeile an die Standardeingabe uebergeben
        wird.

    .PARAMETER TimeoutMinutes
        Maximale Laufzeit in Minuten (Standard 90).

    .EXAMPLE
        Invoke-WslBashScript -Distribution 'Ubuntu' -ScriptText $skript -StandardInput $passwort

    .OUTPUTS
        PSCustomObject mit ExitCode, Output und ErrorOutput.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Distribution,

        [Parameter(Mandatory = $true)]
        [string]$ScriptText,

        [string]$StandardInput,

        [int]$TimeoutMinutes = 90
    )

    $wslCommand = Get-Command -Name 'wsl.exe' -ErrorAction SilentlyContinue
    if (-not $wslCommand) {
        throw 'wsl.exe wurde nicht gefunden.'
    }

    $tempDirectory = Join-Path $env:TEMP ('WinMaintenance_Wsl_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
    $scriptPath = Join-Path $tempDirectory 'update.sh'

    try {
        $normalizedText = $ScriptText.Replace("`r`n", "`n")
        [IO.File]::WriteAllText($scriptPath, $normalizedText, (New-Object Text.UTF8Encoding($false)))

        # Windows-Pfad in einen WSL-Pfad umwandeln (C:\Temp\x.sh -> /mnt/c/Temp/x.sh).
        if ($scriptPath.Length -lt 3 -or $scriptPath.Substring(1, 1) -ne ':') {
            throw "Das temporaere Verzeichnis '$tempDirectory' liegt nicht auf einem Laufwerkspfad."
        }
        $wslScriptPath = '/mnt/' + $scriptPath.Substring(0, 1).ToLowerInvariant() + $scriptPath.Substring(2).Replace('\', '/')

        $startInfo = New-Object Diagnostics.ProcessStartInfo
        $startInfo.FileName = $wslCommand.Source

        # WSL behandelt Anfuehrungszeichen beim Distributionsnamen woertlich;
        # einfache Namen daher ohne Quotes uebergeben.
        if ($Distribution -match '^[A-Za-z0-9._-]+$') {
            $distributionArgument = $Distribution
        }
        else {
            $distributionArgument = '"' + $Distribution + '"'
        }

        $startInfo.Arguments = "-d $distributionArgument -- bash `"$wslScriptPath`""
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardInput = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
        $startInfo.StandardErrorEncoding = [Text.Encoding]::UTF8
        $startInfo.EnvironmentVariables['WSL_UTF8'] = '1'

        $process = [Diagnostics.Process]::Start($startInfo)
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()

        if ($PSBoundParameters.ContainsKey('StandardInput') -and -not [string]::IsNullOrEmpty($StandardInput)) {
            $process.StandardInput.Write($StandardInput)
            $process.StandardInput.Write("`n")
        }
        $process.StandardInput.Close()

        $timeoutMs = [int]([TimeSpan]::FromMinutes($TimeoutMinutes).TotalMilliseconds)
        $waitStopwatch = [Diagnostics.Stopwatch]::StartNew()
        $exited = $false
        while (-not $exited) {
            if ($process.WaitForExit(1000)) {
                $exited = $true
                break
            }
            # Watchdog-freier Modus: weiter warten, die Zeitmessung laeuft
            # aber weiter. Wird der Watchdog per 't' wieder aktiviert, greift
            # das Limit beim naechsten Durchlauf.
            if (-not (Test-MaintenanceWatchdogDisabled) -and
                $waitStopwatch.Elapsed.TotalMilliseconds -ge $timeoutMs) {
                break
            }
        }
        $waitStopwatch.Stop()

        if (-not $exited) {
            try {
                $process.Kill()
            }
            catch {
                Write-Verbose "WSL-Prozess konnte nicht beendet werden: $($_.Exception.Message)"
            }
            throw "Zeitueberschreitung: Das WSL-Skript lief laenger als $TimeoutMinutes Minuten."
        }

        return [pscustomobject]@{
            ExitCode = $process.ExitCode
            Output = $stdoutTask.Result
            ErrorOutput = $stderrTask.Result
        }
    }
    finally {
        Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
}

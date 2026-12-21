function Invoke-RemoteLinuxSshProcess {
    <#
    .SYNOPSIS
        Fuehrt ein externes SSH-Kommando mit Zeitlimit aus.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ruft 'ssh.exe' mit den festen
        nichtinteraktiven Optionen auf und liefert Exit-Code, Ausgabe,
        Fehlerausgabe und Zeitueberschreitung zurueck. Die Standardeingabe
        kann fuer das sudo-Passwort und das Remote-Skript genutzt werden;
        beides erscheint nie in der Kommandozeile. Der Aufruf wird nach
        Ablauf des Zeitlimits samt Prozessbaum beendet. Bei deaktiviertem
        Watchdog gilt kein Zeitlimit (wie bei den uebrigen Wartungsschritten).

    .PARAMETER SshAlias
        Alias aus '~/.ssh/config', z. B. 'pi3' oder 'docker'.

    .PARAMETER RemoteCommand
        Auf dem Ziel auszufuehrender Befehl. Wird als ein Argument an
        ssh.exe uebergeben.

    .PARAMETER StandardInput
        Optionaler Text fuer die Standardeingabe (z. B. Passwortzeile und
        Skripttext). Wird nie protokolliert.

    .PARAMETER TimeoutSeconds
        Maximale Laufzeit in Sekunden. 0 oder negativ: kein Zeitlimit
        (zusaetzlich zum deaktivierten Watchdog).

    .EXAMPLE
        Invoke-RemoteLinuxSshProcess -SshAlias 'pi3' -RemoteCommand 'true' -TimeoutSeconds 30

    .OUTPUTS
        PSCustomObject mit Started, ExitCode, Output, ErrorOutput, TimedOut,
        ElapsedSeconds.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SshAlias,

        [Parameter(Mandatory = $true)]
        [string]$RemoteCommand,

        [AllowEmptyString()]
        [string]$StandardInput = '',

        [double]$TimeoutSeconds = 60
    )

    $result = [pscustomobject]@{
        Started = $false
        ExitCode = 127
        Output = ''
        ErrorOutput = ''
        TimedOut = $false
        ElapsedSeconds = 0
    }

    $sshCommand = Get-Command -Name 'ssh.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $sshCommand) {
        $result.ErrorOutput = 'ssh.exe wurde nicht gefunden.'
        return $result
    }

    $argumentList = @(
        '-T',
        '-o', 'BatchMode=yes',
        '-o', 'ConnectTimeout=8',
        '-o', 'ServerAliveInterval=15',
        '-o', 'ServerAliveCountMax=3',
        '-o', 'StrictHostKeyChecking=accept-new',
        '-o', 'LogLevel=ERROR',
        $SshAlias,
        $RemoteCommand
    )

    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $sshCommand.Source
    $quotedArguments = @()
    foreach ($argument in $argumentList) {
        $quotedArguments += ConvertTo-ProcessArgumentString -Argument $argument
    }
    $startInfo.Arguments = ($quotedArguments -join ' ')
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
    $startInfo.StandardErrorEncoding = [Text.Encoding]::UTF8

    $process = $null
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $process = [System.Diagnostics.Process]::Start($startInfo)
        if ($null -eq $process) {
            $result.ErrorOutput = 'ssh.exe konnte nicht gestartet werden.'
            return $result
        }
        $result.Started = $true

        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()

        if ($PSBoundParameters.ContainsKey('StandardInput') -and -not [string]::IsNullOrEmpty($StandardInput)) {
            $process.StandardInput.Write($StandardInput)
        }
        $process.StandardInput.Close()

        $exited = $false
        $timeoutMs = if ($TimeoutSeconds -gt 0) { [int]([TimeSpan]::FromSeconds($TimeoutSeconds).TotalMilliseconds) } else { 0 }
        while (-not $exited) {
            if ($process.WaitForExit(250)) {
                $exited = $true
                break
            }
            if ($timeoutMs -gt 0 -and
                -not (Test-MaintenanceWatchdogDisabled) -and
                $stopwatch.Elapsed.TotalMilliseconds -ge $timeoutMs) {
                break
            }
        }

        if (-not $exited) {
            $result.TimedOut = $true
            try {
                & taskkill.exe /PID $process.Id /T /F *> $null
            }
            catch {
                Write-Verbose "taskkill fuer ssh.exe fehlgeschlagen: $($_.Exception.Message)"
            }
            try {
                if (-not $process.HasExited) { $process.Kill() }
            }
            catch {
                Write-Verbose "ssh.exe konnte nicht beendet werden: $($_.Exception.Message)"
            }
        }

        try {
            $result.ExitCode = [int]$process.ExitCode
        }
        catch {
            $result.ExitCode = -1
        }
        try { $result.Output = [string]$stdoutTask.GetAwaiter().GetResult() } catch { $result.Output = '' }
        try { $result.ErrorOutput = [string]$stderrTask.GetAwaiter().GetResult() } catch { $result.ErrorOutput = '' }
    }
    catch {
        $result.ErrorOutput = $_.Exception.Message
        if (-not $result.Started) { $result.ExitCode = 127 }
    }
    finally {
        $stopwatch.Stop()
        $result.ElapsedSeconds = [math]::Round($stopwatch.Elapsed.TotalSeconds, 1)
        if ($null -ne $process) {
            $process.Dispose()
        }
    }

    return $result
}

function Invoke-StoreCliCommand {
    <#
    .SYNOPSIS
        Fuehrt die Store-CLI mit umgeleiteten Ein-/Ausgaben und Zeitlimit aus.

    .DESCRIPTION
        Startet eine externe Anwendung. Liest beide Ausgabekanaele parallel als
        UTF-8 und schliesst die Standardeingabe nach einer optionalen Bestaetigung
        mit 'y'. Bei Zeitueberschreitung wird der Prozessbaum beendet.
        Testfunktionen/Mocks werden direkt ohne wirksames Zeitlimit aufgerufen.
        Protokollierung und Auswertung des Exit-Codes erfolgen beim Aufrufer.

    .PARAMETER FilePath
        Name oder Pfad der auszufuehrenden Anwendung.

    .PARAMETER ArgumentList
        Einzelne Argumente. Eingebettete doppelte Anfuehrungszeichen sind unzulaessig.

    .PARAMETER Apply
        Sendet vor dem Schliessen der Standardeingabe eine Zeile mit 'y'.

    .PARAMETER TimeoutSeconds
        Maximale Laufzeit in Sekunden (1 bis 600, Standard 120).

    .EXAMPLE
        Invoke-StoreCliCommand -FilePath 'store.exe' -ArgumentList @('updates', '--apply') -Apply
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$FilePath,

        [string[]]$ArgumentList = @(),

        [switch]$Apply,

        [ValidateRange(1, 181000)]
        [int]$TimeoutSeconds = 120
    )

    $command = Get-Command -Name $FilePath -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $command) {
        throw "Store-CLI konnte nicht gestartet werden: Anwendung '$FilePath' nicht gefunden."
    }

    # Test-Stubs im aktuellen Prozess erhalten; fuer sie gilt kein Zeitlimit.
    if ($command.CommandType -ne 'Application') {
        $global:LASTEXITCODE = 0
        $captured = @(& $FilePath @ArgumentList *>&1)
        $exitCode = [int]$global:LASTEXITCODE
        return [pscustomobject]@{
            ExitCode = $exitCode
            Output = [string](($captured | ForEach-Object { [string]$_ }) -join [Environment]::NewLine)
        }
    }

    # Jedes Argument einzeln zitieren; abschliessende Backslashes vor dem
    # Schlusszeichen verdoppeln (Windows-Argumentregeln). Keine Shell verwenden.
    $quotedArguments = foreach ($argument in $ArgumentList) {
        if ($argument -match '["\x00\r\n]') {
            throw 'Store-CLI-Argumente duerfen keine doppelten Anfuehrungszeichen, Nullzeichen oder Zeilenumbrueche enthalten.'
        }
        '"' + ([regex]::Replace([string]$argument, '(\\+)$', '$1$1')) + '"'
    }

    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $command.Source
    $startInfo.Arguments = $quotedArguments -join ' '
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $startInfo.StandardErrorEncoding = New-Object System.Text.UTF8Encoding($false)

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $startInfo
    try {
        try {
            if (-not $process.Start()) {
                throw 'Der Prozessstart wurde nicht bestaetigt.'
            }
        }
        catch {
            throw "Store-CLI '$FilePath' konnte nicht gestartet werden: $($_.Exception.Message)"
        }

        # Beide Pipes sofort asynchron leeren, damit volle Puffer nicht blockieren.
        $outTask = $process.StandardOutput.ReadToEndAsync()
        $errTask = $process.StandardError.ReadToEndAsync()
        try {
            if ($Apply) {
                $process.StandardInput.WriteLine('y')
            }
        }
        catch [System.IO.IOException] {
            # Ein bereits beendetes Programm darf die Eingabe vorzeitig schliessen.
            Write-Verbose "Store-CLI hat die Standardeingabe bereits geschlossen: $($_.Exception.Message)"
        }
        finally {
            $process.StandardInput.Close()
        }

        $timeoutMs = $TimeoutSeconds * 1000
        $waitStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $exited = $false
        while (-not $exited) {
            if ($process.WaitForExit(1000)) {
                $exited = $true
                break
            }
            # Watchdog-freier Modus: Der Prozess darf beliebig lange laufen;
            # die Zeitmessung bleibt aktiv und greift nach einem erneuten 't'.
            if (-not (Test-MaintenanceWatchdogDisabled) -and $waitStopwatch.Elapsed.TotalMilliseconds -ge $timeoutMs) {
                break
            }
        }
        $waitStopwatch.Stop()

        if (-not $exited) {
            $killer = $null
            try {
                $taskkill = Get-Command -Name 'taskkill.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($null -ne $taskkill) {
                    $killInfo = New-Object System.Diagnostics.ProcessStartInfo
                    $killInfo.FileName = $taskkill.Source
                    $killInfo.Arguments = '/PID {0} /T /F' -f $process.Id
                    $killInfo.UseShellExecute = $false
                    $killInfo.CreateNoWindow = $true
                    $killInfo.RedirectStandardOutput = $true
                    $killInfo.RedirectStandardError = $true
                    $killer = [System.Diagnostics.Process]::Start($killInfo)
                    if (-not $killer.WaitForExit(3000)) {
                        $killer.Kill()
                    }
                }
            }
            catch {
                Write-Verbose "Store-CLI-Prozessbaum konnte nicht beendet werden: $($_.Exception.Message)"
            }
            finally {
                if ($null -ne $killer) { $killer.Dispose() }
                if (-not $process.HasExited) {
                    try { $process.Kill() }
                    catch { Write-Verbose "Store-CLI-Prozess konnte nicht beendet werden: $($_.Exception.Message)" }
                }
                $null = $process.WaitForExit(2000)
            }
            throw "Store-CLI '$FilePath' hat das Zeitlimit von $TimeoutSeconds Sekunden ueberschritten."
        }

        # Auch nach Prozessende koennen Kindprozesse noch Pipe-Handles halten.
        # Deshalb niemals unbegrenzt auf ReadToEndAsync/GetResult warten.
        $tasks = [System.Threading.Tasks.Task[]]@($outTask, $errTask)
        if (-not [System.Threading.Tasks.Task]::WaitAll($tasks, 2000)) {
            throw "Store-CLI '$FilePath': Ausgabe konnte nicht innerhalb des Zeitlimits gelesen werden."
        }

        [pscustomobject]@{
            ExitCode = [int]$process.ExitCode
            Output = [string]($outTask.Result + $errTask.Result)
        }
    }
    finally {
        $process.Dispose()
    }
}

function Invoke-ElevatedCommand {
    <#
    .SYNOPSIS
        Fuehrt einen Befehl in einem erhoehten Prozess aus.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Startet einen Wrapper ueber
        'Start-Process -Verb RunAs' (UAC-Bestaetigung), wartet auf dessen
        Ende und liefert den Exit-Code zurueck. Die Ausgabe des Befehls wird
        an die angegebene Logdatei angehaengt. Bricht der Benutzer die
        UAC-Abfrage ab, wird ein aussagekraeftiger Fehler geworfen.

        Der erhoehte Kindprozess laeuft ohne Fenster: Gestartet wird ueber
        'conhost.exe --headless' (siehe Get-HeadlessConsoleAction), weil
        '-WindowStyle Hidden' bei Windows Terminal als Standardterminal
        trotzdem ein leeres Terminalfenster zeigt. Den Exit-Code liefert die
        Markerdatei des Wrappers, da conhost seinen eigenen zurueckgibt. Fehlt
        die Markerdatei, bricht die Funktion ab, statt den conhost-Exit-Code 0
        als Erfolg zu werten.

    .PARAMETER FilePath
        Vollstaendiger Pfad der auszufuehrenden Datei.

    .PARAMETER ArgumentList
        Argumente fuer die auszufuehrende Datei.

    .PARAMETER LogFile
        Zieldatei fuer die Ausgabe des Befehls.

    .PARAMETER WorkingDirectory
        Arbeitsverzeichnis des erhoehten Prozesses.

    .EXAMPLE
        Invoke-ElevatedCommand -FilePath 'C:\ProgramData\chocolatey\bin\choco.exe' -ArgumentList @('upgrade', 'all', '-y') -LogFile "$env:USERPROFILE\WinMaintenance_2026-10-25.log"

    .OUTPUTS
        Int32. Exit-Code des ausgefuhrten Befehls.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [string[]]$ArgumentList = @(),

        [Parameter(Mandatory = $true)]
        [string]$LogFile,

        [string]$WorkingDirectory = $env:USERPROFILE
    )

    $parentProcessId = $PID
    $mainProcessIdText = [string]$env:WINMAINTENANCE_MAIN_PID
    $parsedMainProcessId = 0
    if (-not [string]::IsNullOrWhiteSpace($mainProcessIdText) -and
        [int]::TryParse($mainProcessIdText, [ref]$parsedMainProcessId) -and
        $parsedMainProcessId -gt 0) {
        $parentProcessId = $parsedMainProcessId
    }

    # PSModulePath und das Secrets-Verzeichnis gehen ausdruecklich mit: Der
    # erhoehte Prozess soll dieselbe Engine und dieselbe Ablage verwenden.
    $wrapperEnvironment = @{}
    foreach ($environmentName in @('PSModulePath', 'WINMAINTENANCE_SECRETS_DIR', 'WINMAINTENANCE_TEMP_ROOT')) {
        $environmentValue = [Environment]::GetEnvironmentVariable($environmentName)
        if (-not [string]::IsNullOrWhiteSpace($environmentValue)) {
            $wrapperEnvironment[$environmentName] = $environmentValue
        }
    }
    $context = New-ContextCommandWrapper -FilePath $FilePath -ArgumentList $ArgumentList -WorkingDirectory $WorkingDirectory -ParentProcessId $parentProcessId -EnvironmentVariables $wrapperEnvironment
    $powerShellPath = (Get-CurrentPowerShellExecutable).Path
    $action = Get-HeadlessConsoleAction -PowerShellPath $powerShellPath -WrapperPath $context.WrapperPath

    $wrapperHandle = $null
    try {
        # Inhaltsbindung: Die Wrapperdatei wird vor dem erhoehten Start zum
        # Lesen geoeffnet und bleibt bis zum Ende gesperrt. Ein mittleres
        # Token desselben Benutzers kann sie damit nicht mehr ersetzen.
        $wrapperHandle = [IO.File]::Open($context.WrapperPath, 'Open', 'Read', [IO.FileShare]::Read)

        Start-Process -FilePath $action.Path `
            -ArgumentList $action.Arguments `
            -Verb RunAs -Wait

        # Ohne Markerdatei hat der Wrapper keinen Exit-Code hinterlassen; der
        # Prozess ist vermutlich frueh gestorben. conhost liefert immer 0 und
        # darf deshalb nicht als Erfolg gelten.
        if (-not (Test-Path -LiteralPath $context.ExitCodePath)) {
            throw "Der erhoehte Schritt hat keinen Exit-Code hinterlassen (Markerdatei fehlt): $FilePath"
        }
        $exitCode = [int]((Get-Content -LiteralPath $context.ExitCodePath -Raw).Trim())

        if (Test-Path -LiteralPath $context.LogPath) {
            $stagingContent = [IO.File]::ReadAllText($context.LogPath)
            [IO.File]::AppendAllText($LogFile, $stagingContent, (New-Object Text.UTF8Encoding($true)))
        }
        if (Test-Path -LiteralPath $context.ErrorLogPath) {
            $stagingError = [IO.File]::ReadAllText($context.ErrorLogPath)
            [IO.File]::AppendAllText($LogFile, $stagingError, (New-Object Text.UTF8Encoding($true)))
        }

        return $exitCode
    }
    catch [System.ComponentModel.Win32Exception] {
        throw "Erhoehung wurde abgebrochen oder ist fehlgeschlagen: $($_.Exception.Message)"
    }
    finally {
        if ($null -ne $wrapperHandle) {
            $wrapperHandle.Dispose()
        }
        Remove-Item -LiteralPath $context.Directory -Recurse -Force -ErrorAction SilentlyContinue
    }
}

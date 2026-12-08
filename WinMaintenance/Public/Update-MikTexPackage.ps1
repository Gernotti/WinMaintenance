function Update-MikTexPackage {
    <#
    .SYNOPSIS
        Aktualisiert die MiKTeX-/LaTeX-Paketdatenbank und die Pakete.

    .DESCRIPTION
        Fuehrt fuer die gefundene MiKTeX-Installation drei Schritte aus:

        1. 'miktex packages update-package-database'
        2. 'miktex packages update'
        3. 'miktex fndb refresh'

        Ist MiKTeX als Shared-Setup installiert, wird zusaetzlich '--admin'
        verwendet. Bei einer Benutzerinstallation unter '%LOCALAPPDATA%'
        entfaellt '--admin', weil MiKTeX es dort mit
        'option --admin only makes sense for a shared MiKTeX setup' ablehnt.
        Die Erkennung uebernimmt 'Test-MikTexSharedSetup'.

        Die Option '--admin' erfordert Administratorrechte. Laeuft der Aufrufer
        nicht erhoeht, wird der gesamte Ablauf ueber 'Invoke-ElevatedCommand' in
        einem erhoehten Prozess ausgefuehrt (UAC-Bestaetigung erforderlich).
        Fehlt MiKTeX auf dem System, wird der Schritt mit einer Warnung
        uebersprungen (Warnung des Schritts 8).

        Die Ausgabe wird in die Logdatei 'WinMaintenance_YYYY-MM-DD_HH-mm.log'
        geschrieben. Der Watchdog (maximale Laufzeit) wird vom aufrufenden
        Wartungsskript ueber 'Invoke-MaintenanceStep -WatchdogMinutes' gesetzt.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute Erhoehung im Kindprozess.

    .EXAMPLE
        Update-MikTexPackage

    .EXAMPLE
        Update-MikTexPackage -WhatIf

    .NOTES
        Fehler beim Ausfuehren der Befehle werden mit der Fehler-EventID des Schritts 8 protokolliert.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipElevation
    )

    $mikTexCommand = Get-MikTexCommand
    if (-not $mikTexCommand) {
        $message = 'MiKTeX (miktex) nicht gefunden - Schritt uebersprungen.'
        Write-MaintenanceLogSection -Name 'MiKTeX/LaTeX Update' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'MiKTeX/LaTeX Update' -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 8 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    $useAdmin = Test-MikTexSharedSetup -MikTexCommand $mikTexCommand
    $commandPrefix = @()
    if ($useAdmin) {
        $commandPrefix = @('--admin')
    }
    $commandDefinitions = @(
        @{ Name = 'Paketdatenbank'; Bit = 1; Arguments = @('packages', 'update-package-database') }
        @{ Name = 'Paket-Update'; Bit = 2; Arguments = @('packages', 'update') }
        @{ Name = 'FNDB'; Bit = 4; Arguments = @('fndb', 'refresh') }
    )
    $commands = New-Object System.Collections.Generic.List[object]
    foreach ($definition in $commandDefinitions) {
        $commands.Add([string[]](@($commandPrefix) + @($definition.Arguments)))
    }
    $commands = $commands.ToArray()
    $partNames = @($commandDefinitions | ForEach-Object { $_.Name })
    $commandLabels = @{}
    for ($index = 0; $index -lt $commandDefinitions.Count; $index++) {
        $commandLabels[($commands[$index] -join ' ')] = $commandDefinitions[$index].Name
    }

    if (-not $PSCmdlet.ShouldProcess('MiKTeX/LaTeX-Pakete', 'Paketdatenbank und Pakete aktualisieren')) {
        Write-MaintenanceLogSection -Name 'MiKTeX/LaTeX Update' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'MiKTeX/LaTeX Update' -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -StepId 8 -Name 'MiKTeX/LaTeX Update'
        Write-MaintenanceLogSection -Name 'MiKTeX/LaTeX Update' -LogPath $LogPath | Out-Null

        if ($useAdmin) {
            'MiKTeX: Shared-Setup erkannt - Befehle laufen mit --admin.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            'MiKTeX: Benutzer-Setup erkannt - Befehle laufen ohne --admin.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        if (-not $SkipElevation -and -not (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
            # Gesamten Ablauf erhoeht ausfuehren (drei Befehle, nur eine UAC-Abfrage).
            $tempDirectory = Join-Path $env:TEMP ('WinMaintenance_MikTex_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
            $childScript = Join-Path $tempDirectory 'update-miktex.ps1'

            $escapedCommand = $mikTexCommand.Replace("'", "''")
            $marker = Get-MaintenanceFailureMarker
            $childCommandLines = for ($index = 0; $index -lt $commandDefinitions.Count; $index++) {
                $definition = $commandDefinitions[$index]
                $argumentList = @(@($commandPrefix) + @($definition.Arguments)) | ForEach-Object {
                    "'" + ([string]$_).Replace("'", "''") + "'"
                }
                $suffix = if ($index -lt ($commandDefinitions.Count - 1)) { ',' } else { '' }
                "    @{ Name = '$($definition.Name)'; Bit = $($definition.Bit); Arguments = @($($argumentList -join ', ')) }$suffix"
            }
            $childCommandBlock = $childCommandLines -join [Environment]::NewLine
            $childText = @"
`$ErrorActionPreference = 'Stop'
`$commands = @(
$childCommandBlock
)
`$exitCode = 0
`$failed = @()
foreach (`$command in `$commands) {
    `$previousErrorAction = `$ErrorActionPreference
    try {
        `$ErrorActionPreference = 'Continue'
        & '$escapedCommand' @(`$command.Arguments) 2>&1 | ForEach-Object {
            if (`$_ -is [System.Management.Automation.ErrorRecord]) { `$_.ToString() } else { `$_ }
        } | Out-String | Write-Output
    }
    finally {
        `$ErrorActionPreference = `$previousErrorAction
    }
    if (`$LASTEXITCODE -ne 0) {
        `$exitCode = `$exitCode -bor `$command.Bit
        `$failed += `$command.Name
    }
}
if (`$exitCode -ne 0) {
    [Console]::Error.WriteLine('$marker' + ('MiKTeX-Aktualisierung fuer folgende Befehle fehlgeschlagen: ' + (`$failed -join ', ')))
    exit `$exitCode
}
exit 0
"@
            [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

            try {
                $logOffsetBefore = 0
                if (Test-Path -LiteralPath $LogPath) {
                    $logOffsetBefore = [IO.File]::ReadAllText($LogPath).Length
                }

                $preferredPowerShell = Get-PreferredPowerShellExecutable
                if ($null -ne $preferredPowerShell) {
                    $powerShellPath = $preferredPowerShell.Path
                }
                else {
                    $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
                }

                $exitCode = Invoke-ElevatedCommand -FilePath $powerShellPath -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $childScript) -LogFile $LogPath -WorkingDirectory $env:USERPROFILE
                if ($exitCode -ne 0) {
                    $appendedText = (Read-SteamLogDelta -Path $LogPath -Offset $logOffsetBefore).Text
                    throw (New-MaintenanceContextFailureException -FunctionName 'MiKTeX-Aktualisierung' -ExitCode $exitCode -Text $appendedText)
                }

                "MiKTeX/LaTeX: $($commands.Count) von $($commands.Count) Befehlen erfolgreich, 0 fehlgeschlagen." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            finally {
                Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
            }

            Complete-MaintenanceStep -StepId 8 -Name 'MiKTeX/LaTeX Update' -Stopwatch $stopwatch -LogPath $LogPath
            return
        }

        $failedCommands = @()
        $processedCommands = 0
        foreach ($arguments in $commands) {
            if (Test-MaintenanceAbortRequested) {
                'MiKTeX: restliche Befehle wegen Benutzerabbruch uebersprungen.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                break
            }
            $processedCommands++
            "--- miktex $($arguments -join ' ') ---" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $global:LASTEXITCODE = 0

            try {
                Write-NativeCommandOutput -FilePath $mikTexCommand -ArgumentList $arguments -LogPath $LogPath
            }
            catch {
                $failedCommands += ($arguments -join ' ')
                "Fehlgeschlagen: $($_.Exception.Message)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                continue
            }

            $commandExitCode = 0
            if (Test-Path -LiteralPath variable:LASTEXITCODE) {
                $commandExitCode = $LASTEXITCODE
            }

            if ($commandExitCode -ne 0) {
                $failedCommands += ($arguments -join ' ')
                "Fehlgeschlagen (Exit-Code $commandExitCode)." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
        }

        $skippedCommands = $commands.Count - $processedCommands
        "MiKTeX/LaTeX: $($processedCommands - $failedCommands.Count) von $($commands.Count) Befehlen erfolgreich, $($failedCommands.Count) fehlgeschlagen, $skippedCommands uebersprungen." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if ($failedCommands.Count -gt 0) {
            $failedNames = @($failedCommands | ForEach-Object {
                    if ($commandLabels.ContainsKey($_)) { $commandLabels[$_] } else { $_ }
                })
            throw (New-MaintenanceFailureException -Message "MiKTeX-Aktualisierung fuer folgende Befehle fehlgeschlagen: $($failedNames -join ', ')" -Part $partNames -FailedPart $failedNames)
        }

        Complete-MaintenanceStep -StepId 8 -Name 'MiKTeX/LaTeX Update' -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'MiKTeX/LaTeX Update' -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "MiKTeX-Aktualisierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 8 -Kind Error) -Type Error
        throw
    }
}

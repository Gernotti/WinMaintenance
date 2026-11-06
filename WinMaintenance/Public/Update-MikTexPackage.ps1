function Update-MikTexPackage {
    <#
    .SYNOPSIS
        Aktualisiert die MiKTeX-/LaTeX-Paketdatenbank und die Pakete.

    .DESCRIPTION
        Fuehrt fuer die systemweite MiKTeX-Installation drei Schritte aus:

        1. 'miktex --admin packages update-package-database'
        2. 'miktex --admin packages update'
        3. 'miktex --admin fndb refresh'

        Die Option '--admin' erfordert Administratorrechte. Laeuft der Aufrufer
        nicht erhoeht, wird der gesamte Ablauf ueber 'Invoke-ElevatedCommand' in
        einem erhoehten Prozess ausgefuehrt (UAC-Bestaetigung erforderlich).
        Fehlt MiKTeX auf dem System, wird der Schritt mit einer Warnung
        uebersprungen (EventID 9621).

        Die Ausgabe wird in die Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log'
        geschrieben. Der Watchdog (maximale Laufzeit) wird vom aufrufenden
        Wartungsskript ueber 'Invoke-MaintenanceStep -WatchdogMinutes' gesetzt.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Tageslogdatei verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert eine erneute Erhoehung im Kindprozess.

    .EXAMPLE
        Update-MikTexPackage

    .EXAMPLE
        Update-MikTexPackage -WhatIf

    .NOTES
        Fehler beim Ausfuehren der Befehle werden mit EventID 9620 protokolliert.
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
        Write-MaintenanceEvent -Message $message -EventID 9621 -Type Warning
        Write-Warning $message
        return
    }

    $commands = @(
        @('--admin', 'packages', 'update-package-database'),
        @('--admin', 'packages', 'update'),
        @('--admin', 'fndb', 'refresh')
    )

    if (-not $PSCmdlet.ShouldProcess('MiKTeX/LaTeX-Pakete', 'Paketdatenbank und Pakete aktualisieren')) {
        Write-MaintenanceLogSection -Name 'MiKTeX/LaTeX Update' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'MiKTeX/LaTeX Update' -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    try {
        $stopwatch = Start-MaintenanceStep -Name 'MiKTeX/LaTeX Update'
        Write-MaintenanceLogSection -Name 'MiKTeX/LaTeX Update' -LogPath $LogPath | Out-Null

        if (-not $SkipElevation -and -not (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
            # Gesamten Ablauf erhoeht ausfuehren (drei Befehle, nur eine UAC-Abfrage).
            $tempDirectory = Join-Path $env:TEMP ('WinMaintenance_MikTex_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
            $childScript = Join-Path $tempDirectory 'update-miktex.ps1'
            $childLog = Join-Path $tempDirectory 'child.log'

            $escapedCommand = $mikTexCommand.Replace("'", "''")
            $childText = @"
`$ErrorActionPreference = 'Stop'
`$commands = @(
    @('--admin', 'packages', 'update-package-database'),
    @('--admin', 'packages', 'update'),
    @('--admin', 'fndb', 'refresh')
)
`$failed = @()
foreach (`$arguments in `$commands) {
    & '$escapedCommand' @arguments 2>&1 | Out-String | Write-Output
    if (`$LASTEXITCODE -ne 0) { `$failed += (`$arguments -join ' ') }
}
if (`$failed.Count -gt 0) {
    Write-Error ("Fehlgeschlagene MiKTeX-Befehle: " + (`$failed -join ', '))
    exit 1
}
exit 0
"@
            [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

            try {
                $preferredPowerShell = Get-PreferredPowerShellExecutable
                if ($null -ne $preferredPowerShell) {
                    $powerShellPath = $preferredPowerShell.Path
                }
                else {
                    $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
                }

                $exitCode = Invoke-ElevatedCommand -FilePath $powerShellPath -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $childScript) -LogFile $LogPath -WorkingDirectory $env:USERPROFILE
                if ($exitCode -ne 0) {
                    $details = ''
                    if (Test-Path -LiteralPath $childLog) {
                        $details = ((Get-Content -LiteralPath $childLog -Tail 20 -ErrorAction SilentlyContinue) -join [Environment]::NewLine)
                    }
                    throw "MiKTeX-Aktualisierung im erhoehten Kontext fehlgeschlagen (Exit-Code $exitCode). $details"
                }

                "MiKTeX/LaTeX: $($commands.Count) von $($commands.Count) Befehlen erfolgreich, 0 fehlgeschlagen." |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            }
            finally {
                Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
            }

            Complete-MaintenanceStep -Name 'MiKTeX/LaTeX Update' -Stopwatch $stopwatch -LogPath $LogPath
            return
        }

        $failedCommands = @()
        foreach ($arguments in $commands) {
            "--- miktex $($arguments -join ' ') ---" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $global:LASTEXITCODE = 0

            try {
                & $mikTexCommand @arguments *>&1 | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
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

        "MiKTeX/LaTeX: $($commands.Count - $failedCommands.Count) von $($commands.Count) Befehlen erfolgreich, $($failedCommands.Count) fehlgeschlagen." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if ($failedCommands.Count -gt 0) {
            throw "MiKTeX-Aktualisierung fuer folgende Befehle fehlgeschlagen: $($failedCommands -join ', ')"
        }

        Complete-MaintenanceStep -Name 'MiKTeX/LaTeX Update' -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'MiKTeX/LaTeX Update' -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "MiKTeX-Aktualisierung Fehler: $($_.Exception.Message)" -EventID 9620 -Type Error
        throw
    }
}

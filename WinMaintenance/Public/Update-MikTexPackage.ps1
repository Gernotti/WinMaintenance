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

        Der Kontext richtet sich nach dem Setup: Ein Shared-Setup laeuft
        erhoeht (bei Bedarf ueber 'Invoke-ElevatedCommand', eine UAC-Abfrage).
        Ein Benutzer-Setup laeuft im Benutzerkontext; ist der Aufrufer
        erhoeht, wird der Ablauf ueber 'Invoke-UnelevatedScript' de-eleviert.
        Dadurch entsteht bei einer Benutzerinstallation keine UAC-Abfrage und
        MiKTeX meldet nicht 'security risk: running with elevated privileges'.

        Meldet ein Befehl einen voruebergehenden Netzwerk-Timeout (z. B.
        'Sorry, but: Timeout was reached'), wird er als Warnung protokolliert
        (EventID 10805) und der Schritt laeuft weiter. Andere Befehlsfehler
        lassen den Schritt am Ende scheitern.

        Fehlt MiKTeX auf dem System, wird der Schritt mit einer Warnung
        uebersprungen (Warnung des Schritts 8).

        Die Ausgabe wird in die Logdatei 'WinMaintenance_YYYY-MM-DD_HH-mm.log'
        geschrieben. Der Watchdog (maximale Laufzeit) wird vom aufrufenden
        Wartungsskript ueber 'Invoke-MaintenanceStep -WatchdogMinutes' gesetzt.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei verwendet.

    .PARAMETER SkipElevation
        Intern: verhindert einen erneuten Kontextwechsel im Kindprozess.

    .PARAMETER RestrictedMode
        Intern: eingeschraenkter Benutzermodus ohne UAC. Ein LyX-Update, das
        ausserhalb des Benutzerprofils Administratorrechte verlangt, wird
        ohne Download mit Warnung uebersprungen.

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

        [switch]$SkipElevation,

        [switch]$RestrictedMode,

        [switch]$SkipPackageDatabase,

        [switch]$SkipPackages,

        [switch]$SkipFndb,

        [switch]$SkipLyX
    )

    $mikTexCommand = Get-MikTexCommand
    if (-not $mikTexCommand) {
        $message = 'MiKTeX (miktex) nicht gefunden - Schritt uebersprungen.'
        Write-MaintenanceLogSection -Name 'MiKTeX/LaTeX Update' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'MiKTeX/LaTeX Update' -Status 'uebersprungen' -Reason $message -LogPath $LogPath
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 6 -Kind Warning) -Type Warning
        Write-Warning $message
        return
    }

    $useAdmin = Test-MikTexSharedSetup -MikTexCommand $mikTexCommand
    $runningMikTexProcesses = @(Get-MikTexRunningProcess -MikTexCommand $mikTexCommand)
    $fndbSkippedByRunningProcess = (-not [bool]$SkipFndb -and $runningMikTexProcesses.Count -gt 0)
    $commandPrefix = @()
    if ($useAdmin) {
        $commandPrefix = @('--admin')
    }
    $commandDefinitions = @(
        @{ Name = 'Paketdatenbank'; Bit = 1; Arguments = @('packages', 'update-package-database'); Skip = [bool]$SkipPackageDatabase }
        @{ Name = 'Paket-Update'; Bit = 2; Arguments = @('packages', 'update'); Skip = [bool]$SkipPackages }
        @{ Name = 'FNDB'; Bit = 4; Arguments = @('fndb', 'refresh'); Skip = ([bool]$SkipFndb -or $fndbSkippedByRunningProcess) }
    )
    $activeDefinitions = @($commandDefinitions | Where-Object { -not $_.Skip })
    $commands = New-Object System.Collections.Generic.List[object]
    foreach ($definition in $activeDefinitions) {
        $commands.Add([string[]](@($commandPrefix) + @($definition.Arguments)))
    }
    $commands = $commands.ToArray()
    $partNames = @($activeDefinitions | ForEach-Object { $_.Name })
    if (-not $SkipLyX) { $partNames += 'LyX' }
    $commandLabels = @{}
    for ($index = 0; $index -lt $activeDefinitions.Count; $index++) {
        $commandLabels[($commands[$index] -join ' ')] = $activeDefinitions[$index].Name
    }

    if (-not $PSCmdlet.ShouldProcess('MiKTeX/LaTeX-Pakete', 'Paketdatenbank und Pakete aktualisieren')) {
        Write-MaintenanceLogSection -Name 'MiKTeX/LaTeX Update' -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name 'MiKTeX/LaTeX Update' -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        return
    }

    # Kontextwechsel vor dem Schrittstart: Ein Kindskript uebernimmt
    # Start-/Abschlussmarker und die Ergebnisbewertung selbst. Ein
    # Benutzer-Setup laeuft nie erhoeht, ein Shared-Setup nie ohne die
    # benoetigten Administratorrechte.
    if (-not $SkipElevation -and -not $script:MaintenanceForceCurrentContext) {
        $isElevated = Test-IsElevated
        $useElevatedChild = $useAdmin -and -not $isElevated
        $useUnelevatedChild = -not $useAdmin -and $isElevated

        if ($useElevatedChild -or $useUnelevatedChild) {
            $tempDirectory = Join-Path (Get-MaintenanceTempRoot) ('WinMaintenance_MikTex_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
            $childScript = Join-Path $tempDirectory 'update-miktex.ps1'
            $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path

            $childParameters = @{
                SkipElevation = $true
                LogPath = $LogPath
            }
            if ($RestrictedMode) {
                $childParameters.RestrictedMode = $true
            }
            if ($SkipPackageDatabase) { $childParameters.SkipPackageDatabase = $true }
            if ($SkipPackages) { $childParameters.SkipPackages = $true }
            if ($SkipFndb) { $childParameters.SkipFndb = $true }
            if ($SkipLyX) { $childParameters.SkipLyX = $true }
            $childText = Get-MaintenanceChildScriptText -ManifestPath $moduleManifest -CommandName 'Update-MikTexPackage' -Parameters $childParameters -LogPath $LogPath
            [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

            try {
                if ($useElevatedChild) {
                    'MiKTeX: Shared-Setup erkannt - Ablauf wird erhoeht ausgefuehrt (eine UAC-Abfrage).' |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    $powerShellPath = (Get-CurrentPowerShellExecutable).Path
                    $exitCode = Invoke-ElevatedCommand -FilePath $powerShellPath -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $childScript) -LogFile $LogPath -WorkingDirectory $env:USERPROFILE
                }
                else {
                    'MiKTeX: Benutzer-Setup erkannt - Ablauf wird im Benutzerkontext ohne Adminrechte ausgefuehrt.' |
                        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    $exitCode = Invoke-UnelevatedScript -ScriptPath $childScript -LogFile $LogPath -TimeoutMinutes 30
                }

                if ($exitCode -ne 0) {
                    throw (New-MaintenanceContextFailureException -FunctionName 'MiKTeX-Aktualisierung' -ExitCode $exitCode -ChildLog $LogPath)
                }
            }
            finally {
                Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
            }

            return
        }
    }

    try {
        $stopwatch = Start-MaintenanceStep -StepId 6 -Name 'MiKTeX/LaTeX Update'
        Write-MaintenanceLogSection -Name 'MiKTeX/LaTeX Update' -LogPath $LogPath | Out-Null

        if ($useAdmin) {
            'MiKTeX: Shared-Setup erkannt - Befehle laufen mit --admin.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        else {
            'MiKTeX: Benutzer-Setup erkannt - Befehle laufen ohne --admin.' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        if ($fndbSkippedByRunningProcess) {
            $processNames = @($runningMikTexProcesses | ForEach-Object { [string]$_.Name } | Select-Object -Unique) -join ', '
            $fndbSkipMessage = "MiKTeX: FNDB-Aktualisierung uebersprungen, da folgende MiKTeX-Prozesse laufen: $processNames."
            $fndbSkipMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message $fndbSkipMessage -EventID (Get-MaintenanceStepEventId -StepId 6 -Kind Warning) -Type Warning
            Write-Warning $fndbSkipMessage
        }

        $failedCommands = @()
        $networkWarnings = @()
        $processedCommands = 0
        foreach ($arguments in $commands) {
            if (Test-MaintenanceAbortRequested) {
                'MiKTeX: restliche Befehle wegen Benutzerabbruch uebersprungen.' |
                    Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                break
            }
            $processedCommands++
            $commandKey = $arguments -join ' '
            $progressLabel = if ($commandLabels.ContainsKey($commandKey)) { $commandLabels[$commandKey] } else { $commandKey }
            $progressWatch = [System.Diagnostics.Stopwatch]::StartNew()
            Write-MaintenanceLogSection -Name $progressLabel -LogPath $LogPath | Out-Null
            "--- miktex $($arguments -join ' ') ---" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            $global:LASTEXITCODE = 0

            $logOffsetBefore = 0
            if (Test-Path -LiteralPath $LogPath) {
                $logOffsetBefore = [IO.File]::ReadAllText($LogPath).Length
            }

            try {
                Write-NativeCommandOutput -FilePath $mikTexCommand -ArgumentList $arguments -LogPath $LogPath
            }
            catch {
                $failedCommands += ($arguments -join ' ')
                "Fehlgeschlagen: $($_.Exception.Message)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceStepOutcome -Name $progressLabel -Status 'gescheitert' -Reason $_.Exception.Message -ElapsedSeconds $progressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
                continue
            }

            $commandExitCode = 0
            if (Test-Path -LiteralPath variable:LASTEXITCODE) {
                $commandExitCode = $LASTEXITCODE
            }

            $progressStatus = 'erledigt'
            $progressReason = ''
            if ($commandExitCode -ne 0) {
                $commandKey = $arguments -join ' '
                $outputText = (Read-SteamLogDelta -Path $LogPath -Offset $logOffsetBefore).Text
                if (Test-TransientNetworkError -Text $outputText) {
                    $networkWarnings += $commandKey
                    $commandName = $commandLabels[$commandKey]
                    $networkMessage = "MiKTeX: $commandName - Netzwerk-Timeout, als Warnung gewertet."
                    $networkMessage | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    Write-MaintenanceEvent -Message $networkMessage -EventID (Get-MaintenanceStepEventId -StepId 6 -Kind Warning) -Type Warning
                    Write-Warning $networkMessage
                    $progressReason = $networkMessage
                }
                else {
                    $failedCommands += $commandKey
                    "Fehlgeschlagen (Exit-Code $commandExitCode)." | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                    $progressStatus = 'gescheitert'
                    $progressReason = "Exit-Code $commandExitCode."
                }
            }

            if ($progressStatus -eq 'erledigt') {
                Write-MaintenanceStepOutcome -Name $progressLabel -Status $progressStatus -ElapsedSeconds $progressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
            }
            else {
                Write-MaintenanceStepOutcome -Name $progressLabel -Status $progressStatus -Reason $progressReason -ElapsedSeconds $progressWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
            }
        }

        $policySkippedCommands = if ($fndbSkippedByRunningProcess) { 1 } else { 0 }
        $skippedCommands = ($commands.Count - $processedCommands) + $policySkippedCommands
        $succeededCommands = $processedCommands - $failedCommands.Count - $networkWarnings.Count
        $totalCommands = $commands.Count + $policySkippedCommands
        "MiKTeX/LaTeX: $succeededCommands von $totalCommands Befehlen erfolgreich, $($failedCommands.Count) fehlgeschlagen, $skippedCommands uebersprungen, $($networkWarnings.Count) Netzwerkwarnungen." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        # Letzter Unterpunkt: LyX (sofern installiert und aktiviert) ueber die
        # offizielle Downloadseite aktualisieren.
        $lyxResult = $null
        $lyxFailed = $false
        $lyxFailureMessage = ''
        if ($SkipLyX) {
            Write-MaintenanceLogSection -Name 'LyX' -LogPath $LogPath | Out-Null
            'LyX-Update in den Detaileinstellungen abgewaehlt.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name 'LyX' -Status 'uebersprungen' -Reason 'Unteroption aus.' -LogPath $LogPath | Out-Null
        }
        elseif (Test-MaintenanceAbortRequested) {
            $lyxResult = [pscustomobject]@{
                Status = 'uebersprungen'
                Version = ''
                Message = 'LyX wegen Benutzerabbruch uebersprungen.'
            }
            Write-MaintenanceLogSection -Name 'LyX' -LogPath $LogPath | Out-Null
            $lyxResult.Message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceStepOutcome -Name 'LyX' -Status 'uebersprungen' -Reason $lyxResult.Message -LogPath $LogPath | Out-Null
        }
        else {
            Write-MaintenanceLogSection -Name 'LyX' -LogPath $LogPath | Out-Null
            $lyxWatch = [System.Diagnostics.Stopwatch]::StartNew()
            try {
                $lyxResult = Invoke-LyXUpdate -RestrictedMode:$RestrictedMode -LogPath $LogPath
                $lyxWatch.Stop()
                $lyxSeconds = $lyxWatch.Elapsed.TotalSeconds
                $lyxStatus = [string]$lyxResult.Status
                if ($lyxStatus -in @('erledigt', 'aktuell', 'aktualisiert')) {
                    Write-MaintenanceStepOutcome -Name 'LyX' -Status 'erledigt' -ElapsedSeconds $lyxSeconds -LogPath $LogPath | Out-Null
                }
                elseif ($lyxStatus -in @('nicht installiert', 'uebersprungen', 'offline', 'erhoeht-erforderlich')) {
                    if ($lyxStatus -in @('uebersprungen', 'offline', 'erhoeht-erforderlich')) {
                        Write-MaintenanceEvent -Message $lyxResult.Message -EventID (Get-MaintenanceStepEventId -StepId 6 -Kind Warning) -Type Warning
                        Write-Warning $lyxResult.Message
                    }
                    Write-MaintenanceStepOutcome -Name 'LyX' -Status 'uebersprungen' -Reason $lyxResult.Message -ElapsedSeconds $lyxSeconds -LogPath $LogPath | Out-Null
                }
                else {
                    throw "Unbekannter LyX-Status '$lyxStatus'."
                }
                if (-not [string]::IsNullOrWhiteSpace($lyxResult.Message)) {
                    "LyX: $($lyxResult.Message)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                }
            }
            catch {
                $lyxWatch.Stop()
                $lyxFailed = $true
                $lyxFailureMessage = $_.Exception.Message
                "Fehlgeschlagen: $lyxFailureMessage" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
                Write-MaintenanceStepOutcome -Name 'LyX' -Status 'gescheitert' -Reason $lyxFailureMessage -ElapsedSeconds $lyxWatch.Elapsed.TotalSeconds -LogPath $LogPath | Out-Null
            }
        }

        if ($failedCommands.Count -gt 0 -or $lyxFailed) {
            $failedNames = @($failedCommands | ForEach-Object {
                    if ($commandLabels.ContainsKey($_)) { $commandLabels[$_] } else { $_ }
                })
            if ($lyxFailed) { $failedNames += 'LyX' }
            $failureText = "MiKTeX-Aktualisierung fuer folgende Teile fehlgeschlagen: $($failedNames -join ', ')"
            if ($lyxFailed -and -not [string]::IsNullOrWhiteSpace($lyxFailureMessage)) {
                $failureText += " ($lyxFailureMessage)"
            }
            throw (New-MaintenanceFailureException -Message $failureText -Part $partNames -FailedPart $failedNames)
        }

        Complete-MaintenanceStep -StepId 6 -Name 'MiKTeX/LaTeX Update' -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'MiKTeX/LaTeX Update' -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "MiKTeX-Aktualisierung Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 6 -Kind Error) -Type Error
        throw
    }
}

function Invoke-ReaAgentsFridaRecovery {
    <#
    .SYNOPSIS
        Prueft die Frida-Bindung von rea-agents und stellt sie bei Bedarf wieder her.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Wertet optionalProviderReadiness aus
        'rea update --json' aus:
        - status ready: keine Aktion.
        - unavailable mit reason dependency-absent: Frida ist nicht installiert,
          keine Aktion.
        - unavailable mit reason module-load-failed und recovery-Angabe: Nur
          wenn das Frida-Paket vorhanden ist, wird der von rea genannte
          Recovery-Befehl im angegebenen Arbeitsverzeichnis ausgefuehrt.
          Danach wird 'rea update --json' erneut aufgerufen und die
          Bereitschaft geprueft.
        Die Funktion wirft nicht; Fehler werden als Status fehlgeschlagen
        gemeldet.

    .PARAMETER ReaCommand
        Aufruf oder Pfad des rea-Kommandos.

    .PARAMETER UpdateReport
        Geparster Bericht von 'rea update --json'.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .OUTPUTS
        PSCustomObject mit Status (bereit, wiederhergestellt, fehlgeschlagen,
        uebersprungen, keine) und Message.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ReaCommand,

        [AllowNull()]
        [object]$UpdateReport,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $readiness = Get-ReaAgentsFridaReadiness -UpdateReport $UpdateReport
    if ($null -eq $readiness) {
        return [pscustomobject]@{ Status = 'keine'; Message = '' }
    }

    $status = if ($readiness.PSObject.Properties['status']) { [string]$readiness.status } else { '' }
    if ($status -eq 'ready') {
        return [pscustomobject]@{ Status = 'bereit'; Message = 'Frida-Bindung: bereit.' }
    }

    $reason = if ($readiness.PSObject.Properties['reason']) { [string]$readiness.reason } else { '' }
    if ($status -eq 'unavailable' -and $reason -eq 'dependency-absent') {
        return [pscustomobject]@{ Status = 'uebersprungen'; Message = 'Frida nicht installiert - uebersprungen.' }
    }
    if ($status -ne 'unavailable' -or $reason -ne 'module-load-failed') {
        return [pscustomobject]@{ Status = 'uebersprungen'; Message = "Frida-Bindung nicht bereit (status=$status, reason=$reason) - keine automatische Recovery." }
    }

    $recovery = $null
    if ($readiness.PSObject.Properties['recovery']) {
        $recovery = $readiness.recovery
    }
    if ($null -eq $recovery) {
        return [pscustomobject]@{ Status = 'uebersprungen'; Message = 'Frida-Bindung nicht ladbar, kein Recovery-Befehl von rea gemeldet - uebersprungen.' }
    }

    $command = @()
    if ($recovery.PSObject.Properties['command']) {
        $command = @($recovery.command | ForEach-Object { [string]$_ })
    }
    $workingDirectory = ''
    if ($recovery.PSObject.Properties['workingDirectory'] -and $null -ne $recovery.workingDirectory) {
        $workingDirectory = [string]$recovery.workingDirectory
    }
    if ($command.Count -lt 2 -or [string]::IsNullOrWhiteSpace($command[0])) {
        return [pscustomobject]@{ Status = 'fehlgeschlagen'; Message = 'Frida-Recovery nicht ausfuehrbar: Recovery-Befehl unvollstaendig.' }
    }

    # Nur vorhandenes Frida-Paket: Pfad aus --prefix oder Standardposition unter dem Arbeitsverzeichnis.
    $fridaDirectory = ''
    for ($index = 1; $index -lt ($command.Count - 1); $index++) {
        if ($command[$index] -eq '--prefix') {
            $fridaDirectory = $command[$index + 1]
            break
        }
    }
    if ([string]::IsNullOrWhiteSpace($fridaDirectory) -and -not [string]::IsNullOrWhiteSpace($workingDirectory)) {
        $fridaDirectory = Join-Path $workingDirectory 'node_modules\frida'
    }
    if ([string]::IsNullOrWhiteSpace($fridaDirectory) -or -not (Test-Path -LiteralPath (Join-Path $fridaDirectory 'package.json') -PathType Leaf)) {
        return [pscustomobject]@{ Status = 'uebersprungen'; Message = 'Frida-Paket nicht gefunden - keine Recovery.' }
    }
    if (-not [string]::IsNullOrWhiteSpace($workingDirectory) -and -not (Test-Path -LiteralPath $workingDirectory -PathType Container)) {
        return [pscustomobject]@{ Status = 'fehlgeschlagen'; Message = "Frida-Recovery nicht ausfuehrbar: Arbeitsverzeichnis '$workingDirectory' nicht gefunden." }
    }

    $requestedCommand = $command[0]
    $resolvedCommand = ''
    if (Test-Path -LiteralPath $requestedCommand -PathType Leaf) {
        $resolvedCommand = (Resolve-Path -LiteralPath $requestedCommand).Path
    }
    else {
        $candidates = New-Object System.Collections.Generic.List[string]
        $candidates.Add($requestedCommand)
        if ([string]::IsNullOrEmpty([IO.Path]::GetExtension($requestedCommand))) {
            $candidates.Add($requestedCommand + '.cmd')
        }
        if ($requestedCommand -match '^npm(\.cmd|\.exe)?$') {
            foreach ($candidateName in @('npm.cmd', 'npm')) {
                if (-not $candidates.Contains($candidateName)) {
                    $candidates.Add($candidateName)
                }
            }
        }
        foreach ($candidateName in $candidates) {
            $found = Get-Command -Name $candidateName -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($null -eq $found) {
                continue
            }
            $source = ''
            if ($found.PSObject.Properties['Source'] -and -not [string]::IsNullOrWhiteSpace([string]$found.Source)) {
                $source = [string]$found.Source
            }
            elseif ($found.PSObject.Properties['Path'] -and -not [string]::IsNullOrWhiteSpace([string]$found.Path)) {
                $source = [string]$found.Path
            }
            elseif ($found.PSObject.Properties['Name']) {
                $source = [string]$found.Name
            }
            if (-not [string]::IsNullOrWhiteSpace($source)) {
                $resolvedCommand = $source
                break
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($resolvedCommand)) {
        return [pscustomobject]@{ Status = 'fehlgeschlagen'; Message = "Frida-Recovery nicht ausfuehrbar: Kommando '$requestedCommand' nicht gefunden." }
    }

    $quotedParts = @($command | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } })
    "Frida-Bindung nicht ladbar ($reason); fuehre Recovery aus: $($quotedParts -join ' ')" |
        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

    $recoveryArguments = @($command[1..($command.Count - 1)])
    $pushed = $false
    $recoveryExit = 0
    try {
        if (-not [string]::IsNullOrWhiteSpace($workingDirectory)) {
            try {
                Push-Location -LiteralPath $workingDirectory -ErrorAction Stop
                $pushed = $true
            }
            catch {
                return [pscustomobject]@{ Status = 'fehlgeschlagen'; Message = "Frida-Recovery nicht ausfuehrbar: Arbeitsverzeichnis '$workingDirectory' nicht verfuegbar ($($_.Exception.Message))." }
            }
        }
        try {
            Write-NativeCommandOutput -FilePath $resolvedCommand -ArgumentList $recoveryArguments -LogPath $LogPath -OutputEncoding ([Text.Encoding]::UTF8) | Out-Null
            $recoveryExit = if (Test-Path -LiteralPath variable:LASTEXITCODE) { [int]$LASTEXITCODE } else { 0 }
        }
        catch {
            return [pscustomobject]@{ Status = 'fehlgeschlagen'; Message = "Frida-Recovery fehlgeschlagen: $($_.Exception.Message)" }
        }
    }
    finally {
        if ($pushed) {
            Pop-Location
        }
    }
    if ($recoveryExit -ne 0) {
        return [pscustomobject]@{ Status = 'fehlgeschlagen'; Message = "Frida-Recovery meldet Exit-Code $recoveryExit." }
    }

    try {
        $verifyOutput = Write-NativeCommandOutput -FilePath $ReaCommand -ArgumentList @('update', '--json') -LogPath $LogPath -OutputEncoding ([Text.Encoding]::UTF8) -PassThru
        $verifyExit = if (Test-Path -LiteralPath variable:LASTEXITCODE) { [int]$LASTEXITCODE } else { 0 }
    }
    catch {
        return [pscustomobject]@{ Status = 'fehlgeschlagen'; Message = "Kontrolle nach Frida-Recovery fehlgeschlagen: $($_.Exception.Message)" }
    }
    if ($verifyExit -ne 0) {
        return [pscustomobject]@{ Status = 'fehlgeschlagen'; Message = "Kontrolle nach Frida-Recovery: rea update meldet Exit-Code $verifyExit." }
    }

    $verifyReport = ConvertFrom-ReaAgentsUpdateOutput -OutputLines @($verifyOutput)
    $verifyReadiness = Get-ReaAgentsFridaReadiness -UpdateReport $verifyReport
    if ($null -eq $verifyReadiness) {
        return [pscustomobject]@{ Status = 'fehlgeschlagen'; Message = 'Kontrolle nach Frida-Recovery: keine Frida-Bereitschaftsmeldung in rea update.' }
    }
    $verifyStatus = if ($verifyReadiness.PSObject.Properties['status']) { [string]$verifyReadiness.status } else { '' }
    if ($verifyStatus -eq 'ready') {
        return [pscustomobject]@{ Status = 'wiederhergestellt'; Message = 'Frida-Bindung wiederhergestellt.' }
    }
    $verifyReason = if ($verifyReadiness.PSObject.Properties['reason']) { [string]$verifyReadiness.reason } else { '' }
    $state = if ([string]::IsNullOrWhiteSpace($verifyReason)) { $verifyStatus } else { "$verifyStatus/$verifyReason" }
    return [pscustomobject]@{ Status = 'fehlgeschlagen'; Message = "Frida-Bindung nach Recovery nicht bereit (status=$state)." }
}

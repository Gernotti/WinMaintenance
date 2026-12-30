function Update-ReaAgents {
    <#
    .SYNOPSIS
        Aktualisiert das globale npm-Paket rea-agents und gleicht den
        OpenCode-Skill sowie vorhandene REA-Einstellungen ab.

    .DESCRIPTION
        Laeuft im Benutzerkontext. Ist rea-agents installiert, wird der
        offizielle Updater 'rea update --json' ausgefuehrt. Meldet er eine
        nicht ladbare native Frida-Bindung (module-load-failed) und liegt ein
        Recovery-Befehl bei, wird bei vorhandenem Frida-Paket der Recovery-
        Befehl ausgefuehrt und die Bereitschaft anschliessend erneut geprueft.
        Nur wenn sich die Version aendert, werden vorhandene OpenCode-
        Installationen aktualisiert: der REA-Skill und eine vorhandene
        REA-MCP-Konfiguration in OpenCode, wobei eine bestehende Deaktivierung
        (disabled: true) erhalten bleibt.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .EXAMPLE
        Update-ReaAgents
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Produktname rea-agents ist plural; die Funktion aktualisiert das npm-Paket rea-agents.')]
    param(
        [string]$LogPath = $script:MaintenanceLogFile
    )

    $stepId = 10
    function Write-ReaWarning {
        param([string]$Message)
        $Message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message $Message -EventID (Get-MaintenanceStepEventId -StepId $stepId -Kind Warning) -Type Warning
        Write-Warning $Message
    }

    if (-not $PSCmdlet.ShouldProcess('rea-agents', 'ueber rea update aktualisieren')) {
        return [pscustomobject]@{ Status = 'abgebrochen'; Version = ''; Reason = 'ShouldProcess/WhatIf' }
    }

    $reaCommand = Get-Command -Name 'rea' -ErrorAction SilentlyContinue | Select-Object -First 1
    $beforeVersion = Get-ReaAgentsInstalledVersion
    if ($env:WINMAINTENANCE_TEST_NO_REA_UPDATE -eq '1') {
        return [pscustomobject]@{ Status = 'bereits aktuell'; Version = [string]$beforeVersion; Reason = 'Testmodus' }
    }
    if ($null -eq $beforeVersion -and $null -eq $reaCommand) {
        return [pscustomobject]@{ Status = 'uebersprungen'; Version = ''; Reason = 'rea-agents nicht installiert' }
    }
    if ($null -eq $reaCommand) {
        Write-ReaWarning 'rea-agents: Kommando rea nicht gefunden - Update uebersprungen.'
        return [pscustomobject]@{ Status = 'uebersprungen'; Version = [string]$beforeVersion; Reason = 'rea-Kommando fehlt' }
    }
    $commandSource = if ($reaCommand.CommandType -eq 'Application') { [string]$reaCommand.Source } else { [string]$reaCommand.Name }

    try {
        $updateOutput = Write-NativeCommandOutput -FilePath $commandSource -ArgumentList @('update', '--json') -LogPath $LogPath -OutputEncoding ([Text.Encoding]::UTF8) -PassThru
        $exitCode = if (Test-Path -LiteralPath variable:LASTEXITCODE) { [int]$LASTEXITCODE } else { 0 }
    }
    catch {
        Write-ReaWarning "rea-agents: Update fehlgeschlagen - $($_.Exception.Message)"
        return [pscustomobject]@{ Status = 'fehlgeschlagen'; Version = [string]$beforeVersion; Reason = $_.Exception.Message }
    }
    if ($exitCode -ne 0) {
        Write-ReaWarning "rea-agents: rea update meldet Exit-Code $exitCode."
        return [pscustomobject]@{ Status = 'fehlgeschlagen'; Version = [string]$beforeVersion; Reason = "Exit-Code $exitCode" }
    }

    $updateReport = ConvertFrom-ReaAgentsUpdateOutput -OutputLines @($updateOutput)
    $fridaResult = Invoke-ReaAgentsFridaRecovery -ReaCommand $commandSource -UpdateReport $updateReport -LogPath $LogPath
    if ($null -ne $fridaResult) {
        if ($fridaResult.Status -eq 'fehlgeschlagen') {
            Write-ReaWarning "rea-agents: $($fridaResult.Message)"
        }
        elseif (-not [string]::IsNullOrWhiteSpace([string]$fridaResult.Message)) {
            $fridaResult.Message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
    }

    $afterVersion = Get-ReaAgentsInstalledVersion
    if ([string]::IsNullOrWhiteSpace($afterVersion)) { $afterVersion = $beforeVersion }
    if ($afterVersion -eq $beforeVersion) {
        return [pscustomobject]@{ Status = 'bereits aktuell'; Version = [string]$afterVersion; Reason = 'keine Versionsaenderung' }
    }

    $sync = Sync-ReaAgentsOpenCode -ReaCommand $commandSource -LogPath $LogPath
    foreach ($warning in @($sync.Warnings)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$warning)) { Write-ReaWarning "rea-agents: $warning" }
    }
    $message = "$beforeVersion -> $afterVersion aktualisiert; $($sync.Message)."
    $message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
    return [pscustomobject]@{ Status = 'aktualisiert'; Version = [string]$afterVersion; Reason = $message }
}

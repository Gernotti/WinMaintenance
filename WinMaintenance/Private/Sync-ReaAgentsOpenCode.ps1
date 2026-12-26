function Sync-ReaAgentsOpenCode {
    <#
    .SYNOPSIS
        Aktualisiert nach einem rea-agents-Update den OpenCode-Skill und
        die vorhandene REA-MCP-Konfiguration.

    .DESCRIPTION
        Nur vorhandene Installationen werden aktualisiert:
        - Der gemeinsame Skill unter %USERPROFILE%\.agents\skills\
          reverse-engineer-anything wird ueber 'rea setup --skill-client shared
          --skill' aktualisiert.
        - Ist eine OpenCode-Konfiguration mit REA-Eintrag vorhanden, wird die
          REA-Registrierung ueber 'rea setup --client opencode' aktualisiert.
          Vorher wird die Datei gesichert. War REA deaktiviert (disabled:
          false/true im bisherigen Eintrag), darf das Setup die Deaktivierung
          nicht entfernen; andernfalls wird die Konfiguration aus der Sicherung
          wiederhergestellt und eine Warnung zurueckgegeben.

    .PARAMETER ReaCommand
        Aufruf oder Pfad des rea-Kommandos.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .OUTPUTS
        PSCustomObject mit Status, Meldung und Warnungen.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ReaCommand,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $warnings = @()
    $actions = @()
    $homeDir = [string]$env:USERPROFILE
    $skillDir = if ([string]::IsNullOrWhiteSpace($homeDir)) { '' } else { Join-Path $homeDir '.agents\skills\reverse-engineer-anything' }
    $hasSkill = (-not [string]::IsNullOrWhiteSpace($skillDir)) -and (Test-Path -LiteralPath (Join-Path $skillDir 'SKILL.md'))
    $openCodeDir = if ([string]::IsNullOrWhiteSpace($homeDir)) { '' } else { Join-Path $homeDir '.config\opencode' }
    $openCodeConfig = ''
    if (-not [string]::IsNullOrWhiteSpace($openCodeDir)) {
        foreach ($name in @('opencode.jsonc', 'opencode.json')) {
            $candidate = Join-Path $openCodeDir $name
            if (Test-Path -LiteralPath $candidate) {
                $openCodeConfig = $candidate
                break
            }
        }
    }
    $hasOpenCodeRea = $false
    $wasDisabled = $false
    $originalConfigText = ''
    if (-not [string]::IsNullOrWhiteSpace($openCodeConfig)) {
        try {
            $originalConfigText = Get-Content -LiteralPath $openCodeConfig -Raw -Encoding UTF8 -ErrorAction Stop
            $hasOpenCodeRea = ($originalConfigText -match '"rea"\s*:\s*\{')
            if ($hasOpenCodeRea) {
                $reaMatch = [regex]::Match($originalConfigText, '"rea"\s*:\s*\{(?<body>.*?)\}', [Text.RegularExpressions.RegexOptions]::Singleline)
                if ($reaMatch.Success -and $reaMatch.Groups['body'].Value -match '"disabled"\s*:\s*true') {
                    $wasDisabled = $true
                }
            }
        }
        catch {
            $warnings += "OpenCode-Konfiguration nicht lesbar: $($_.Exception.Message)"
        }
    }

    if (-not $hasSkill -and -not $hasOpenCodeRea) {
        return [pscustomobject]@{ Status = 'uebersprungen'; Message = 'OpenCode/REA-Skill nicht installiert'; Warnings = @() }
    }

    if ($hasSkill) {
        try {
            Write-NativeCommandOutput -FilePath $ReaCommand -ArgumentList @('setup', '--yes', '--skill-client', 'shared', '--skill') -LogPath $LogPath -OutputEncoding ([Text.Encoding]::UTF8) | Out-Null
            $skillExit = if (Test-Path -LiteralPath variable:LASTEXITCODE) { [int]$LASTEXITCODE } else { 0 }
            if ($skillExit -eq 0) {
                $actions += 'Skill aktualisiert'
            }
            else {
                $warnings += "rea setup (Skill) meldet Exit-Code $skillExit"
            }
        }
        catch {
            $warnings += "rea setup (Skill) fehlgeschlagen: $($_.Exception.Message)"
        }
    }

    if ($hasOpenCodeRea) {
        $backupPath = $openCodeConfig + '.winmaintenance-bak'
        try {
            Copy-Item -LiteralPath $openCodeConfig -Destination $backupPath -Force -ErrorAction Stop
            Write-NativeCommandOutput -FilePath $ReaCommand -ArgumentList @('setup', '--yes', '--client', 'opencode') -LogPath $LogPath -OutputEncoding ([Text.Encoding]::UTF8) | Out-Null
            $configExit = if (Test-Path -LiteralPath variable:LASTEXITCODE) { [int]$LASTEXITCODE } else { 0 }
            if ($configExit -ne 0) {
                $warnings += "rea setup (OpenCode-Konfiguration) meldet Exit-Code $configExit"
                Copy-Item -LiteralPath $backupPath -Destination $openCodeConfig -Force -ErrorAction SilentlyContinue
            }
            else {
                $newConfigText = Get-Content -LiteralPath $openCodeConfig -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
                $newDisabled = $false
                if ($newConfigText -match '"rea"\s*:\s*\{(?<body>.*?)\}') {
                    $newDisabled = $Matches['body'] -match '"disabled"\s*:\s*true'
                }
                if ($wasDisabled -and -not $newDisabled) {
                    Copy-Item -LiteralPath $backupPath -Destination $openCodeConfig -Force -ErrorAction SilentlyContinue
                    $warnings += 'OpenCode-REA-Eintrag waere durch das Setup aktiviert worden; urspruengliche Konfiguration mit disabled: true wiederhergestellt.'
                }
                else {
                    $actions += 'OpenCode-Einstellungen aktualisiert'
                }
            }
        }
        catch {
            $warnings += "OpenCode-Konfiguration nicht aktualisierbar: $($_.Exception.Message)"
            if (Test-Path -LiteralPath $backupPath) {
                Copy-Item -LiteralPath $backupPath -Destination $openCodeConfig -Force -ErrorAction SilentlyContinue
            }
        }
        finally {
            Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
        }
    }

    $message = if ($actions.Count -gt 0) { $actions -join ', ' } else { 'keine Aktion' }
    return [pscustomobject]@{ Status = $(if ($warnings.Count -eq 0) { 'erledigt' } else { 'warnung' }); Message = $message; Warnings = @($warnings) }
}

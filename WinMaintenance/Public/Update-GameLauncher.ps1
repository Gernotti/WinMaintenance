function Update-GameLauncher {
    <#
    .SYNOPSIS
        Aktualisiert die Spiel-Launcher und ihre installierten Spiele.

    .DESCRIPTION
        Fasst den Wartungsschritt 'Spiele aktualisieren' zusammen. Die
        Anbieter laufen in dieser Reihenfolge:

          1. Steam (Client und ausstehende Spiel-Downloads)
          2. Ubisoft Connect (Launcher und Spiele)
          3. Epic Games Launcher (Launcher, Engines und Apps)
          4. Rai Pal (Programm und Spielescan)

        Die Reihenfolge ist bewusst gewaehlt: Rai Pal scannt zuletzt und sieht
        damit die von Steam, Ubisoft und Epic aktualisierten Staende. Jeder
        Anbieter wird einzeln behandelt; ein Fehler bei einem Anbieter
        verhindert die uebrigen nicht. Am Ende schlaegt der Schritt fehl, wenn
        mindestens ein Anbieter einen Fehler gemeldet hat.

        Laufende Launcher oder Spiele werden nicht beendet; der jeweilige
        Anbieter gilt dann als uebersprungen.

    .PARAMETER TimeoutMinutes
        Gesamtzeit des Schritts in Minuten (Standard 40). Daraus werden die
        Zeitanteile der Anbieter abgeleitet. Der Wert 0 bedeutet: keine
        Vorgabe, es gilt der Standard von 40 Minuten.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Tageslogdatei
        verwendet.

    .PARAMETER SkipContextSwitch
        Intern: verhindert einen erneuten Wechsel in den Benutzerkontext.

    .EXAMPLE
        Update-GameLauncher

    .EXAMPLE
        Update-GameLauncher -TimeoutMinutes 60 -Verbose
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [int]$TimeoutMinutes = 40,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$SkipContextSwitch
    )

    $stepName = 'Spiele aktualisieren'
    $effectiveTimeout = if ($TimeoutMinutes -gt 0) { $TimeoutMinutes } else { 40 }
    $plan = Get-GameLauncherTimeoutPlan -TimeoutMinutes $effectiveTimeout

    if (-not $PSCmdlet.ShouldProcess('Spiel-Launcher', 'aktualisieren (Steam, Ubisoft, Epic, Rai Pal)')) {
        Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null
        Write-MaintenanceStepOutcome -Name $stepName -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' -LogPath $LogPath
        Write-MaintenanceEvent -Message 'Spiele aktualisieren abgebrochen (ShouldProcess/WhatIf).' -EventID 9687 -Type Warning
        return
    }

    if (-not $SkipContextSwitch -and (Test-IsElevated) -and -not $script:MaintenanceForceCurrentContext) {
        # Spiel-Launcher gehoeren in den Benutzerkontext. Ein erhoeht
        # gestarteter Epic- oder Ubisoft-Client wuerde Dateien als
        # Administrator anlegen und Spiele spaeter erhoeht starten.
        $tempDirectory = Join-Path $env:TEMP ('WinMaintenance_Games_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDirectory -Force | Out-Null
        $childScript = Join-Path $tempDirectory 'update-games.ps1'
        $childLog = Join-Path $tempDirectory 'child.log'

        $moduleManifest = (Resolve-Path (Join-Path (Split-Path $PSScriptRoot -Parent) 'WinMaintenance.psd1')).Path
        $escapedManifest = $moduleManifest.Replace("'", "''")
        $escapedLogPath = $LogPath.Replace("'", "''")

        $childText = @"
`$ErrorActionPreference = 'Stop'
Import-Module '$escapedManifest' -Force
Update-GameLauncher -SkipContextSwitch -TimeoutMinutes $effectiveTimeout -LogPath '$escapedLogPath'
"@
        [IO.File]::WriteAllText($childScript, $childText, (New-Object Text.UTF8Encoding $true))

        try {
            $exitCode = Invoke-UnelevatedScript -ScriptPath $childScript -LogFile $childLog -TimeoutMinutes $effectiveTimeout
            if ($exitCode -ne 0) {
                $details = ''
                if (Test-Path -LiteralPath $childLog) {
                    $details = ((Get-Content -LiteralPath $childLog -Tail 20 -ErrorAction SilentlyContinue) -join [Environment]::NewLine)
                }
                throw "Spiele-Aktualisierung im Benutzerkontext fehlgeschlagen (Exit-Code $exitCode). $details"
            }
        }
        finally {
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }

        return
    }

    $stopwatch = Start-MaintenanceStep -Name $stepName
    Write-MaintenanceLogSection -Name $stepName -LogPath $LogPath | Out-Null

    $failures = @()

    try {
        "Reihenfolge: Steam, Ubisoft Connect, Epic Games Launcher, Rai Pal." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        "Zeitanteile: Steam $($plan.Steam) min, Ubisoft/Epic/Rai Pal je $($plan.Auxiliary) min, Reserve $($plan.Reserved) min." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        try {
            Update-SteamClient -TimeoutMinutes $plan.Steam -LogPath $LogPath
            'Steam: abgearbeitet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        catch {
            $failures += 'Steam'
            "Steam fehlgeschlagen: $($_.Exception.Message)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        try {
            Invoke-UbisoftConnectUpdate -TimeoutMinutes $plan.Auxiliary -LogPath $LogPath
            'Ubisoft Connect: abgearbeitet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        catch {
            $failures += 'Ubisoft Connect'
            "Ubisoft Connect fehlgeschlagen: $($_.Exception.Message)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        try {
            Invoke-EpicGamesLauncherUpdate -TimeoutMinutes $plan.Auxiliary -LogPath $LogPath
            'Epic Games Launcher: abgearbeitet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        catch {
            $failures += 'Epic Games Launcher'
            "Epic Games Launcher fehlgeschlagen: $($_.Exception.Message)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        try {
            Invoke-RaiPalUpdate -TimeoutMinutes $plan.Auxiliary -LogPath $LogPath
            'Rai Pal: abgearbeitet.' | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        catch {
            $failures += 'Rai Pal'
            "Rai Pal fehlgeschlagen: $($_.Exception.Message)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }

        "Spiele: Steam, Ubisoft Connect, Epic Games Launcher und Rai Pal abgearbeitet; $($failures.Count) fehlgeschlagen." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

        if ($failures.Count -gt 0) {
            throw "Spiele-Aktualisierung fuer folgende Anbieter fehlgeschlagen: $($failures -join ', ')"
        }

        Complete-MaintenanceStep -Name $stepName -Stopwatch $stopwatch -LogPath $LogPath
    }
    catch {
        Write-MaintenanceStepOutcome -Name $stepName -Status 'gescheitert' -Reason $_.Exception.Message -LogPath $LogPath
        Write-MaintenanceEvent -Message "Spiele-Aktualisierung Fehler: $($_.Exception.Message)" -EventID 9686 -Type Error
        throw
    }
}

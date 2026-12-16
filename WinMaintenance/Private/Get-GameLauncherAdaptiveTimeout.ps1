function Get-GameLauncherAdaptiveTimeout {
    <#
    .SYNOPSIS
        Erweitert das Zeitbudget des Schritts 'Spiele aktualisieren' bei
        realen Steam-Restdownloads.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die ausstehenden Steam-Apps
        (nur wenn Steam nicht laeuft und kein Spiel aktiv ist), berechnet
        daraus das adaptive Steam-Budget und erhoeht das Gesamtbudget des
        Schritts um die Differenz. Der bisherige Standardanteil fuer Steam
        wird nie verkleinert. Es gibt keine zusaetzliche Obergrenze.

    .PARAMETER TimeoutMinutes
        Konfiguriertes Gesamtbudget des Schritts in Minuten. 0 bedeutet: kein
        Watchdog; dann bleibt das Ergebnis 0.

    .EXAMPLE
        Get-GameLauncherAdaptiveTimeout -TimeoutMinutes 29

    .OUTPUTS
        PSCustomObject mit BaseTimeoutMinutes, EffectiveTimeoutMinutes,
        ExtraMinutes, BaseSteamMinutes, SteamMinutes, RemainingBytes und
        RemainingGigabytes.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [int]$TimeoutMinutes = 29
    )

    if ($TimeoutMinutes -le 0) {
        return [pscustomobject]@{
            BaseTimeoutMinutes = 0
            EffectiveTimeoutMinutes = 0
            ExtraMinutes = 0
            BaseSteamMinutes = 0
            SteamMinutes = 0
            RemainingBytes = [long]0
            RemainingGigabytes = 0.0
        }
    }

    $basePlan = Get-GameLauncherTimeoutPlan -TimeoutMinutes $TimeoutMinutes
    [long]$remainingBytes = 0
    $steamMinutes = $basePlan.Steam

    try {
        $installation = Get-SteamInstallation
        if ($null -ne $installation -and
            [int]$installation.RunningAppID -eq 0 -and
            -not [string]::IsNullOrWhiteSpace([string]$installation.AutoLoginUser)) {
            $steamRunning = @(Get-Process -Name 'steam' -ErrorAction SilentlyContinue)
            if ($steamRunning.Count -eq 0) {
                $apps = @(Get-SteamAppState -SteamPath $installation.SteamPath)
                $remainingBytes = Get-SteamRemainingDownloadSize -Apps $apps
                $steamMinutes = Get-SteamAdaptiveTimeout -RemainingBytes $remainingBytes -MinimumMinutes $basePlan.Steam
            }
        }
    }
    catch {
        Write-Verbose "Adaptives Spiel-Budget nicht ermittelbar: $($_.Exception.Message)"
    }

    # Get-GameLauncherTimeoutPlan haelt ausserhalb von Steam mindestens 20
    # Minuten fuer die fuenf Neben-Anbieter und die Reserve vor (15 + 5).
    $effectiveTimeout = [Math]::Max($TimeoutMinutes, $steamMinutes + 20)
    $effectivePlan = Get-GameLauncherTimeoutPlan -TimeoutMinutes $effectiveTimeout

    return [pscustomobject]@{
        BaseTimeoutMinutes = $TimeoutMinutes
        EffectiveTimeoutMinutes = $effectiveTimeout
        ExtraMinutes = $effectiveTimeout - $TimeoutMinutes
        BaseSteamMinutes = $basePlan.Steam
        SteamMinutes = $effectivePlan.Steam
        RemainingBytes = $remainingBytes
        RemainingGigabytes = [Math]::Round([double]$remainingBytes / 1000000000.0, 2)
    }
}

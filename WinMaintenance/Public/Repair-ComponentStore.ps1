function Repair-ComponentStore {
    <#
    .SYNOPSIS
        Repariert den Windows-Komponentenstore (WinSxS).

    .DESCRIPTION
        Ruft zunaechst 'DISM /Online /Cleanup-Image /ScanHealth' auf, um
        festzustellen, ob der Komponentenspeicher beschädigt und reparierbar
        ist. Nur bei einem reparierbaren Store folgt
        'DISM /Online /Cleanup-Image /RestoreHealth'. Ist der Store sauber,
        wird RestoreHealth uebersprungen; das spart eine unnoetige
        Reparatur und haelt den CBS-Stack kuerzer belegt.

        Das Ergebnis wird ins Tageslog geschrieben und optional als JSON
        gespeichert. Der Wartungslauf nutzt es fuer die Entscheidung, ob der
        zweite SFC-Durchlauf noetig ist.

    .PARAMETER ResultPath
        Optionaler Pfad fuer das ausgewertete Ergebnis (JSON).

    .EXAMPLE
        Repair-ComponentStore

    .EXAMPLE
        Repair-ComponentStore -ResultPath 'C:\Temp\dism-result.json'
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$ResultPath
    )

    try {
        $stopwatch = Start-MaintenanceStep -StepId 3 -Name 'DISM RestoreHealth'

        $proceed = $PSCmdlet.ShouldProcess('Komponentenstore', 'DISM /Online /Cleanup-Image /RestoreHealth')
        if ($proceed) {
            Write-MaintenanceLogSection -Name 'DISM RestoreHealth'

            $scanProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
            Write-MaintenanceLogSection -Name 'ScanHealth' | Out-Null
            $scanOutput = @(Write-NativeCommandOutput -FilePath (Resolve-SystemToolPath -Name 'DISM') `
                    -ArgumentList @('/Online', '/Cleanup-Image', '/ScanHealth') -PassThru)
            $scanExitCode = 0
            if (Test-Path variable:LASTEXITCODE) { $scanExitCode = [int]$LASTEXITCODE }
            $scanResult = Get-DismScanResult -Phase ScanHealth -Output $scanOutput -ExitCode $scanExitCode
            "DISM ScanHealth: $($scanResult.Status) (Exit-Code $scanExitCode). $($scanResult.Message)" |
                Write-MaintenanceLogOutput | Out-Null
            Write-MaintenanceStepOutcome -Name 'ScanHealth' -Status 'erledigt' -ElapsedSeconds $scanProgressWatch.Elapsed.TotalSeconds | Out-Null

            $finalResult = $null
            if ($scanResult.Status -eq 'Clean') {
                Write-MaintenanceLogSection -Name 'RestoreHealth' | Out-Null
                Write-MaintenanceStepOutcome -Name 'RestoreHealth' -Status 'uebersprungen' -Reason 'Komponentenspeicher ist sauber.' | Out-Null
                $finalResult = [pscustomobject]@{
                    Tool = 'DISM'
                    Phase = 'RestoreHealth'
                    Status = 'Clean'
                    Repaired = $false
                    ExitCode = $scanExitCode
                    ScanStatus = 'Clean'
                    RestoreStatus = 'Skipped'
                    Message = 'Komponentenspeicher ist sauber; RestoreHealth nicht noetig.'
                }
                'DISM RestoreHealth: uebersprungen, der Komponentenspeicher ist sauber.' |
                    Write-MaintenanceLogOutput | Out-Null
            }
            else {
                $restoreProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
                Write-MaintenanceLogSection -Name 'RestoreHealth' | Out-Null
                $restoreOutput = @(Write-NativeCommandOutput -FilePath (Resolve-SystemToolPath -Name 'DISM') `
                        -ArgumentList @('/Online', '/Cleanup-Image', '/RestoreHealth') -PassThru)
                $restoreExitCode = 0
                if (Test-Path variable:LASTEXITCODE) { $restoreExitCode = [int]$LASTEXITCODE }
                $restoreResult = Get-DismScanResult -Phase RestoreHealth -Output $restoreOutput -ExitCode $restoreExitCode

                $repaired = ($scanResult.Status -eq 'Repairable' -and $restoreResult.Status -eq 'Completed')
                $status = if ($repaired) { 'Repaired' } elseif ($restoreResult.Status -eq 'Completed') { 'Completed' } else { $restoreResult.Status }
                $message = if ($repaired) {
                    'Der Komponentenspeicher wurde erfolgreich repariert.'
                }
                elseif ($restoreResult.Status -eq 'Completed') {
                    'RestoreHealth wurde abgeschlossen; eine Reparatur ist nicht nachgewiesen.'
                }
                else {
                    $restoreResult.Message
                }

                $finalResult = [pscustomobject]@{
                    Tool = 'DISM'
                    Phase = 'RestoreHealth'
                    Status = $status
                    Repaired = $repaired
                    ExitCode = $restoreExitCode
                    ScanStatus = $scanResult.Status
                    RestoreStatus = $restoreResult.Status
                    Message = $message
                }
                "DISM RestoreHealth: $status (Repariert: $repaired, Exit-Code $restoreExitCode). $message" |
                    Write-MaintenanceLogOutput | Out-Null
                Write-MaintenanceStepOutcome -Name 'RestoreHealth' -Status 'erledigt' -ElapsedSeconds $restoreProgressWatch.Elapsed.TotalSeconds | Out-Null
            }

            if (-not [string]::IsNullOrWhiteSpace($ResultPath)) {
                try {
                    $finalResult | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $ResultPath -Encoding UTF8 -Force
                }
                catch {
                    "DISM-Ergebnis konnte nicht gespeichert werden: $($_.Exception.Message)" |
                        Write-MaintenanceLogOutput | Out-Null
                }
            }
        }

        if ($proceed) {
            Complete-MaintenanceStep -StepId 3 -Name 'DISM RestoreHealth' -Stopwatch $stopwatch
        }
        else {
            Complete-MaintenanceStep -StepId 3 -Name 'DISM RestoreHealth' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        Write-MaintenanceStepOutcome -Name 'DISM RestoreHealth' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "DISM Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 3 -Kind Error) -Type Error
        throw
    }
}

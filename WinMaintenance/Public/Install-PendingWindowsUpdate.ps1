function Install-PendingWindowsUpdate {
    <#
    .SYNOPSIS
        Installiert verfuegbare Windows-Updates.

    .DESCRIPTION
        Prueft zunaechst, ob das Modul PSWindowsUpdate die Befehle
        'Get-WindowsUpdate' und 'Install-WindowsUpdate' bereitstellt.
        Fehlt das Modul, wird der Unterpunkt Windows-Updates mit einer Warnung
        des Schritts 21 uebersprungen und der uebergeordnete Schritt vermerkt
        die Teilueberspringung in der Markerdatei; eine Nachinstallation ist
        nach Rueckfrage mit 'Install-Module PSWindowsUpdate -Scope CurrentUser'
        moeglich.

        Andernfalls werden die verfuegbaren Updates mit
        'Install-WindowsUpdate -AcceptAll' ohne automatischen Neustart
        installiert. Ist der Parameter 'IgnoreReboot' vorhanden, wird auch die
        Neustart-Rueckfrage unterdrueckt. Meldet PSWindowsUpdate nach einer
        erfolgreichen Installation einen Fehler (bekannt: NullReference-
        Exception in 2.2.1.5), prueft die Funktion erneut, ob noch Updates
        offen sind. Sind keine mehr vorhanden, gilt der Schritt mit einer
        Warnung als erledigt statt als gescheitert. Die Ausgabe wird in die
        Logdatei 'WinMaintenance_YYYY-MM-DD_HH-mm.log' im Benutzerprofil
        geschrieben.

    .EXAMPLE
        Install-PendingWindowsUpdate
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    $requiredCommands = @('Get-WindowsUpdate', 'Install-WindowsUpdate')
    $missingCommands = @()
    foreach ($commandName in $requiredCommands) {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            $missingCommands += $commandName
        }
    }

    if ($missingCommands.Count -gt 0) {
        $message = "PSWindowsUpdate fehlt (nicht gefunden: $($missingCommands -join ', ')). Windows-Updates uebersprungen. Installation nach Rueckfrage: Install-Module PSWindowsUpdate -Scope CurrentUser"
        Write-MaintenanceLogSection -Name 'Windows-Updates' | Out-Null
        Write-MaintenanceStepOutcome -Name 'Windows-Updates' -Status 'uebersprungen' -Reason $message
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 21 -Kind Warning) -Type Warning
        Add-MaintenanceStepCompletionMarker -Name 'Windows Update' -Partial -Reason 'Windows-Updates uebersprungen: PSWindowsUpdate fehlt'
        Write-Warning $message
        return
    }

    $updatesProgressWatch = $null
    try {
        $stopwatch = Start-MaintenanceStep -StepId 21 -Name 'Windows Update'

        $proceed = $PSCmdlet.ShouldProcess('Windows', 'verfuegbare Updates installieren')
        if ($proceed) {
            Write-MaintenanceLogSection -Name 'Windows Update'
            $updatesProgressWatch = [System.Diagnostics.Stopwatch]::StartNew()
            Write-MaintenanceLogSection -Name 'Windows-Updates' | Out-Null
            $updates = @(Get-WindowsUpdate)

            if ($updates.Count -eq 0) {
                'Keine Updates verfuegbar.' | Write-MaintenanceLogOutput
            }
            else {
                # PSWindowsUpdate 2.2.1.5 wirft nach erfolgreicher Installation
                # gelegentlich eine NullReferenceException (Lauf 11.12.2026:
                # KB5143579 war installiert, der Schritt galt aber als
                # gescheitert). Die Ausgabe wird deshalb zeilenweise
                # mitgeschrieben; nach dem Fehler entscheidet eine erneute
                # Abfrage, ob noch Updates offen sind.
                $installParameters = @{
                    AcceptAll = $true
                    AutoReboot = $false
                }
                $installCommand = Get-Command -Name Install-WindowsUpdate -ErrorAction SilentlyContinue
                $hasIgnoreReboot = $false
                if ($null -ne $installCommand) {
                    if ($installCommand.PSObject.Properties['Parameters'] -and $null -ne $installCommand.Parameters) {
                        $hasIgnoreReboot = $installCommand.Parameters.ContainsKey('IgnoreReboot')
                    }
                    elseif ($installCommand.PSObject.Properties['ParameterSets'] -and $null -ne $installCommand.ParameterSets) {
                        foreach ($parameterSet in $installCommand.ParameterSets) {
                            if (@($parameterSet.Parameters.Name) -contains 'IgnoreReboot') {
                                $hasIgnoreReboot = $true
                                break
                            }
                        }
                    }
                }
                if ($hasIgnoreReboot) {
                    $installParameters['IgnoreReboot'] = $true
                }

                $installLines = New-Object 'System.Collections.Generic.List[string]'
                $installError = $null
                try {
                    Install-WindowsUpdate @installParameters *>&1 | ForEach-Object {
                        $lineText = Format-MaintenanceUpdateOutput -InputObject $_
                        $installLines.Add($lineText)
                        $lineText | Write-MaintenanceLogOutput
                    }
                }
                catch {
                    $installError = $_
                }

                if ($null -ne $installError) {
                    $installText = ($installLines -join "`n")
                    $installedEvidence = ($installText -match '(?m)\bInstalled\b')
                    $knownNullReference = $false
                    $exceptionCandidate = $installError.Exception
                    while ($null -ne $exceptionCandidate) {
                        if ($exceptionCandidate -is [System.NullReferenceException]) {
                            $knownNullReference = $true
                            break
                        }
                        $exceptionCandidate = $exceptionCandidate.InnerException
                    }

                    if ($installedEvidence -or $knownNullReference) {
                        $remaining = @()
                        $recheckWorked = $false
                        try {
                            $remaining = @(Get-WindowsUpdate -ErrorAction Stop)
                            $recheckWorked = $true
                        }
                        catch {
                            Write-Verbose "Nachpruefung nach dem Windows-Update-Fehler nicht moeglich: $($_.Exception.Message)"
                        }

                        if ($recheckWorked -and $remaining.Count -eq 0) {
                            $message = "PSWindowsUpdate meldete nach der Installation einen Fehler ($($installError.Exception.Message)); es sind keine Updates mehr offen. Schritt gilt als erledigt."
                            $message | Write-MaintenanceLogOutput
                            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 21 -Kind Warning) -Type Warning
                            Write-Warning $message
                        }
                        else {
                            throw $installError
                        }
                    }
                    else {
                        throw $installError
                    }
                }
            }
        }

        if ($proceed) {
            Write-MaintenanceStepOutcome -Name 'Windows-Updates' -Status 'erledigt' -ElapsedSeconds $updatesProgressWatch.Elapsed.TotalSeconds | Out-Null
            Complete-MaintenanceStep -StepId 21 -Name 'Windows Update' -Stopwatch $stopwatch
        }
        else {
            Write-MaintenanceStepOutcome -Name 'Windows-Updates' -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).' | Out-Null
            Complete-MaintenanceStep -StepId 21 -Name 'Windows Update' -Stopwatch $stopwatch -Status 'abgebrochen' -Reason 'Vom Benutzer abgebrochen (ShouldProcess/WhatIf).'
        }
    }
    catch {
        if ($null -ne $updatesProgressWatch) {
            Write-MaintenanceStepOutcome -Name 'Windows-Updates' -Status 'gescheitert' -Reason $_.Exception.Message -ElapsedSeconds $updatesProgressWatch.Elapsed.TotalSeconds | Out-Null
        }
        Write-MaintenanceStepOutcome -Name 'Windows Update' -Status 'gescheitert' -Reason $_.Exception.Message
        Write-MaintenanceEvent -Message "Windows Update Fehler: $($_.Exception.Message)" -EventID (Get-MaintenanceStepEventId -StepId 21 -Kind Error) -Type Error
        throw
    }
}

function Get-StoreExternalApplicationPlan {
    <#
    .SYNOPSIS
        Ermittelt die Store-fremden Anwendungen mit Update fuer den erhoehten Schritt.

    .DESCRIPTION
        Laeuft im Benutzerkontext, weil die Store-CLI dort arbeitet. Fuehrt
        'store updates' aus, liest den Abschnitt "External application
        updates available" und speichert nur die Anwendungsnamen als
        Plan (eine Zeile je Anwendung, UTF-8). Installiert wird hier nichts.

        Der Plan wird anschliessend von Update-StoreExternalApplication im
        bereits erhoehten Hauptlauf gelesen. So entsteht keine zusaetzliche
        UAC-Abfrage waehrend des Laufs.

    .PARAMETER OutputPath
        Zieldatei fuer den Plan.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe wird die Logdatei verwendet.

    .EXAMPLE
        Get-StoreExternalApplicationPlan -OutputPath "$env:TEMP\plan.txt"
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$OutputPath,

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $names = @()
    $storeCommand = Get-Command -Name 'store.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $storeCommand) {
        $message = 'Store-CLI (store.exe) nicht verfuegbar - Store-fremde Anwendungen nicht geprueft.'
        $message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 21 -Kind Warning) -Type Warning
        Write-Warning $message
    }
    else {
        $storePath = if ($storeCommand.CommandType -eq 'Application') { $storeCommand.Source } else { $storeCommand.Name }

        # Aktualisiert sich der Microsoft Store selbst, beendet der
        # Store-Neustart die CLI mit 0xC000013A. Die Suche wird nach kurzer
        # Wartezeit bis zu dreimal wiederholt.
        $statusControlCExit = -1073741510
        $scan = $null
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            $scan = Invoke-StoreCliCommand -FilePath $storePath -ArgumentList @('updates') -TimeoutSeconds 60
            if ($scan.ExitCode -ne $statusControlCExit -or $attempt -eq 3) {
                break
            }
            "Store-Suche wurde beim Store-Neustart beendet (0xC000013A); neuer Versuch nach 10 Sekunden ($attempt/3)." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Start-Sleep -Seconds 10
        }

        (Remove-StoreCliInteractivePrompt -Output $scan.Output) | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        if ($scan.Output -match 'Failed to read input in non-interactive mode') {
            'Hinweis: Die Store-CLI kann im nicht-interaktiven Betrieb nicht nach einer Installation fragen; die Liste ist vollstaendig (Exit-Code 0).' |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        if ($scan.ExitCode -ne 0) {
            $message = "Store-Suche fuer Store-fremde Anwendungen fehlgeschlagen (Exit-Code $($scan.ExitCode))."
            $message | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
            Write-MaintenanceEvent -Message $message -EventID (Get-MaintenanceStepEventId -StepId 21 -Kind Warning) -Type Warning
            Write-Warning $message
        }
        else {
            $names = @(Get-StoreExternalApplicationName -Output $scan.Output)
        }
    }

    "Store-fremde Anwendungen mit Update: $($names.Count)" | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
    [IO.File]::WriteAllLines($OutputPath, [string[]]$names, (New-Object Text.UTF8Encoding $true))
}

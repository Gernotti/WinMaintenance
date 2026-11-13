function Start-VirtualBoxService {
    <#
    .SYNOPSIS
        Macht den VirtualBox-Dienst VBoxSDS fuer den Wartungsschritt nutzbar.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. VBoxManage (und damit die Pruefung
        laufender Maschinen sowie die Extension-Pack-Installation) benoetigt
        den Dienst 'VBoxSDS'. Ist der Dienst deaktiviert, kann er nicht
        gestartet werden; die Funktion stellt ihn dann auf 'Manuell' und
        startet ihn.

        Der urspruengliche Zustand wird im zurueckgegebenen Objekt festgehalten,
        damit 'Stop-VirtualBoxService' ihn am Ende des Schritts wiederherstellen
        kann.

        Ein fehlender oder nicht startbarer Dienst ist kein Fehler: Die
        Funktion protokolliert das und liefert den Zustand 'Found = $false'.

    .PARAMETER ServiceName
        Name des Dienstes (Standard 'VBoxSDS').

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe.

    .OUTPUTS
        PSCustomObject mit ServiceName, Found, OriginalStartMode,
        StartModeChanged und Started.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    [CmdletBinding()]
    param(
        [string]$ServiceName = 'VBoxSDS',

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $state = [pscustomobject]@{
        ServiceName = $ServiceName
        Found = $false
        OriginalStartMode = $null
        StartModeChanged = $false
        Started = $false
    }

    $service = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $service) {
        "Dienst '$ServiceName' nicht gefunden - VirtualBox-Dienst bleibt unveraendert." |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        return $state
    }
    $state.Found = $true

    # Startmodus aus der Registrierung: 2 = Automatisch, 3 = Manuell, 4 = Deaktiviert.
    $startMode = 'Unbekannt'
    $serviceKey = "HKLM:\SYSTEM\CurrentControlSet\Services\$ServiceName"
    $item = Get-ItemProperty -Path $serviceKey -Name 'Start' -ErrorAction SilentlyContinue
    if ($null -ne $item -and $item.PSObject.Properties['Start']) {
        switch ([int]$item.Start) {
            2 { $startMode = 'Automatisch' }
            3 { $startMode = 'Manuell' }
            4 { $startMode = 'Deaktiviert' }
        }
    }
    $state.OriginalStartMode = $startMode

    "Dienst '$ServiceName': Status $($service.Status), Startmodus $startMode." |
        Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null

    if ($startMode -eq 'Deaktiviert') {
        try {
            Set-Service -Name $ServiceName -StartupType Manual -ErrorAction Stop
            $state.StartModeChanged = $true
            "Dienst '$ServiceName' von 'Deaktiviert' auf 'Manuell' gestellt." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        catch {
            "Dienst '$ServiceName' konnte nicht auf 'Manuell' gestellt werden: $($_.Exception.Message)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
    }

    if ($service.Status -ne 'Running') {
        try {
            Start-Service -Name $ServiceName -ErrorAction Stop
            $state.Started = $true
            "Dienst '$ServiceName' gestartet." |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
        catch {
            "Dienst '$ServiceName' konnte nicht gestartet werden: $($_.Exception.Message)" |
                Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
        }
    }

    return $state
}

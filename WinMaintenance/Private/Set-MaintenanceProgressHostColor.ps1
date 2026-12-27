function Set-MaintenanceProgressHostColor {
    <#
    .SYNOPSIS
        Faerbt die klassische Fortschrittsanzeige und stellt die Farben wieder her.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. In der klassischen Fortschritts-
        anzeige (Windows PowerShell 5.1 und PowerShell 7 mit Ansicht Classic)
        faerbt Write-Progress die gesamte Fortschrittsflaeche ueber
        $Host.PrivateData.ProgressForegroundColor und
        ProgressBackgroundColor einheitlich. Rot wird weiss auf Rot, Magenta
        (PowerShell 7) weiss auf Dunkelviolett, Cyan (Windows PowerShell 5.1)
        schwarz auf Cyan dargestellt. Alle Farben stammen direkt aus der
        gueltigen ConsoleColor-Palette; eine Aenderung der Konsolen-Farbtabelle
        ist nicht erforderlich. Nicht-Konsolenhosts und Tests mit eigenem
        PrivateData bleiben bei den Host-Farben. Die Originalfarben werden
        beim ersten Eingriff im Fortschrittszustand gespeichert und bei 'None'
        exakt wiederhergestellt.

    .PARAMETER State
        Fortschrittszustand ($script:ProgressState) mit den gespeicherten
        Originalfarben.

    .PARAMETER Color
        None (Originalfarben), Red, Magenta oder Cyan.

    .PARAMETER PrivateData
        Optionales Host-Objekt mit ProgressForegroundColor und
        ProgressBackgroundColor; fuer Tests. Ohne Angabe $Host.PrivateData.

    .EXAMPLE
        Set-MaintenanceProgressHostColor -State $script:ProgressState -Color 'Red'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Aendert nur die Hostdarstellung der Fortschrittsanzeige im laufenden Prozess; keine Systemaenderung.')]
    [CmdletBinding()]
    param(
        $State = $null,

        [ValidateSet('None', 'Red', 'Magenta', 'Cyan')]
        [string]$Color = 'None',

        $PrivateData = $null
    )

    if ($null -eq $State) { return }

    foreach ($propertyName in @('ClassicHostColorsSaved', 'OriginalProgressForegroundColor', 'OriginalProgressBackgroundColor')) {
        if ($null -eq $State.PSObject.Properties[$propertyName]) {
            $defaultValue = if ($propertyName -eq 'ClassicHostColorsSaved') { $false } else { $null }
            $State | Add-Member -NotePropertyName $propertyName -NotePropertyValue $defaultValue
        }
    }

    if ($null -eq $PrivateData) {
        try {
            $PrivateData = $Host.PrivateData
        }
        catch {
            Write-Verbose "Host-PrivateData nicht verfuegbar: $($_.Exception.Message)"
            return
        }
    }
    if ($null -eq $PrivateData) { return }
    if ($null -eq $PrivateData.PSObject.Properties['ProgressForegroundColor'] -or
        $null -eq $PrivateData.PSObject.Properties['ProgressBackgroundColor']) {
        return
    }

    try {
        if ($Color -eq 'None') {
            if ($State.ClassicHostColorsSaved) {
                $PrivateData.ProgressForegroundColor = $State.OriginalProgressForegroundColor
                $PrivateData.ProgressBackgroundColor = $State.OriginalProgressBackgroundColor
                $State.ClassicHostColorsSaved = $false
            }
            return
        }

        if (-not $State.ClassicHostColorsSaved) {
            $State.OriginalProgressForegroundColor = $PrivateData.ProgressForegroundColor
            $State.OriginalProgressBackgroundColor = $PrivateData.ProgressBackgroundColor
            $State.ClassicHostColorsSaved = $true
        }

        if ($Color -eq 'Red') {
            $PrivateData.ProgressForegroundColor = [System.ConsoleColor]::White
            $PrivateData.ProgressBackgroundColor = [System.ConsoleColor]::Red
        }
        elseif ($Color -eq 'Magenta') {
            $PrivateData.ProgressForegroundColor = [System.ConsoleColor]::White
            $PrivateData.ProgressBackgroundColor = [System.ConsoleColor]::DarkMagenta
        }
        elseif ($Color -eq 'Cyan') {
            $PrivateData.ProgressForegroundColor = [System.ConsoleColor]::Black
            $PrivateData.ProgressBackgroundColor = [System.ConsoleColor]::Cyan
        }
    }
    catch {
        Write-Verbose "Fortschrittsfarben nicht setzbar: $($_.Exception.Message)"
    }
}

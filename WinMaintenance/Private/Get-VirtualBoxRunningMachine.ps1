function Get-VirtualBoxRunningMachine {
    <#
    .SYNOPSIS
        Liefert die Namen der laufenden virtuellen Maschinen.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ruft 'VBoxManage list runningvms'
        auf und liest die Namen der laufenden Maschinen.

        Rueckgabe:
          - leeres Array: keine Maschine laeuft
          - Namen: laufende Maschinen vorhanden
          - $null: Zustand unbekannt (VBoxManage fehlt oder antwortet nicht)

        Ein Update der Basisinstallation waehrend einer laufenden Maschine
        ist nicht moeglich; der Aufrufer ueberspringt dann den Schritt.

        Bei einem Fehlschlag wiederholt 'Invoke-VirtualBoxManageQuery' den
        Aufruf einmal und schreibt die Fehlerausgabe ins Log; sonst bliebe
        unsichtbar, warum VBoxManage nicht antwortet.

    .PARAMETER VBoxManagePath
        Vollstaendiger Pfad zu VBoxManage.exe.

    .PARAMETER LogPath
        Zieldatei fuer die Fehlerausgabe von VBoxManage.

    .PARAMETER RetryCount
        Anzahl der Versuche insgesamt (Standard 2).

    .PARAMETER RetryDelaySeconds
        Wartezeit zwischen zwei Versuchen in Sekunden (Standard 1).

    .EXAMPLE
        Get-VirtualBoxRunningMachine -VBoxManagePath 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe'

    .OUTPUTS
        String[] oder $null.
    #>
    [CmdletBinding()]
    param(
        [string]$VBoxManagePath,

        [string]$LogPath,

        [int]$RetryCount = 2,

        [int]$RetryDelaySeconds = 1
    )

    if ([string]::IsNullOrWhiteSpace($VBoxManagePath)) {
        return $null
    }
    if (-not (Test-Path -LiteralPath $VBoxManagePath)) {
        return $null
    }

    $query = Invoke-VirtualBoxManageQuery -VBoxManagePath $VBoxManagePath -Arguments @('list', 'runningvms') -LogPath $LogPath -RetryCount $RetryCount -RetryDelaySeconds $RetryDelaySeconds
    if (-not $query.Success) {
        return $null
    }

    $names = @(
        foreach ($line in ($query.Output -split "`r?`n")) {
            if ($line -match '^"(.+)"\s+\{') {
                $Matches[1]
            }
        }
    )

    # Das Komma verhindert, dass PowerShell ein leeres Array beim Zurueckgeben
    # aufloest: Ohne es waere "keine Maschine laeuft" ($null) nicht von
    # "Zustand unbekannt" zu unterscheiden.
    return , $names
}

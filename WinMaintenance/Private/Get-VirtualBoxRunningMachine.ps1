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

    .PARAMETER VBoxManagePath
        Vollstaendiger Pfad zu VBoxManage.exe.

    .EXAMPLE
        Get-VirtualBoxRunningMachine -VBoxManagePath 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe'

    .OUTPUTS
        String[] oder $null.
    #>
    [CmdletBinding()]
    param(
        [string]$VBoxManagePath
    )

    if ([string]::IsNullOrWhiteSpace($VBoxManagePath)) {
        return $null
    }
    if (-not (Test-Path -LiteralPath $VBoxManagePath)) {
        return $null
    }

    try {
        $output = (& $VBoxManagePath list runningvms 2>&1 | Out-String)
    }
    catch {
        return $null
    }

    $exitCode = 0
    if (Test-Path -LiteralPath variable:LASTEXITCODE) {
        $exitCode = $LASTEXITCODE
    }
    if ($exitCode -ne 0) {
        return $null
    }

    $names = @(
        foreach ($line in ($output -split "`r?`n")) {
            if ($line -match '^"(.+)"\s+\{') {
                $Matches[1]
            }
        }
    )

    return $names
}

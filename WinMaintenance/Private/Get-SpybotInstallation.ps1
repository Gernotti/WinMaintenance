function Get-SpybotInstallation {
    <#
    .SYNOPSIS
        Ermittelt die installierte Spybot-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sucht den Eintrag 'Spybot - Search
        & Destroy' in den Deinstallationseintraegen (64 und 32 Bit) und
        prueft, ob 'SDUpdateCmd.exe' und 'SDScan.exe' im Installations-
        verzeichnis liegen. Fehlt der Registrierungseintrag, werden die
        Standardverzeichnisse geprueft.

        Nur diese beiden Werkzeuge werden benoetigt: Das Signaturupdate laeuft
        ueber SDUpdateCmd.exe, Scan und Bereinigung ueber
        'SDScan.exe /scan /autoclean'. SDCleaner.exe, SDScanCmd.exe und die
        Auftragsdatei 'cleaningInstructions.xml' werden nicht mehr verwendet.

        Liefert $null, wenn Spybot nicht installiert ist.

    .EXAMPLE
        Get-SpybotInstallation

    .OUTPUTS
        PSCustomObject mit Version, InstallDir, UpdateCommand und ScanCommand
        oder $null.
    #>
    [CmdletBinding()]
    param()

    # Test-Schalter fuer Integrationstests: harmlose Cmdlet-Namen, die der
    # Test-Wrapper als Funktionen bereitstellt.
    if ($env:WINMAINTENANCE_TEST_SPYBOT -eq '1') {
        return [pscustomobject]@{
            Version = '2.9.85.5'
            InstallDir = 'C:\WinMaintenanceTest\SpybotSD2'
            UpdateCommand = 'SDUpdateCmd.exe'
            ScanCommand = 'SDScan.exe'
        }
    }

    $candidateDirectories = @()
    $uninstallRoots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    foreach ($root in $uninstallRoots) {
        $entries = @(Get-ItemProperty -Path $root -ErrorAction SilentlyContinue)
        foreach ($entry in $entries) {
            if ($null -eq $entry) {
                continue
            }
            if (-not $entry.PSObject.Properties['DisplayName']) {
                continue
            }

            $displayName = [string]$entry.DisplayName
            if ($displayName -notlike 'Spybot*') {
                continue
            }

            $version = $null
            if ($entry.PSObject.Properties['DisplayVersion']) {
                $version = [string]$entry.DisplayVersion
            }

            $installDir = $null
            if ($entry.PSObject.Properties['InstallLocation']) {
                $installDir = [string]$entry.InstallLocation
            }

            if (-not [string]::IsNullOrWhiteSpace($installDir)) {
                $candidateDirectories += [pscustomobject]@{
                    Path = $installDir.TrimEnd('\')
                    Version = $version
                }
            }
        }
    }

    # Standardverzeichnisse als Rueckfall.
    foreach ($defaultPath in @(
            'C:\Program Files (x86)\SpybotSD2',
            'C:\Program Files\SpybotSD2')) {
        $candidateDirectories += [pscustomobject]@{
            Path = $defaultPath
            Version = $null
        }
    }

    foreach ($candidate in $candidateDirectories) {
        $updateCommand = Join-Path $candidate.Path 'SDUpdateCmd.exe'
        $scanCommand = Join-Path $candidate.Path 'SDScan.exe'
        if (-not (Test-Path -LiteralPath $updateCommand)) {
            continue
        }
        if (-not (Test-Path -LiteralPath $scanCommand)) {
            continue
        }

        return [pscustomobject]@{
            Version = $candidate.Version
            InstallDir = $candidate.Path
            UpdateCommand = $updateCommand
            ScanCommand = $scanCommand
        }
    }

    return $null
}

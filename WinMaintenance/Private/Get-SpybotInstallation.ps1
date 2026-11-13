function Get-SpybotInstallation {
    <#
    .SYNOPSIS
        Ermittelt die installierte Spybot-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sucht den Eintrag 'Spybot - Search
        & Destroy' in den Deinstallationseintraegen (64 und 32 Bit) und
        prueft, ob 'SDUpdateCmd.exe', 'SDScan.exe' und 'SDCleaner.exe' im
        Installations- verzeichnis liegen. Fehlt der Registrierungseintrag,
        werden die Standardverzeichnisse geprueft.

        Zusaetzlich werden 'SDScanCmd.exe' (erstellt den Bereinigungsauftrag)
        und der Pfad des Bereinigungsauftrags ermittelt; letzterer laesst sich
        in 'SDScanCmd.ini' unter [Results] CleanerFileLocation aendern.

        Liefert $null, wenn Spybot nicht installiert ist.

    .EXAMPLE
        Get-SpybotInstallation

    .OUTPUTS
        PSCustomObject mit Version, InstallDir, UpdateCommand, ScanCommand,
        ScanCmdCommand, CleanerCommand und CleaningInstructionsFile oder $null.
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
            ScanCmdCommand = 'SDScanCmd.exe'
            CleanerCommand = 'SDCleaner.exe'
            CleaningInstructionsFile = (Join-Path ([IO.Path]::GetTempPath()) 'WinMaintenanceTest_cleaningInstructions.xml')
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
        $scanCmdCommand = Join-Path $candidate.Path 'SDScanCmd.exe'
        $cleanerCommand = Join-Path $candidate.Path 'SDCleaner.exe'
        if (-not (Test-Path -LiteralPath $updateCommand)) {
            continue
        }
        if (-not (Test-Path -LiteralPath $scanCommand)) {
            continue
        }

        # SDScanCmd.exe legt den Bereinigungsauftrag ab; der Pfad laesst sich
        # in 'SDScanCmd.ini' unter [Results] CleanerFileLocation aendern.
        $cleaningInstructionsFile = Join-Path $candidate.Path 'cleaningInstructions.xml'
        $iniPath = Join-Path $candidate.Path 'SDScanCmd.ini'
        if (Test-Path -LiteralPath $iniPath) {
            $treffer = Select-String -LiteralPath $iniPath -Pattern '^\s*CleanerFileLocation\s*=\s*(.+?)\s*$' -ErrorAction SilentlyContinue |
                Select-Object -First 1
            if ($null -ne $treffer -and $treffer.Matches.Count -gt 0) {
                $wert = $treffer.Matches[0].Groups[1].Value.Trim()
                if (-not [string]::IsNullOrWhiteSpace($wert)) { $cleaningInstructionsFile = $wert }
            }
        }

        return [pscustomobject]@{
            Version = $candidate.Version
            InstallDir = $candidate.Path
            UpdateCommand = $updateCommand
            ScanCommand = $scanCommand
            ScanCmdCommand = $scanCmdCommand
            CleanerCommand = $cleanerCommand
            CleaningInstructionsFile = $cleaningInstructionsFile
        }
    }

    return $null
}

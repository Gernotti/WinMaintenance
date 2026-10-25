@{
    # Hauptmodul, das beim Import geladen wird
    RootModule = 'WinMaintenance.psm1'

    # Semantische Versionierung (MAJOR.MINOR.PATCH)
    ModuleVersion = '0.2.2'

    # Eindeutige ID des Moduls (nicht aendern)
    GUID = 'b0a68559-db4f-45ea-aeae-2fa1c117e215'

    Author = 'Michael Erfurth'
    CompanyName = ''
    Copyright = '(c) 2026 Michael Erfurth. Alle Rechte vorbehalten.'
    Description = 'Windows-Wartungsfunktionen: SFC/DISM-Reparatur, Datentraegerbereinigung, Paket-Updates, EventLog-Logging.'

    # Mindestversion von PowerShell
    PowerShellVersion = '5.1'

    # Exportierte Funktionen (Public\*.ps1). Jede neue Public-Funktion hier eintragen.
    FunctionsToExport = @(
        'Invoke-SfcScan',
        'Repair-ComponentStore',
        'Invoke-DiskCleanup',
        'Optimize-Drive',
        'Update-ChocolateyPackage',
        'Update-CondaPackage',
        'Invoke-DefenderMaintenance',
        'Install-PendingWindowsUpdate',
        'Update-StoreApplication',
        'Start-WindowsMaintenance',
        'Stop-WindowsMaintenance'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()

    PrivateData = @{
        PSData = @{
            Tags = @('Windows', 'Maintenance', 'SFC', 'DISM', 'Cleanup')
            LicenseUri = ''
            ProjectUri = ''
            ReleaseNotes = '0.2.2 - Optimize-Drive ordnet Volumes ueber Get-Partition/Get-PhysicalDisk zu, defragmentiert nur HDDs, fuehrt auf SSDs einen Retrim aus und verarbeitet nur unterstuetzte Dateisysteme (NTFS, ReFS, FAT, FAT32, exFAT).'
        }
    }
}

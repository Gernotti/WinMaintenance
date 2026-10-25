@{
    # Hauptmodul, das beim Import geladen wird
    RootModule = 'WinMaintenance.psm1'

    # Semantische Versionierung (MAJOR.MINOR.PATCH)
    ModuleVersion = '0.2.1'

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
            ReleaseNotes = '0.2.1 - Install-PendingWindowsUpdate prueft die Verfuegbarkeit von PSWindowsUpdate und ueberspringt den Schritt sonst mit Warnung (EventID 9920); windows_update.log wird auch ohne Updates geschrieben.'
        }
    }
}

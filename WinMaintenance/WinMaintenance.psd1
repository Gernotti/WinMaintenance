@{
    # Hauptmodul, das beim Import geladen wird
    RootModule = 'WinMaintenance.psm1'

    # Semantische Versionierung (MAJOR.MINOR.PATCH)
    ModuleVersion = '0.5.1'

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
            ReleaseNotes = '0.5.1 - Logdatei wird als UTF-8 (mit BOM) geschrieben; bestehende UTF-16-Tageslogs werden beim Sitzungsstart konvertiert. 0.5.0 - Logausgabe in einer Tagesdatei WinMaintenance_YYYY-MM-DD.log im Benutzerprofil. 0.4.1 - Store/Abschluss im Benutzerkontext. 0.4.0 - Selbst-Erhoehung per UAC.'
        }
    }
}

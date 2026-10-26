@{
    # Hauptmodul, das beim Import geladen wird
    RootModule = 'WinMaintenance.psm1'

    # Semantische Versionierung (MAJOR.MINOR.PATCH)
    ModuleVersion = '0.10.0'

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
        'Update-CliTool',
        'Update-CondaPackage',
        'Clear-DevCache',
        'Invoke-DefenderMaintenance',
        'Install-PendingWindowsUpdate',
        'Confirm-WslSudoCredential',
        'Update-WslDistribution',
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
            ReleaseNotes = '0.10.0 - Neuer Schritt Ubuntu-Update (WSL): apt-get in der WSL-Distribution, sudo-Passwort DPAPI-verschluesselt in .secrets (gitignored), Prompt als Fallback; Exit-Codes neu 1-13, 14 = Erhoehung abgebrochen. 0.9.0 - Ablauf neu geordnet (Bereinigung zuerst, Windows Update vor Defender); Exit-Code = Schrittposition. 0.8.0 - Update-CliTool. 0.7.0 - Clear-DevCache. 0.6.3 - Tageslogdatei wird archiviert. 0.6.2 - Statuszeile je Schritt. 0.6.1 - Logausgabe bereinigt. 0.6.0 - Erweitertes Conda-Update. 0.5.1 - UTF-8-Logdatei. 0.5.0 - Tageslogdatei. 0.4.1 - Store/Abschluss im Benutzerkontext. 0.4.0 - Selbst-Erhoehung per UAC.'
        }
    }
}

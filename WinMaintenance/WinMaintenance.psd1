@{
    # Hauptmodul, das beim Import geladen wird
    RootModule = 'WinMaintenance.psm1'

    # Semantische Versionierung (MAJOR.MINOR.PATCH)
    ModuleVersion = '0.27.1'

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
        'Clear-TempDirectory',
        'Clear-WindowsUpdateCache',
        'Optimize-Drive',
        'Update-ChocolateyPackage',
        'Remove-Bloatware',
        'Update-MikTexPackage',
        'Update-JavaRuntime',
        'Update-VirtualBox',
        'Update-CliTool',
        'Update-CondaPackage',
        'Clear-DevCache',
        'Invoke-DefenderMaintenance',
        'Update-Spybot',
        'Install-PendingWindowsUpdate',
        'Confirm-WslSudoCredential',
        'Update-WslDistribution',
        'Update-StoreApplication',
        'Get-StoreExternalApplicationPlan',
        'Update-StoreExternalApplication',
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
            ReleaseNotes = '0.27.1 - TUI: Die Zeichenfunktionen (New-Seg, New-Row, New-RowSegs, Render-Screen) lagen nach dem Auslagern der Zustandslogik in keiner Datei mehr vor; die Anzeige blieb daher leer, waehrend Enter und Escape weiter reagierten. Sie stehen jetzt in TUI/TUI.Render.ps1, der Bildaufbau ist als Build-TuiRows ohne Konsolenzugriff testbar, und Ueberlaengen werden auf die Fensterbreite gekuerzt (kein Umbruch). Neue Tests pruefen den Aufbau und dass TUI.ps1 nur definierte Funktionen aufruft. 0.27.0 - Spybot: Der System-Scan laeuft jetzt ueber SDScan.exe (/scan /silent /taskbarhide /autoclose); SDScanCmd.exe erwies sich auf dem Referenzsystem als unbrauchbar (mit /fixall nach ueber 78 Minuten ohne Ergebnis, ohne Fix in 40 Sekunden ohne Funde). Die Funde loest SDCleaner.exe (/autoclean). Scan und Bereinigung haben eigene Zeitlimits (30/5 Minuten), der Schritt-Timeout steigt auf 50 Minuten. Neu: Get-SpybotScanReport und Write-SpybotScanReport protokollieren jeden Fund mit Produkt, Punkt, Art und Ergebnis. TUI: Zustands- und Tastenlogik in TUI.State.ps1 ausgelagert, Unteroptionen ueber die Schritt-Id aufgeloest und mit Pester-Tests abgesichert. VirtualBox: Extension-Pack-Download weicht auf den Dateinamen mit Build-Nummer aus, wenn der Standardname nicht ausgeliefert wird. 0.26.0 - Spybot: Der Schritt ist jetzt ein Update-Schritt (frueher Invoke-SpybotScan, jetzt Update-Spybot). Der System-Scan mit Bereinigung der Funde ist eine TUI-Unteroption (Standard aus); die Hauptoption aktualisiert nur Signaturen und Programm. Der Scan laeuft mit /fixall und protokolliert die Bereinigung samt Exit-Code; Funde melden EventID 9652. 0.25.1 - VirtualBox: Ein deaktivierter Dienst VBoxSDS wird fuer die Dauer des Schritts auf Manuell gestellt und gestartet; am Ende wird er gestoppt und wieder deaktiviert. Ein bereits laufender Dienst bleibt unangetastet. 0.25.0 - Neue Wartungsschritte: Update-VirtualBox (winget-Upgrade der Basisinstallation, Extension Pack mit SHA256-Pruefung und automatischer Lizenzannahme, Skip bei laufenden VMs) und Invoke-SpybotScan (Signaturupdate, Scan mit /fixall, Auswertung der Spybot-Exit-Codes 0/2/4/6). Beide Schritte sind in der TUI abwaehlbar und ueber die JSON-Konfiguration steuerbar; der Store-Schritt ist dadurch Exit-Code 18. 0.23.0 - Microsoft Store: neue Unteroption "Store-fremde Anwendungen selbst aktualisieren" (TUI, Schritt 16). Die Store-CLI meldet Anwendungen wie KeePassXC nur als extern und installiert sie nicht. Neue oeffentliche Funktion Update-StoreExternalApplication aktualisiert bekannte Anwendungen ueber winget (Quelle winget, nicht msstore). Aktualisiert wird nur bei einem Installationsort unterhalb von Program Files bzw. Program Files (x86); der Installationsort wird vor und nach dem Update geprueft. Fehler sind Warnungen (9911) und veraendern den Exit-Code des Store-Schritts nicht. 0.22.7 - Store-Updates: Suchauswertung an das echte Store-CLI-Format angepasst (Kopfzeile mit Linienzeichnungszeichen und CR-Enden); installierbarer Store-Anteil (Store-managed) steuert Installationslimit und Watchdog; verbleibende externe Anwendungen (z. B. KeePassXC) melden Warnung 9911 statt Fehler. 0.22.6 - TUI umbenannt von TUI-Mockups/TUI-Mockup.ps1 nach TUI/TUI.ps1; Mockup-Hinweis in der Abschlussmeldung entfernt (Wartung wird nun tatsaechlich gestartet). 0.22.5 - TUI: Abgewaehlte Unteroptionen werden optisch abgedunkelt (DarkGray), analog zu abgewaehlten Hauptpunkten. 0.22.4 - TUI: Die Java-Unteroption "zum Updaten forciert beenden" ist logisch an den Java-Updates-Hauptpunkt gekoppelt. Wird Java-Updates abgewaehlt, wird die Unteroption automatisch deaktiviert und kann erst wieder aktiviert werden, wenn der Hauptpunkt aktiviert ist. 0.22.3 - Microsoft Store: store.exe statt der eingeschraenkten winget-msstore-Suche. Dynamischer Installations-Watchdog: 2 Minuten plus 3 Minuten je gefundenem Update; aeusseres Budget 4 Minuten plus 3 Minuten je Update, auch im Task Scheduler. Ungefilterte Suche, begrenzte nichtinteraktive Installation, Nachkontrolle und Appx-Versionsvergleich; keine Updates und unbestaetigte Ergebnisse werden nicht mehr als Aktualisierung verbucht. Fehlende Store-CLI: Warnung 9911, native Fehler: EventID 9910 und Schritt-Code 16. Interaktives TUI zur Schrittauswahl (Cursor/Leertaste/Enter, 10-Sekunden-Countdown, F2 nur speichern, Esc bricht ab): Konfiguration als JSON neben dem Hauptskript, deaktivierte Schritte werden uebersprungen, gewaehlte Watchdog-Timeouts beruecksichtigt, WSL-Passwortabfrage vor dem TUI. 0.22.0 - Java-Updates: neue oeffentliche Funktion Update-JavaRuntime aktualisiert Oracle JRE 8 getrennt fuer x64 und x86 ueber winget. Ermittlung ueber die JavaSoft-Registrierung, Verfuegbarkeit ueber die Oracle-Baseline und winget-Exit-Code -1978335189 (kein Update). Laufende Java-Prozesse der JRE-8-Installationen (z. B. JDownloader) fuehren im Standardlauf zu einem Skip mit Warnung; -StopJavaProcesses beendet sie vorab. JAVA_HOME wird nur nachgezogen, wenn es auf die aktualisierte JRE-8-Installation zeigt (Temurin bleibt unveraendert). Neuer Wartungsschritt 9 nach MiKTeX mit 7-Minuten-Watchdog; Exit-Codes der Folgeschritte verschieben sich entsprechend. 0.21.0 - Bloatware-Erweiterung: Remove-Bloatware deaktiviert unerwuenschte Autostart-Eintraege (Typ Autostart) in Run/RunOnce von HKLM (32/64 Bit) und HKCU, insbesondere den Java Auto Updater jusched. Optional werden Policy-Werte gesetzt, z. B. EnableJavaUpdate=0 unter den JavaSoft-Java-Update-Policy-Schluesseln. Laufende Prozesse werden nicht beendet; idempotent. 0.20.0 - MiKTeX/LaTeX: neue oeffentliche Funktion Update-MikTexPackage aktualisiert Paketdatenbank, installierte Pakete und den Dateinamenindex (fndb) der systemweiten MiKTeX-Installation (miktex --admin ...). Laeuft der Aufrufer nicht erhoeht, wird der Ablauf ueber Invoke-ElevatedCommand in einem erhoehten Prozess ausgefuehrt (eine UAC-Abfrage fuer alle drei Befehle). Fehlt MiKTeX, wird der Schritt uebersprungen (EventID 9621); Fehler werden mit EventID 9620 protokolliert. Neuer Wartungsschritt 8 vor den CLI-Tools mit 5-Minuten-Watchdog. 0.19.0 - Bloatware: neue oeffentliche Funktion Remove-Bloatware entfernt unerwuenschte, bei Updates mitinstallierte Programme (NVIDIA App, NVIDIA HD-Audiotreiber, Game Bar, Xbox, Xbox-Service, Microsoft Edge fuer Game Bar). Vor jeder Deinstallation wird die Installation geprueft; nicht installierte Eintraege werden ohne Fehler uebersprungen. Typen Registry/Appx/Service, erweiterbar ueber Get-BloatwareDefinition. Log-Bewertungszeile mit Anzahl installierter/deinstallierter Eintraege. Neuer Wartungsschritt 7 nach Chocolatey mit deaktiviertem Watchdog. 0.18.0 - PowerShell-7-Unterstuetzung: Engine-Erkennung zu Skriptbeginn (privater Helfer Get-PreferredPowerShellExecutable). Verfuegbare Engines werden per Testaufruf geprueft; PowerShell 7 wird bevorzugt, sonst Windows PowerShell 5.1. Ist das Skript bereits erhoeht, aber unter 5.1 gestartet, startet es mit PowerShell 7 neu. Alle Kindprozesse, De-Elevierung, Abschluss und Wartungsschritte nutzen die gewaehlte Engine. Pester-Tests laufen unter 5.1 und 7 gruen. 0.17.0 - Watchdog je Laufwerk: Optimize-Drive ueberwacht HDDs (Defrag, 15 Min.) und SSDs (Retrim, 4 Min.) separat; ein haengendes Laufwerk wird abgebrochen, die uebrigen laufen weiter, der Schritt erscheint als abgebrochen. Neuer privater Helfer Invoke-ExternalCommandWithTimeout (sanfter Abbruch, 30 s Karenz, taskkill /T /F). Schritt-Watchdog der Defragmentierung deaktiviert. 0.16.0 - Watchdog: maximale Laufzeit je Wartungsschritt (Vorgaben aus IDEAS.md). Bei Ueberschreitung sanfter Abbruch, nach 30 Sekunden gewaltsame Beendigung; das Skript laeuft mit dem naechsten Schritt weiter. Abbruch wird in Logdatei (Status abgebrochen) und EventLog (EventIDs 2002/2003) explizit gekennzeichnet. Invoke-MaintenanceStep erhaelt -WatchdogMinutes (0 = deaktiviert); Invoke-UserContextScript erhaelt -TimeoutMinutes. Microsoft Store Updates mit 4-Minuten-Watchdog. 0.15.1 - Logdatei: kosmetische Leerzeilen nach der Kopfzeile und vor der Zusammenfassung. 0.15.0 - EventLog: Version in EventID 1001, eigene Events fuer Temp-Verzeichnisse, Retrim je Laufwerk und Defender-Abschnitte. Logdatei: Abschlusszeile je Schritt (erledigt/uebersprungen/abgebrochen/gescheitert) inklusive Grund bei Skips, Abbruechen und Fehlern. 0.14.1 - Log-Kopfzeile enthaelt die Skriptversion, z. B. "=== Windows-Wartung V0.14.1 gestartet: ...". 0.14.0 - Update-CliTool: llama entfernt (deinstalliert), pi update und pi update --extensions ergaenzt. 0.13.0 - Logausgabe: ANSI-Sequenzen entfernt, Chocolatey-Fortschritt zusammengefasst, sfc in der ANSI-Codepage dekodiert; opencode plugin update und winget --include-unknown ergaenzt. 0.12.0 - Fortschrittsanzeige mit zwei Balken (Gesamt und aktueller Schritt). 0.11.0 - Neuer Schritt Clear-TempDirectory: temporaere Verzeichnisse (Dienstekonten, UWP-TempStates, Windows-Update-Cache, Crashdumps) werden geleert, gesperrte Dateien uebersprungen. Die Datentraegerbereinigung laesst den Downloads-Ordner unangetastet. 0.10.2 - Update-CliTool um llmfit ergaenzt (llmfit update fuer die Modelldatenbank). 0.10.1 - openspec ueber npm. 0.10.0 - Ubuntu-Update (WSL) mit DPAPI-Passwortdatei. 0.9.0 - Ablauf neu geordnet, Exit-Code = Schrittposition. 0.8.0 - Update-CliTool. 0.7.0 - Clear-DevCache. 0.6.3 - Tageslogdatei wird archiviert. 0.6.2 - Statuszeile je Schritt. 0.6.1 - Logausgabe bereinigt. 0.6.0 - Erweitertes Conda-Update. 0.5.1 - UTF-8-Logdatei. 0.5.0 - Tageslogdatei. 0.4.1 - Store/Abschluss im Benutzerkontext. 0.4.0 - Selbst-Erhoehung per UAC.'
        }
    }
}

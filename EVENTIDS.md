# EventIDs und Exit-Codes

Zentrale Übersicht für `Scripts\WinMaintenance.ps1` und das Modul
`WinMaintenance`. Diese Datei ist die **verbindliche Quelle** für EventIDs,
reguläre Exit-Codes und Teil-Exit-Codes. Hinweise in Funktionskommentaren oder
im README verweisen hierher; sie führen keine eigenen Nummern mehr.

**Pflege-Regel:** Wird ein Schritt eingefügt, entfernt, umsortiert oder bekommt
ein Schritt neue Warnungen/Fehler, müssen diese Datei, die
`Get-MaintenanceStepEventId`-Dokumentation und die Tests
(`Tests\WinMaintenance.EventIds.Tests.ps1`) im selben Commit aktualisiert
werden. Bis Version 1.0 gilt: Konsistenz und Übersicht haben Vorrang vor
historischen Filtern; alte Nummern werden ohne Übergang ersetzt.

## 1. EventID-Schema

Alle Ereignisse der Wartung schreibt die Quelle `FullMaintenanceScript` in das
Windows-Anwendungsprotokoll.

### Schrittereignisse

```
EventID = 10000 + (Schritt-ID * 100) + Versatz
```

| Versatz | Art | Typ | Bedeutung |
|---:|---|---|---|
| 0 | `Start` | Information | Schritt oder Teilabschnitt gestartet |
| 1 | `Complete` | Information | Schritt oder Teilabschnitt abgeschlossen |
| 2 | `Skipped` | Warning | Schritt übersprungen oder abgebrochen |
| 3 | `Failed` | Error | Schritt als Ganzes gescheitert |
| 4 | `Info` | Information | Detailmeldung im Schritt (z. B. Bilanz, Scanergebnis) |
| 5 | `Warning` | Warning | Detailwarnung im Schritt (z. B. Anbieter fehlt) |
| 6 | `Error` | Error | Detailfehler im Schritt (z. B. Werkzeug-Exit-Code) |

Beispiele: Schritt 1 belegt `10100`–`10106`, Schritt 14 `11400`–`11406`,
Schritt 23 `12300`–`12306`. Die Berechnung übernimmt
`Get-MaintenanceStepEventId`; im Code werden keine Schritt-EventIDs mehr
hartkodiert.

Teilabschnitte innerhalb eines Schritts (etwa Defender-Signaturupdate,
Retrim je Laufwerk, ein Spielanbieter) verwenden denselben Schrittblock. Die
Meldung nennt den Teilabschnitt.

### Generische Ereignisse

Diese Ereignisse gehören keinem Wartungsschritt und behalten feste Nummern:

| EventID | Typ | Bedeutung | Auslöser |
|---:|---|---|---|
| 1000 | Information | Standardwert ohne eigene Bedeutung | `Write-MaintenanceEvent` ohne `-EventID`; für neue Ereignisse nicht verwenden |
| 1001 | Information | Vollwartung gestartet | `Start-WindowsMaintenance` |
| 1999 | Information | Zusammenfassung und Gesamt-Exit-Code | `Stop-WindowsMaintenance` |
| 2002 | Warning | Watchdog: Zeitlimit erreicht oder Nachfrist nach bereits gemeldetem Aktionsende abgelaufen; Schritt-Prozess bzw. Prozessbaum wird beendet. Endet der Prozess innerhalb der Nachfrist von selbst, bleibt dies ohne Warnung (nur Informationszeile im Tageslog) | `Invoke-MaintenanceStep`, `Invoke-ExternalCommandWithTimeout` |
| 2003 | Error | Watchdog beendet den Prozessbaum oder bricht ab | `Invoke-MaintenanceStep`, `Invoke-ExternalCommandWithTimeout`, `Update-Spybot` |
| 2004 | Information | Diagnose-Paket erstellt | `Complete-MaintenanceDiagnosticArchive` |
| 2005 | Warning | Diagnose-Paket oder Altbestand nicht übernommen | `Complete-MaintenanceDiagnosticArchive`, `Import-MaintenanceLegacyDiagnosticArchive` |
| 2006 | Warning | Benutzerabbruch: neue Abbruchstufe (c oder Strg+C), auch beim Wechsel von Überspringen zu Abbruch | `Read-MaintenanceAbortKey`, `Invoke-UnelevatedCommand` |
| 2007 | Information | Shutdown- oder Neustart-Option während des Laufs ein-/ausgeschaltet; Shutdown/Neustart angefordert (auch bei Fehlern) | `Read-MaintenanceAbortKey`, `Scripts/WinMaintenance.ps1` |
| 2008 | Warning | Shutdown oder Neustart nicht angefordert: Aufruf fehlgeschlagen oder shutdown.exe meldet einen Exit-Code ungleich 0 | `Scripts/WinMaintenance.ps1` |
| 2009 | Information | Benutzerabbruch zurückgenommen (Esc, Stufen 1 bis 3) | `Read-MaintenanceAbortKey` |
| 2010 | Warning | UAC-Freigabe verweigert: Wartung läuft im eingeschränkten Benutzermodus, erhöhte Schritte bleiben aus | `Scripts/WinMaintenance.ps1` |
| 2011 | Warning | Alte WinMaintenance-Logs: Datei nicht löschbar (Unteroption der Datenträgerbereinigung) | `Scripts/WinMaintenance.ps1` |
| 2012 | Warning | Kommandozeilen-Parameter ungültig oder Konfigurationsaktion fehlgeschlagen (Exit-Code 96) | `Scripts/WinMaintenance.ps1` |
| 2013 | Information | Watchdog während des Laufs ein-/ausgeschaltet (Taste t) | `Read-MaintenanceAbortKey`, `Invoke-UnelevatedCommand` |
| 2014 | Warning | Überspringen: neue Überspringstufe (Taste n), auch beim Wechsel von Abbruch zu Überspringen; nach dem Schritt läuft die Wartung weiter | `Read-MaintenanceAbortKey`, `Invoke-UnelevatedCommand` |
| 2015 | Information | Überspringen zurückgenommen (Esc), verworfen weil der Schritt bereits abgeschlossen war, oder Moduswechsel blockiert (n bei Abbruch Stufe 4 bzw. c bei Überspringen Stufe 2) | `Read-MaintenanceAbortKey`, `Invoke-UnelevatedCommand`, `Scripts/WinMaintenance.ps1` |
| 2016 | Warning | Schrittausgabe nach dem Prozessende nicht vollständig gelesen (ein Enkelprozess hält die Pipe offen); der Lauf fährt fort | `Wait-MaintenanceOutputTask` in `Scripts/WinMaintenance.ps1` |
| 2017 | Warning | Neustart ausstehend (Component Based Servicing, Windows Update oder eine echte Umbenennung in PendingFileRenameOperations); ein Neustart vor dem nächsten Lauf wird empfohlen. Reine Löschvormerkungen ohne Ziel zählen nicht. Der Hinweis erscheint vor dem Start im TUI, außerdem im Log und in der Zusammenfassung | `Test-PendingReboot` in `WinMaintenance/Private`, `TUI/TUI.ps1`, `Scripts/WinMaintenance.ps1` |
| 2018 | Warning | Windows-Servicing ist aktiv: offene CBS-Pakete oder -Sitzungen, `HangDetect`, haengender `wuauserv`, oder `DismHost`/`TiWorker`/`TrustedInstaller` mit frischer Logzeile im Aktivitaetsfenster. SFC ScanNow, DISM, der zweite SFC-Durchlauf und die DISM WinSxS-Bereinigung werden fuer diesen Lauf deaktiviert; die gespeicherte Auswahl bleibt erhalten | `Get-ServicingState` in `WinMaintenance/Private`, `TUI/TUI.ps1`, `Scripts/WinMaintenance.ps1` |
| 2019 | Warning | Windows-Servicing-Hinweis ohne Sperre: verwaister `DismHost` ohne frische DISM-Logzeile, `TiWorker`/`TrustedInstaller` ohne frische CBS-Logzeile oder laufende Update-Orchestrierung. SFC/DISM bleiben ausfuehrbar | `Get-ServicingState` in `WinMaintenance/Private`, `Scripts/WinMaintenance.ps1` |

## 2. Reguläre Exit-Codes

Der Exit-Code entspricht der **Position des Schritts** im Ablauf: Schritt 1 = 1,
Schritt 23 = 23. Schritt-Codes belegen den Bereich **1 bis 89**. Wird ein
Schritt eingefügt, entfernt oder umsortiert, werden die Codes bewusst
mitgezogen.

Die Zusammenfassung ist Position **24**. Der Code **24** bedeutet: Der Lauf
endete vor der Zusammenfassung (harter, unkontrollierter Abbruch, z. B.
Konsolenfenster geschlossen oder Prozess beendet). Ein kontrollierter Abbruch
(Code 97) schreibt die Zusammenfassung dagegen noch und hinterlässt eine
vollständige Logdatei.

Der Bereich **90 bis 99** ist für skripteigene übergeordnete Codes reserviert:

| Code | Bedeutung |
|---:|---|
| 99 | UAC-Erhöhung abgebrochen oder fehlgeschlagen; reserviert (seit 0.38.4 läuft die Wartung stattdessen im eingeschränkten Benutzermodus) |
| 98 | Fehler beim Finalisieren der Logdateien/Zusammenfassung |
| 97 | Benutzerabbruch während des Laufs (Taste c, Esc oder Strg+C) |
| 96 | Parameter- oder Konfigurationsfehler vor dem Lauf (ungültige Optionskombination, fehlende Konfigurationsdatei für Backup/Swap) |
| 95 | Ein paralleler WinMaintenance-Lauf ist bereits aktiv; ein neuer Lauf wird nicht gestartet (interaktiv bleibt nur der Konfigurationsmodus offen) |
| 91 | `-TestServicing`: Servicing ist aktiv (Sperre erkannt) |
| 90 | `-TestServicing`: Prüfung nicht möglich (unerwarteter Fehler) |

| Pos | Code | Schritt | Modulfunktion | EventID-Bereich |
|---:|---:|---|---|---|
| 1 | 1 | SFC ScanNow | `Invoke-SfcScan` | 10100–10106 |
| 2 | 2 | DISM RestoreHealth | `Repair-ComponentStore` | 10200–10206 |
| 3 | 3 | SFC (zweiter Durchlauf) | `Invoke-SfcScan` | 10300–10306 |
| 4 | 4 | Chocolatey Upgrade | `Update-ChocolateyPackage` | 10400–10406 |
| 5 | 5 | Weitere Programme (winget) | `Update-WingetApplication` | 10500–10506 |
| 6 | 6 | Bloatware deinstallieren | `Remove-Bloatware` | 10600–10606 |
| 7 | 7 | DISM WinSxS-Bereinigung | `Invoke-ComponentStoreCleanup` | 10700–10706 |
| 8 | 8 | MiKTeX/LaTeX Update | `Update-MikTexPackage` | 10800–10806 |
| 9 | 9 | Java-Updates | `Update-JavaRuntime` | 10900–10906 |
| 10 | 10 | ArtCraft-Apps aktualisieren | `Update-ArtCraftApplication` | 11000–11006 |
| 11 | 11 | Spiele aktualisieren | `Update-GameLauncher` (Steam, Ubisoft, Epic, Knossos.NET, Meta Horizon Link, Rai Pal) | 11100–11106 |
| 12 | 12 | VirtualBox-Update | `Update-VirtualBox` | 11200–11206 |
| 13 | 13 | Conda Update (Python) | `Update-CondaPackage` | 11300–11306 |
| 14 | 14 | CLI-Tools, JDownloader, BleachBit, OCCT | `Update-CliTool`, `Update-JDownloader`, `Update-BleachBitWinapp2`, `Update-Occt` | 11400–11406 |
| 15 | 15 | Datenträgerbereinigung | `Clear-TempDirectory`, `Invoke-DiskCleanup` | 11500–11506 |
| 16 | 16 | Entwickler-Caches leeren | `Clear-DevCache` | 11600–11606 |
| 17 | 17 | Ubuntu-Update (WSL) | `Update-WslDistribution` | 11700–11706 |
| 18 | 18 | Remote Linux aktualisieren | `Update-RemoteLinuxSystem` | 11800–11806 |
| 19 | 19 | Defragmentierung | `Optimize-Drive` | 11900–11906 |
| 20 | 20 | Defender Update + Schnellscan | `Invoke-DefenderMaintenance` | 12000–12006 |
| 21 | 21 | Spybot-Update | `Update-Spybot` | 12100–12106 |
| 22 | 22 | Windows Update | `Clear-WindowsUpdateCache` (optional), `Install-PendingWindowsUpdate` | 12200–12206 |
| 23 | 23 | Microsoft Store Updates (Log/Event: Store-Aktualisierung) | `Update-StoreApplication` | 12300–12306 |
| 24 | 24 | Zusammenfassung (nicht erreicht: harter Abbruch) | `Stop-WindowsMaintenance` | 1999 (generisch) |

### Exit-Code 1618 (Windows Installer)

`1618` (`ERROR_INSTALL_ALREADY_RUNNING`) bedeutet, dass ein anderer
Installationsvorgang läuft. Er ist **kein** Neustart-Signal; Neustart-Codes
sind `3010` (Erfolg, Neustart erforderlich) und `1641` (Erfolg, Neustart
eingeleitet). Chocolatey wartet bei 1618 auf das Ende des externen
Installers und wiederholt das Upgrade einmal. Bleibt es bei 1618, endet der
Schritt als `übersprungen` (Skipped-EventID), nicht als Fehler; der Lauf
setzt fort. Ein tatsächlich ausstehender Neustart wird unabhängig davon
über `Test-PendingReboot` erkannt und mit EventID `2017` gemeldet. Der
Status wird bereits vor dem TUI ermittelt und dort als Hinweiszeile
angezeigt; im Log und in der Zusammenfassung stehen zusätzlich die
auslösenden Einträge.

### PendingFileRenameOperations

`PendingFileRenameOperations` ist eine Folge von Paaren (Quelle, Ziel). Nur
ein Paar mit Ziel ist eine echte Umbenennung und damit ein Neustart-Signal.
Ein leeres Ziel ist eine reine Löschvormerkung: Sie blockiert keinen
Installer, und Windows sowie Dienste wie Gaming Services legen sie bei jedem
Start neu an (typisch `\??\C:\Windows\System32\gamingservicesproxy_*.dll.0`).
Solche Einträge werden ignoriert, damit die Warnung nicht nach jedem
Neustart erneut erscheint.

## 3. Teil-Exit-Codes (Exit-Subcodes)

Alle Schritte, die mehrere Einzelaktionen zusammenfassen, beenden ihren
Kindprozess mit einer Bitmaske: der erste Teil belegt Bit 1 (Wert 1), der
zweite Bit 2 (Wert 2), der dritte Bit 4 und so weiter. Mehrere Fehler werden
bitorientiert zusammengefasst; ab dem 16. Teil sammelt Bit 32768 die übrigen
Teile. Der Gesamt-Exit-Code des Skripts bleibt davon unberührt – er entspricht
weiterhin der Schrittposition.

| Schritt | Teile (Bit 1, 2, 4, …) |
|---|---|
| 6 Bloatware | Einträge aus `Get-BloatwareDefinition` (nach `-Name`/`-ExcludeName`/`-SkipAutostart` gefiltert) |
| 8 MiKTeX/LaTeX | Paketdatenbank, Paket-Update, FNDB, LyX |
| 9 Java | x64, x86 |
| 10 ArtCraft-Apps | installierte Anwendungen aus `Get-ArtCraftInstallation` |
| 11 Spiele | Steam, Ubisoft Connect, Epic Games Launcher, Knossos.NET, Meta Horizon Link, Rai Pal |
| 12 VirtualBox | Basisinstallation, Extension Pack |
| 13 Conda (Python) | Conda, dann die Environments in Conda-Reihenfolge |
| 14 CLI-Tools | Einträge aus `Get-CliToolDefinition`; JDownloader, BleachBit und OCCT als eigene Teile |
| 15 Datenträgerbereinigung | Einträge aus `Get-TempDirectoryDefinition` |
| 16 Entwickler-Caches | Einträge aus `Get-DevCacheDefinition` |
| 19 Defragmentierung | Laufwerke in Verarbeitungsreihenfolge |
| 20 Defender | Signaturupdate, Schnellscan |
| 21 Spybot | Signaturupdate, Scan |
| 22 Windows Update | Update-Cache, Windows-Updates |
| 23 Microsoft Store | Store-Suche, Store-Installation, Store-Nachkontrolle |

Ein Papierkorb-Fehler belegt keinen Teil-Code; bleibt der Papierkorb auch
nach dem zweiten Versuch gefuellt, scheitert der Schritt als Ganzes (Code 15).
Extension-Pack-Fehler bleiben Warnungen. Die Zuordnung entsteht in `New-MaintenanceFailureException`; die
Konsole erhält die Meldung über die Markerzeile aus
`Get-MaintenanceChildScriptText` und `Get-MaintenanceFailureSummary`.

Beispiele: `3` = Teile 1 und 2 fehlgeschlagen, `5` = Teile 1 und 3,
`32768` = mindestens der 16. Teil.

## 4. EventIDs je Schritt

| Schritt | Start | Abschluss | Übersprungen/abgebrochen | Gescheitert | Detail-Info | Warnung | Fehler | Typische Meldungen (Warnung/Fehler) |
|---:|---:|---:|---:|---:|---:|---:|---:|---|
| 1 | 10100 | 10101 | 10102 | 10103 | 10104 | 10105 | 10106 | SFC ScanNow, Ergebnisauswertung |
| 2 | 10200 | 10201 | 10202 | 10203 | 10204 | 10205 | 10206 | DISM-Fehler |
| 3 | 10300 | 10301 | 10302 | 10303 | 10304 | 10305 | 10306 | `sfc /scannow`-Fehler im zweiten Lauf |
| 4 | 10400 | 10401 | 10402 | 10403 | 10404 | 10405 | 10406 | Chocolatey fehlt, `choco upgrade` |
| 5 | 10500 | 10501 | 10502 | 10503 | 10504 | 10505 | 10506 | winget fehlt oder Lauf nicht erhoeht (Schritt uebersprungen); je Programm: laufender Prozess, Update-Fehler, keine Versionsaenderung, Installationsstatus nicht ermittelbar (Warnung) |
| 6 | 10600 | 10601 | 10602 | 10603 | 10604 | 10605 | 10606 | Deinstallation, Dienst, Autostart |
| 7 | 10700 | 10701 | 10702 | 10703 | 10704 | 10705 | 10706 | StartComponentCleanup, Exit-Code, Servicing-Sperre |
| 8 | 10800 | 10801 | 10802 | 10803 | 10804 | 10805 | 10806 | MiKTeX fehlt, Shared-/Benutzer-Setup (Benutzer ohne UAC), Admin-Befehl, Befehlsfehler, Netzwerk-Timeout (Warnung), LyX (laufend/offline/Setupfehler/Update im eingeschränkten Modus wegen Administratorrechten ohne Download übersprungen) |
| 9 | 10900 | 10901 | 10902 | 10903 | 10904 | 10905 | 10906 | Kein Update, Baseline neu, Architektur fehlt, winget fehlt, laufendes Java |
| 10 | 11000 | 11001 | 11002 | 11003 | 11004 | 11005 | 11006 | Keine Installation, MSI/NSIS, Download, Netzwerkfehler (Warnung) |
| 11 | 11100 | 11101 | 11102 | 11103 | 11104 | 11105 | 11106 | Steam, Ubisoft, Epic, Knossos.NET, Meta Horizon Link, Rai Pal, zurückgestellte Updates, Zeitlimit-Warnungen (Ubisoft Connect, Meta Horizon Link), Rai-Pal-Programm-Update im eingeschränkten Modus wegen Administratorrechten ohne Download übersprungen (Warnung) |
| 12 | 11200 | 11201 | 11202 | 11203 | 11204 | 11205 | 11206 | Keine Installation, winget, laufende VM, Extension Pack |
| 13 | 11300 | 11301 | 11302 | 11303 | 11304 | 11305 | 11306 | Conda fehlt, Environment-Update |
| 14 | 11400 | 11401 | 11402 | 11403 | 11404 | 11405 | 11406 | CLI-Werkzeug fehlt; JDownloader; BleachBit; OCCT (fehlend/laufend/Release- oder Downloadfehler/im eingeschraenkten Modus uebersprungen als Warnung, Pruefsummen-/Signaturfehler als Fehler); Pester-Aktualisierung auf die gepinnte Version nicht moeglich (Warnung), Pester-Fehler (Fehler), Entfernen hoeherer 6.x-Versionen; PSScriptAnalyzer-Aktualisierung fehlgeschlagen oder zurueckgerollt (Warnung), PSScriptAnalyzer-Fehler (Fehler) |
| 15 | 11500 | 11501 | 11502 | 11503 | 11504 | 11505 | 11506 | VolumeCache/cleanmgr, Papierkorb (nach 2 Versuchen), Temp-Verzeichnis |
| 16 | 11600 | 11601 | 11602 | 11603 | 11604 | 11605 | 11606 | pip/NuGet fehlt, .NET-SDK fehlt, Cache-Verzeichnis, Cache-Bereinigung |
| 17 | 11700 | 11701 | 11702 | 11703 | 11704 | 11705 | 11706 | WSL fehlt, kein apt, `apt-get` |
| 18 | 11800 | 11801 | 11802 | 11803 | 11804 | 11805 | 11806 | Remote Linux: Gerät nicht erreichbar, kein sudo-Zugang, Paketverwaltung belegt, apt/Header-Fehler, Neustart angefordert oder erforderlich (Option deaktiviert) |
| 19 | 11900 | 11901 | 11902 | 11903 | 11904 | 11905 | 11906 | Laufwerk, Watchdog, `defrag` |
| 20 | 12000 | 12001 | 12002 | 12003 | 12004 | 12005 | 12006 | Signaturupdate, Schnellscan; bereits laufende Schnell-/Vollpruefung wird abgewartet oder mit Warnung uebersprungen |
| 21 | 12100 | 12101 | 12102 | 12103 | 12104 | 12105 | 12106 | Spybot fehlt, Signaturupdate, Scan, Funde |
| 22 | 12200 | 12201 | 12202 | 12203 | 12204 | 12205 | 12206 | PSWindowsUpdate fehlt (Windows-Updates übersprungen), Dienststart, Windows Update |
| 23 | 12300 | 12301 | 12302 | 12303 | 12304 | 12305 | 12306 | Store-CLI fehlt, Suche/Installation/Nachkontrolle ohne Versionsanstieg, übersprungen/abgebrochen (TUI, `n`, Benutzerabbruch) |

### Hinweise zur Auswertung

- Ein `Failed`-Ereignis (Versatz 3) bedeutet, dass der Schritt als Ganzes
  gescheitert ist; der Gesamt-Exit-Code nennt die Schrittposition.
- `Warning` (5) und `Error` (6) sind Detailmeldungen innerhalb eines Schritts.
  Mehrere Meldungen desselben Schritts teilen sich die ID; unterscheidbar sind
  sie über den Meldungstext.
- Ein `Skipped`-Ereignis (2) entsteht auch bei einem Benutzerabbruch
  (`ShouldProcess`/`WhatIf`) und bei einem Watchdog-Abbruch.
- Die Konsole und die Logdatei nennen zusätzlich den Klartext; die
  EventID allein ersetzt die Meldung nicht.
- Ein bewusst übersprungener Unterpunkt (z. B. Windows-Updates ohne
  PSWindowsUpdate) erscheint im Tageslog unter seinem Unterpunktnamen und in der
  Abschlusszeile der Konsole als Zusatz wie `(Windows-Updates uebersprungen:
  PSWindowsUpdate fehlt)`; der übergeordnete Schritt endet weiterhin mit
  Exit-Code 0.

## 5. Pflege bei Skripterweiterungen

1. Neuen Schritt in `Scripts\WinMaintenance.ps1` an der gewünschten Position
   einfügen und `-StepExitCode` auf die Position setzen.
2. In `Start-MaintenanceStep`, `Complete-MaintenanceStep` und allen
   `Write-MaintenanceEvent`-Aufrufen den neuen `-StepId` verwenden; keine
   numerischen Schritt-EventIDs hartkodieren.
3. Diese Datei ergänzen: Exit-Code-Tabelle, EventID-Zeile, gegebenenfalls
   Teil-Exit-Codes.
4. `Tests\WinMaintenance.EventIds.Tests.ps1` prüft, dass alle im Code
   verwendeten EventIDs hier dokumentiert sind und die Schrittbereiche
   zusammenpassen.
5. `README.md` und `WinMaintenance.psd1` (Version/ReleaseNotes) sowie die
   lokale Backlog-Sammlung `Reports/IDEAS.md` aktualisieren; Tests unter PowerShell 5.1
   und 7 sowie PSScriptAnalyzer ausführen.

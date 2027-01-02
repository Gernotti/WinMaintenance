# WinMaintenance

PowerShell-Werkzeuge zur automatisierten Windows-Wartung: Systemdateireparatur
(SFC/DISM), Datenträgerbereinigung, Defragmentierung, Paket-Updates
(Chocolatey, Conda, winget, Windows Update), Defender-Scan und EventLog-Logging.

## Autorenschaft und KI-Hilfsmittel

Autor und Maintainer ist Dr. Michael G. Erfurth. Weitere Details in
[AUTHORS.md](AUTHORS.md).

Für Tests und statische Analyse werden außerdem **Pester** und
**PSScriptAnalyzer** verwendet. Die verbindliche
Pester-Version steht im Modulmanifest unter
`PrivateData.WinMaintenance.PesterVersion` (derzeit 6.3.0); CLI-Aktualisierung,
Test-Runner, Performance-Messung und diese Dokumentation lesen denselben Wert.
Beide sind reine Entwicklungswerkzeuge; das Modul setzt sie zur Laufzeit nicht
voraus.

## Struktur

```
.
├── WinMaintenance/            Modul
│   ├── WinMaintenance.psd1    Manifest (Version, Exporte)
│   ├── WinMaintenance.psm1    Root-Modul (lädt Public/ und Private/)
│   ├── Public/                exportierte Funktionen (eine Datei pro Funktion)
│   └── Private/               interne Hilfsfunktionen
├── Scripts/                   eigenständige Skripte
│   └── WinMaintenance.ps1     Vollwartung (diverse Einzelschritte, EventLog, Exit-Codes)
├── Tests/                     Pester-Tests
├── Reports/                   Berichte von Performance-Tests, Bug-Analysen u.ä. sowie Backlog (IDEAS.md) – nur lokal, nicht im Repository
├── Tools/                     Hilfsskripte: Lint, parallele Tests, Performance-Messung, Berichtserzeugung
├── AGENTS.md                  Arbeitsanweisungen für KI-Agenten (OpenCode)
├── EVENTIDS.md                zentrale Übersicht: EventIDs, Exit-Codes, Teil-Exit-Codes
├── AUTHORS.md                 Autorenschaft und Hilfsmittelaufzählung
├── LICENSE-APACHE             Apache-Lizenz 2.0 (englisch, verbindlich)
├── LICENSE-MIT                MIT-Lizenz (englisch, verbindlich)
└── PSScriptAnalyzerSettings.psd1
```

## Voraussetzungen

- Windows 10/11, Windows PowerShell 5.1 oder PowerShell 7+
- Für die Vollwartung: normale oder erhöhte PowerShell – die Erhöhung wird bei
  Bedarf per UAC angefordert. Wird dieses verweigert, läuft das Skript eingeschränkt
  mit Benutzerrechten.
- Task-Scheduler-Dienst (für `Update-CondaPackage`, `Clear-DevCache` und
  `Update-CliTool` im Benutzerkontext)
- Optional: `PSWindowsUpdate` (für `Get-WindowsUpdate`), Chocolatey, Conda, winget
  (Zusatzprogramme, Java, VirtualBox), `store.exe` aus einer aktuellen
  Microsoft-Store-Version (Store-App-Updates).
  Fehlt `PSWindowsUpdate`, überspringt `Install-PendingWindowsUpdate` den
  Unterpunkt Windows-Updates mit einer Warnung (EventID 11705); die
  Abschlusszeile des übergeordneten Schritts nennt die Teilüberspringung.
  Nachinstallation nach Rückfrage:
  `Install-Module PSWindowsUpdate -Scope CurrentUser`
- Optional: WSL mit einer apt-basierten Distribution (z. B. Ubuntu) für den
  WSL-Teil von `Linux-Systeme aktualisieren`. Fehlt WSL oder nutzt die
  Distribution kein apt, wird der WSL-Teil übersprungen.
- Optional: Windows-OpenSSH-Client (`ssh.exe`) und in `~/.ssh/config`
  eingerichtete SSH-Aliase für den Remote-Teil von `Linux-Systeme aktualisieren`.
  Die Geräte laufen mit einem Debian-basierten Linux und apt; sudo funktioniert
  per NOPASSWD oder mit DPAPI-gespeichertem Passwort. Nicht erreichbare Geräte
  werden mit Warnung übersprungen.

### Engine

Die beim Aufruf verwendete PowerShell-Version bleibt für den gesamten Lauf
erhalten. Ein Aufruf aus Windows PowerShell 5.1 startet bei Bedarf eine
erhöhte 5.1-Sitzung; ein Aufruf aus PowerShell 7 entsprechend eine erhöhte
7er-Sitzung. Wird die UAC-Freigabe verweigert, läuft dieselbe Engine im
eingeschränkten Benutzermodus weiter. Eine bereits erhöhte Shell führt das
Skript direkt aus, ohne eine neue zu öffnen. De-elevierte Kindprozesse und
Wartungsschritte verwenden dieselbe Engine.

Beim Start wird `PSModulePath` auf den Standard der laufenden Engine
zurückgesetzt.

## Verwendung

Die Wartungsschritte sind als Funktionen im Modul `WinMaintenance`
implementiert; das Skript `Scripts\WinMaintenance.ps1` steuert nur Reihenfolge,
Fehlerbehandlung und Exit-Codes.

```powershell
# Modul laden
Import-Module .\WinMaintenance\WinMaintenance.psd1

# Vollwartung (normale oder erhöhte PowerShell – erhöht sich bei Bedarf selbst)
.\Scripts\WinMaintenance.ps1

# Einzelschritte (als Administrator) direkt aufrufen
Invoke-SfcScan -StepName 'SFC ScanNow'
Repair-ComponentStore
Invoke-DiskCleanup
Clear-TempDirectory
Optimize-Drive
Update-ChocolateyPackage
Update-CliTool
Update-CondaPackage
Clear-DevCache
Confirm-WslSudoCredential
Update-WslDistribution
```

### Kommandozeilenoptionen

Ohne Parameter startet das Skript ein TUI mit 10-Sekunden-Countdown. Auswahl
mit `↑`/`↓`, `Tab` wechselt in die Unteroptionen, `Leertaste` schaltet,
`←`/`→` stellt das Zeitlimit und `J` zeigt die JSON-Vorschau. Punkte mit
zusammengefassten Detailoptionen rotieren mit der Leertaste über `[ ]`, `[·]`
und `[x]`. Eine anfangs reine Auswahl (`[ ]` oder `[x]`) wechselt nur zwischen
diesen beiden Zuständen; `[·]` wird erst durch eine gemischte Detailauswahl in
den Detaileinstellungen freigeschaltet und stellt dann die zuletzt gemischte
Auswahl wieder her.
Liegt ein ausstehender Neustart vor, steht das als dauerhafte Hinweiszeile
über der Statuszeile (siehe Abschnitt zu Exit-Code 1618); die Prüfung läuft
vor dem Auswahlbild, nicht erst im laufenden Skript.
Die TUI-Einträge sind in dieser Reihenfolge angeordnet (18 Hauptschritte):
SFC ScanNow, Chocolatey Upgrade, Zusatzprogramme aktualisieren, Bloatware
deinstallieren, Java-Updates, MiKTeX/LaTeX Update, ArtCraft-Apps aktualisieren,
Spiele aktualisieren, Conda Update (Python), CLI-Tools aktualisieren,
Datenträgerbereinigung (Unteroption: Alte WinMaintenance-Logs löschen; Details:
Temporäre Verzeichnisse leeren, Papierkorb leeren, cleanmgr ausführen,
Benutzerdefinierte Verzeichnisse, Entwickler-Caches), DISM
WinSxS-Bereinigung, Linux-Systeme aktualisieren (Unteroption: Neustart
Remote-Geräte; Detailoption u. a. VirtualBox-Update), Defragmentierung,
AV- und Spyware-Definitionen (Unteroption: Systemscan durchführen),
Microsoft Store Updates, Windows Update, Benutzereigene Skripte.
Benutzerdefinierte Verzeichnisse und Entwickler-Caches leeren haben keinen
eigenen TUI-Haupteintrag. Entwickler-Caches folgen standardmäßig der
Datenträgerbereinigung; Benutzerdefinierte Verzeichnisse lassen sich auf der
Detailseite auch bei abgewähltem Hauptpunkt manuell aktivieren, ohne dessen
Anzeige zu verändern.
Nicht verfügbare Auswahlpunkte (z. B. SFC/DISM/WinSxS bei aktivem
Windows-Servicing, erhöhte Schritte ohne UAC-Freigabe, WSL ohne
apt-Distribution oder gültiges Passwort) werden ausgegraut, als abgewählt
dargestellt und lassen sich nicht umschalten; die gespeicherte Auswahl bleibt
erhalten und gilt beim nächsten Lauf wieder. Unteroptionen sind grundsätzlich
nur bedienbar, wenn Hauptpunkt und Rechtebedarf es zulassen; die Option Alte
WinMaintenance-Logs löschen und Benutzerdefinierte Verzeichnisse sind davon
entkoppelt (letztere bleiben bei ausgeschaltetem Hauptpunkt auf der
Detailseite bedienbar, sofern der Hauptpunkt verfügbar ist).

### Detaileinstellungen (zweite TUI-Seite)

Das Hauptbild bleibt der gewohnte Auswahlbildschirm. Für 14 feinkonfigurierbare
Punkte zeigt die Spalte `Details` einen Linkmarker `>` (#1 SFC ScanNow, #3
Zusatzprogramme aktualisieren, #4 Bloatware deinstallieren, #5 Java-Updates, #6
MiKTeX/LaTeX Update, #8 Spiele aktualisieren, #9 Conda Update (Python), #10
CLI-Tools aktualisieren, #11 Datentraegerbereinigung, #13 Linux-Systeme
aktualisieren, #15 AV- und Spyware-Definitionen, #16 Microsoft Store Updates,
#17 Windows Update, #18 Benutzereigene Skripte). Die Punkte #2, #7, #12 und #14
haben keine Unterpunkte und damit weder `>` noch eine Detailseite. Der Marker
ist nur in der aktuell ausgewählten Zeile unterstrichen (ANSI).

- `Bild↓` öffnet die **Detaileinstellungen** des markierten Punktes; bei
  Punkten ohne Unterpunkte erscheint nur eine Statusmeldung. `Bild↑` kehrt zum
  Hauptbild zurück. Auf der Detailseite springt `Bild↓` zum nächsten
  feinkonfigurierbaren Punkt (zyklisch), `↑`/`↓` wählen eine Option und die
  Leertaste schaltet sie. `Enter` startet auf Detailseiten die Wartung (bei
  gesperrtem Start erscheint nur die Blockiermeldung). Auf der Zeile
  **Benutzerdefinierte Verzeichnisse** und bei **Benutzereigene Skripte** öffnet
  `EINFÜGEN` ein Eingabefenster (ein Eintrag pro Zeile; im Editor fügt `Enter`
  eine neue Zeile ein, im Verzeichnis-Editor schaltet `F3` je Eintrag zwischen
  „samt Inhalt“ und „falls leer“, `F2` übernimmt, `Esc` verwirft, `Strg+V` fügt
  mehrzeilig ein). Die Bedien- und Legendenzeilen (`F2 = übernehmen`,
  `Esc = verwerfen`) bleiben auch bei kleiner Fensterhöhe sichtbar. `Tab`
  wechselt weiterhin im Hauptbild in die rechte Unteroptionen-Spalte.
- `Ende` (gedrückt halten) blendet in der rechten Bildschirmhälfte einen
  Detailblock zur markierten Option ein; er beginnt eine Zeile unter der
  Überschrift `Hinweis / Kontext` und zeigt Unteroption, Hauptpunkt, Konfig-
  Schlüssel, Status, Abhängigkeit, Typ, ggf. Regel und Wirkung. Die Hinweise
  unter der Liste nutzen die volle Bildschirmbreite.
- Die Detailseite von **#3 Zusatzprogramme aktualisieren** listet alle 31
  Programme des gemeinsamen Katalogs (30 winget-Programme und LibreOffice) mit
  Anzeigename und Update-Weg. Jedes Programm ist einzeln mit der Leertaste
  abwählbar; standardmäßig sind alle ausgewählt, auch neue Katalogeinträge.
  Abgewählte Programme stehen in `additionalProgramsDisabled` (`winget:<ID>`
  bzw. `libreoffice`); nicht installierte Programme werden weiterhin
  übersprungen, sind alle abgewählt, wird der Schritt mit Warnung übersprungen.
- Aufgefächerte Optionen (Standardwerte in Klammern): #1 DISM RestoreHealth
  (aus) und SFC zweiter Durchlauf (`auto`); #4 16 Bloatware-Programme
  einzeln (an) sowie die zwei Autostart-Unterpunkte Java Auto Updater (jusched)
  und JackettService (je an; Hinweis `Autostart · Autostart aus`); die
  summierende Unteroption "Bloatware-Autostarts deaktivieren" auf dem Hauptbild
  zeigt bei Teilbelegung `[·]` und schaltet mit der Leertaste zuerst alle aus
  (`[·]` → `[ ]` → `[x]` → `[ ]`); #6 MiKTeX-Paketdatenbank,
  MiKTeX-Pakete, MiKTeX-FNDB und LyX-Update (je an); #8 Steam, Ubisoft Connect,
  Epic Games Launcher, Knossos.NET, Meta Horizon Link, SideQuest und Rai Pal
  (je an); #10
  opencode, opencode-Plugins, OpenSpec, llmfit, pi, pi-Erweiterungen, Pester,
  PSScriptAnalyzer, JDownloader 2, BleachBit (winapp2.ini), OCCT und rea-agents
  (je an); #13 Linux-Systeme aktualisieren mit VirtualBox-Update (an, benötigt
  Admin-Rechte), den Remote-Linux-Geräten (beide an), "Neustart bei Bedarf
  ausführen" (aus) und "Neustart Remote-Geräte" (aus; zugleich als frei
  auswählbare Unteroption auf dem Hauptbild in der rechten Spalte); #15 AV- und
  Spyware-Definitionen mit den an den Hauptpunkt gekoppelten Definitionsupdates
  für Defender und Spybot (beide an) sowie Defender-Schnellscan (an) und
  Spybot-Systemscan (aus), die an die Haupt-Unteroption "Systemscan durchführen"
  gekoppelt sind und nur bei eingeschalteter Unteroption und ausreichenden
  Rechten wirksam sind; ein Spybot-Systemscan schlägt das Definitionen-Update
  weiterhin als Vorschlag vor. Die Haupt-Unteroption "Systemscan durchführen"
  zeigt auf dem Hauptbild `[x]`, wenn der Schalter aktiv ist und Defender-
  Schnellscan sowie Spybot-Systemscan aktiv sind, bei nur einer aktiven Scanart
  `[·]` und ohne aktive Scanart `[ ]`; die Leertaste rotiert über `[ ]`, `[·]`
  und `[x]` (siehe oben). #18 Benutzereigene Skripte (Hauptpunkt
  standardmäßig aus; initial `StartMenüCleaner` mit Admin-Rechten) einzeln
  schaltbar; #11 Benutzerdefinierte Verzeichnisse (an, sofern die Liste nicht
  leer ist; initial `%USERPROFILE%\Documents\temp\`) löscht die eingetragenen
  Verzeichnisse je nach Schalter samt Inhalt oder nur, falls leer (leer oder nur
  Verzeichnisverwaltungsdateien wie `desktop.ini` und `.DS_Store`); Einträge der
  letzten zehn Minuten und gesperrte Dateien bleiben erhalten. Wird #11
  abgewählt, wird die Option mit abgewählt; auf der Detailseite lässt sie sich
  bei verfügbarem Hauptpunkt manuell wieder aktivieren, ohne den Hauptpunkt als
  `[·]` anzuzeigen. Die drei Kernaufgaben Temporäre Verzeichnisse, Papierkorb
  und cleanmgr sind ebenfalls einzeln abwählbar und bilden gemeinsam den
  Zustand von #11. #17 Update-Cache (aus) ist auch bei abgewähltem Hauptpunkt
  Windows Update wählbar; wird Windows Update abgewählt, wird der Update-Cache
  automatisch mit abgewählt und bei abgewähltem Hauptpunkt auch isoliert
  ausgeführt. Eigenständige Unteroptionen (DISM RestoreHealth, Autostart-
  Unterpunkte, alte Logs, Entwickler-Caches, Benutzerdefinierte Verzeichnisse,
  Update-Cache) ändern die Anzeige ihres Hauptpunkts nicht.
- Abgeleitete Optionen werden als Modus `auto`/`on`/`off` gespeichert:
  `sfcSecondPass` (Standard `auto`: DISM + SFC; läuft nur nach gemeldeter
  Reparatur) und `devCache` (Standard `auto`: folgt der
  Datentraegerbereinigung; manuell ein-/ausschaltbar). Das Schema umfasst genau
  die 18 TUI-Hauptschritte, 62 Detailoptionen sowie die Listen
  `cleanupCustomDirectories`, `additionalProgramsDisabled` und `userScripts`;
  `cleanupCustomDirectories` enthält Objekte aus `path` (Zeichenkette) und
  `emptyOnly` (Wahrheitswert; `false` = samt Inhalt löschen, `true` = nur falls
  leer löschen), frühere String-Listen sind ungültig;
  `additionalProgramsDisabled` ist die Liste der abgewählten stabilen
  Programm-Ids; DISM RestoreHealth und SFC zweiter Durchlauf sind Detailoptionen
  zu #1, benutzerdefinierte Verzeichnisse und Entwickler-Caches zu #11 und zählen
  nicht als eigene Schritte. Weitere JSON-Felder sind `avSystemScan`,
  `virtualBoxUpdate`, `dismRestoreHealth`, `spybotUpdate`, `miktexPackageDatabase`,
  `miktexPackages`, `miktexFndb`, `lyxUpdate`, `gameSteam`, `gameUbisoft`,
  `gameEpic`, `gameKnossos`, `gameMetaHorizon`, `gameSideQuest`, `gameRaiPal`,
  `cliOpencode`, `cliOpencodePlugins`, `cliOpenspec`, `cliLlmfit`, `cliPi`,
  `cliPiExtensions`, `cliPester`, `cliPSScriptAnalyzer`, `cliJDownloader`,
  `cliBleachBit`, `cliOcct`, `cliReaAgents`, `defenderSignatures`,
  `defenderQuickScan`, `remoteLinuxReboot`, `remoteLinuxRebootForce`, die
  gerätespezifischen Auswahlschlüssel sowie die 18 booleschen
  `bloatwareNvidiaApp` bis `bloatwarePowerShell2` einschließlich
  `bloatwareJavaAutoUpdater` und `bloatwareJackettService`. Die JSON wird
  ausschließlich im aktuellen Schema geladen; ungültige, unvollständige oder
  veraltete Dateien werden verworfen, und die TUI bzw. das Skript fällt mit
  einem kurzen Hinweis auf die Standardwerte zurück. `-AllSteps` lässt die
  Detaileinstellungen auf ihren Standardwerten und schaltet nur die optionalen
  Zusatz-Unteroptionen aus (`javaStopProcesses`, `storeExternalUpdates`,
  `windowsUpdateCacheClear`, `spybotScan`, `condaAllEnvironments`,
  `cleanupOldLogs`, `cleanupCustomDirectoriesEnabled`); `-IncludeAllOptions`
  schaltet diese ein. `-AllSteps` setzt außerdem `additionalProgramsDisabled`
  auf den Standard zurück (alle Zusatzprogramme ausgewählt). Benutzereigene
  Skripte führt `-AllSteps` nur mit `-IncludeAllOptions` aus. DISM
  RestoreHealth ist bei `-AllSteps` aktiv; die abgeleiteten Modi `sfcSecondPass`
  und `devCache` bleiben auf `auto`.

**Paralleler Lauf:** Vor UAC, WSL-Abfrage und Temp-Verzeichnis prüft das Skript,
ob bereits eine Vollwartung aktiv ist. Die Lauf-Sperre
`%USERPROFILE%\WinMaintenance_active.json` (Startzeit, Prozess-ID und Modus)
wird von der ausführenden Instanz atomar nach der UAC-Erhöhung und vor den
Vorabprüfungen sowie dem Öffnen des TUI erworben. Ist bereits eine Vollwartung
aktiv, nennt die Konsole ihre Laufzeit (`Die vor x Minuten gestartete
Vollwartung ist noch aktiv.`) und öffnet interaktiv das TUI im reinen
Konfigurationsmodus: kein Countdown, keine UAC- oder WSL-Passwortabfrage, alle
Punkte änderbar, F2 speichert, Esc beendet; Enter und der automatische Start
sind mit Warnung gesperrt. Nicht-interaktive Aufrufe (`-UseSavedConfig`,
`-AllSteps`) enden mit Exit-Code **95**. Die Sperre wird am Laufende
freigegeben; dabei schließt das Skript das Dateihandle und entfernt
`WinMaintenance_active.json`. Nach einem Absturz gibt Windows das Dateihandle
automatisch frei; eine verbliebene Datei ohne offenes Handle blockiert keinen
neuen Lauf. Temp-Verzeichnis und Signale entstehen erst nach den
Vorabprüfungen unmittelbar vor dem eigentlichen Lauf.
Die Konfiguration `WinMaintenance.json` wird einmalig nach dem TUI vor dem
ersten Schritt gelesen; spätere Änderungen durch eine zweite Instanz
beeinflussen den laufenden Lauf nicht.

- Bereits während des Laufs im TUI gespeicherte Änderungen (F2) werden erst
beim nächsten Lauf wirksam.
- Ein paralleler Lauf wird nicht gestartet; die aktive Instanz bleibt unberührt.

Für unbeaufsichtigte Läufe (Task Scheduler, Skripte) gibt es Schalter:

| Option | Wirkung |
|---|---|
| `-UseSavedConfig` | Startet ohne TUI mit der gespeicherten `Scripts\WinMaintenance.json` (fehlt sie, gelten die Standardwerte). |
| `-AllSteps` | Startet ohne TUI alle Schritte; die Detaileinstellungen bleiben auf ihren Standardwerten, optionale Zusatz-Unteroptionen sind aus. Die irreversible DISM WinSxS-Bereinigung bleibt aus und wird nur mit `-IncludeAllOptions` aktiviert. |
| `-IncludeAllOptions` | Schaltet zusammen mit `-AllSteps` die optionalen Zusatz-Unteroptionen ein (ohne UAC bleiben die erhöhten aus). |
| `-SkipElevation` | Erzwingt den eingeschränkten Benutzermodus ohne UAC-Abfrage. Der TUI-Ablauf (Countdown, Auswahl, WSL-Abfrage) bleibt unverändert. |
| `-SkipWslUpdate` | Sperrt das Ubuntu-Update; es wird kein WSL-sudo-Passwort geprüft oder abgefragt. Frei mit allen anderen Optionen kombinierbar. |
| `-SkipRemoteLinuxUpdate` | Sperrt die Aktualisierung der Remote-Linux-Geräte; es wird weder eine SSH-Verbindung geprüft noch ein sudo-Passwort abgefragt; auch die Debug-Erreichbarkeitsprüfung am Laufende entfällt. Frei mit allen anderen Optionen kombinierbar. |
| `-NoPasswordPrompt` | Prüft nur vorhandene WSL- und Remote-Linux-Passwörter. Fehlt ein gültiger Zugang oder ist er falsch, werden das Ubuntu-Update bzw. das betroffene Remote-Gerät ohne jede Abfrage übersprungen. Frei kombinierbar. |
| `-DisableWatchdog` | Deaktiviert den Watchdog für diesen Lauf. Kein Schritt wird wegen einer Zeitüberschreitung abgebrochen; im TUI sind die Timeout-Werte ausgegraut und nicht änderbar. Während des Laufs schaltet die Taste `t` denselben Modus ein und wieder aus. |
| `-ConfigAction <Reset\|Backup\|Swap>` | Führt eine Konfigurationsaktion aus und beendet das Skript: `Reset` löscht `WinMaintenance.json` (Verhalten wie eine fehlende Datei), `Backup` kopiert sie nach `WinMaintenance.json-bak`, `Swap` tauscht beide. |
| `-TestServicing` | Prüft nur die Windows-Servicing-Erkennung: keine TUI, kein Tageslog, kein EventLog, keine Dateiänderung, keine UAC-Abfrage. Exit 0 = frei, 91 = Sperre aktiv, 90 = Prüfung nicht möglich. Mit `-Json` als JSON, mit `-ActivityWindowMinutes` (Standard 15) für das Zeitfenster. |
| `-Help` | Zeigt die vollständige Hilfe mit Syntax, Parameterbeschreibungen, Beispielen und Exit-Codes und beendet das Skript mit Exit-Code 0 - ohne TUI, UAC oder Wartung. Kurzform: `-h`; `--help` bindet ebenfalls auf denselben Schalter. |

`-UseSavedConfig`, `-AllSteps` und `-ConfigAction` sind eigene ParameterSets und
schließen sich dadurch gegenseitig aus; `-IncludeAllOptions` ist nur zusammen mit
`-AllSteps` zulässig. `-ConfigAction` läuft immer allein: Es unterbindet
UAC-Abfrage, TUI und jede WSL-Passwortprüfung. Fehlt beim `Backup` oder `Swap`
eine benötigte Datei, endet das Skript vor jeder UAC-Abfrage mit Exit-Code 96
und EventID 2012. Bei einem UAC-Neustart werden die Parameter unverändert
weitergegeben. `-DisableWatchdog` allein startet weiterhin das TUI;
nur die Timeout-Werte sind dort fest.

`-Help` (Kurzform `-h`, auch `--help`) ist in allen ParameterSets erlaubt und hat
Vorrang: Das Skript gibt die Hilfe aus und endet, bevor Modul, Konfiguration, UAC
oder TUI angefasst werden. Dieselbe vollständige Ausgabe liefert
`Get-Help .\Scripts\WinMaintenance.ps1 -Full`. `-?` beantwortet PowerShell selbst
mit der kurzen Standardansicht (Synopsis, Syntax, Beschreibung, Link); dieser
Schalter lässt sich nicht auf die vollständige Hilfe umbiegen.

**WSL-Passwort:** Bei einem Start mit einem Parameter außer `-SkipElevation` und
`-DisableWatchdog` gibt es höchstens eine Prüfung bzw. Abfrage. Liegt kein
gültiges Passwort vor, bleibt das Ubuntu-Update beim Start aus und wird mit
Warnung übersprungen. Im TUI ist der Schritt ohne apt-Distribution oder
gültiges Passwort zunächst deaktiviert; das Einschalten löst bei fehlendem
Passwort die Abfrage aus, und nur bei Erfolg bleibt er aktiv. `-SkipWslUpdate`
überspringt die Prüfung vollständig. `-NoPasswordPrompt` prüft nur ein
vorhandenes Passwort und deaktiviert das Ubuntu-Update sonst ohne jede Eingabe –
gedacht für automatisierte Abläufe.

**Remote-Linux-Zugang:** Vor dem TUI prüft `Confirm-RemoteLinuxSudoCredential`
je Gerät zuerst ein vorhandenes DPAPI-verschlüsseltes Passwort in den
gerätespezifischen Einträgen der gemeinsamen Secrets-Datei
`WinMaintenance.secrets` (`remote-linux-rpi3`, `remote-linux-rpi5`). Der
sudo-Test (`Test-RemoteLinuxSudoAccess -Detailed`) erkennt über Exit-Code 255,
Startfehler und Zeitüberschreitung zugleich eine nicht erreichbare
SSH-Verbindung; ein separater `ssh … true`-Aufruf entfällt. Nur wenn kein
gespeichertes Passwort vorliegt oder es ungültig ist, wird getestet, ob sudo
ohne Passwort (NOPASSWD) funktioniert; andernfalls wird einmalig interaktiv
ein Passwort abgefragt. Beide Geräte werden parallel geprüft.
Ein nicht erreichbares Gerät erzeugt keine Abfrage; das betroffene Gerät wird
im Schritt mit Warnung übersprungen. `-NoPasswordPrompt` unterbindet jede
Abfrage; `-SkipRemoteLinuxUpdate` überspringt die Vorprüfung und den Schritt
vollständig.

Alle Ausgaben werden in die Logdatei
`%USERPROFILE%\WinMaintenance_YYYY-MM-DD_HH-mm.log` geschrieben. Der Name
enthält die Startminute; jeder Lauf bekommt damit ohne Umbenennen eine eigene
Datei. Liegt in derselben Minute bereits ein Log oder eine Begleit-ZIP, ergänzt
der Name die Sekunde (`..._HH-mm-ss.log`), bei Bedarf mit Zähler. Bestehende
Logs und ZIPs bleiben unverändert. Die Kopfzeile jedes Laufs nennt
Skriptversion und Startzeit, z. B.
`=== Windows-Wartung V0.15.1 gestartet: 2026-11-06 13:42:17 ===`.
Direkt darunter folgt die Ausführungszeile mit der tatsächlich laufenden
Engine samt Edition und dem ursprünglichen Aufrufkontext, z. B.
`Ausfuehrung: PowerShell 7.7.1 (Core); Aufruf: ohne Administratorrechte
gestartet, per UAC neu gestartet.` Damit bleibt auch nach einem
Selbst-Neustart per UAC nachvollziehbar, ob das Skript ursprünglich ohne
Administratorrechte gestartet wurde. Bereits erhöhte Aufrufe erscheinen als
`Aufruf: bereits mit Administratorrechten gestartet`, der eingeschränkte
Modus als `Aufruf: eingeschraenkt ohne UAC (-SkipElevation)`.
Läuft die Single-File-Variante aus dem Deploy-Ordner, nennt die Kopfzeile
zusätzlich `(Single-File)`, z. B. `V0.43.1 (Single-File)`; das TUI zeigt
weiterhin die Endung `sf` (z. B. `v0.43.1sf`), damit sich Logs beider
Varianten eindeutig zuordnen lassen. Nach dem Start des Laufs bestätigt
das TUI ihn mit einer Zeile, die dieselbe Version nennt, z. B.
`Konfiguration gespeichert. Wartung wird gestartet. WinMaintenance v0.43.1`
(im Bundle `… v0.43.1sf`). Das TUI-Fenster holt sich dafür den Vordergrund und
setzt dazu einen eigenen Fenstertitel `WinMaintenance v<Version>`. Nach dem
ersten gezeichneten Bild prüft `Test-TuiWindowActive` den Fokus und fordert ihn
in den ersten zehn Sekunden erneut an, solange er fehlt (Rückfall auf
`SwitchToThisWindow`, wenn Windows den Wechsel verweigert). Läuft die Konsole in
einer Pseudokonsole (Windows Terminal), liefert `GetConsoleWindow` nur ein
verstecktes Hilfsfenster; `Get-TuiHostWindow` findet das sichtbare
Terminal-Fenster über seinen Titel (`EnumWindows`) und aktiviert dieses. Ein
Tastendruck beendet den Countdown damit ohne Mausklick.

ANSI-Farbsequenzen, NUL-Zeichen, Fortschrittsbalken und
mehrfache Leerzeilen werden beim Schreiben bereinigt; mehrzeilige
Fortschrittsausgaben (Chocolatey, SFC, DISM) werden auf den höchsten Stand
reduziert. Meldet ein Werkzeug dieselbe Zeile direkt hintereinander doppelt
(z. B. PSWindowsUpdate mit zwei identischen BITS-Warnungen), steht sie nur
einmal im Log; gleichlautende Zeilen mit anderem Inhalt dazwischen bleiben
erhalten. Die Defender-Abschnitte enthalten ein kurzes Ergebnis, die letzte
Zeile ist der Abschnitt `Zusammenfassung`. Jeder Schritt endet mit einer
Abschlusszeile; auch die zusammengeführten Hauptschritte #13 und #15 schreiben
eine eigene Abschnittsüberschrift und Abschlusszeile samt Start-/Abschlussereignis,
zwischen denen die Abschnitte ihrer Unterpunkte stehen. Beispiel:
`=== Datentraegerbereinigung erledigt nach 00:01:14.5 | 2026-11-03 09:35:42 ===`.
Übersprungene Schritte oder Unterpunkte stehen als
`=== <Name> uebersprungen | … ===` (z. B. `Windows-Updates`) mit
vorangestelltem `Grund: …` im Log, abgebrochene als `abgebrochen`
(z. B. bei `-WhatIf`), Fehler als `gescheitert` mit `Fehler: …` – damit ist
auch ohne EventLog erkennbar, ob und warum ein Schritt nicht ausgeführt wurde.
Die Zusammenfassung führt jeden manuell per `n` übersprungenen Hauptschritt als
`übersprungen` und nicht als `ausgeführt`; ausgeführt und übersprungen ergeben
zusammen wieder die Zahl der Hauptschritte. Die Ausgaben von `winget`, `sfc`
und den CLI-Tools werden mit der passenden Codepage dekodiert (`winget` unter
Windows PowerShell 5.1 ausdrücklich als UTF-8); Umlaute und Rahmenzeichen
bleiben lesbar.

Beim Start prüft das Skript die neueste Logdatei und zeigt den letzten Lauf an
(nur im erhöhten Prozess, der die Wartung wirklich ausführt). Fehlt die
Abschlusszeit oder der abschließende Error-Code, gilt der Lauf als
unvollständig: Die Meldung nennt den Startzeitpunkt aus der Kopfzeile und den
Error-Code 19 mit dem Zusatz „(Logdatei unvollständig, Lauf vermutlich
abgebrochen)“. Fehlt auch die Kopfzeile, dient das Erstellungsdatum der Datei
als Zeitstempel; die Meldung lautet dann, die Logdatei sei stark beschädigt
und unvollständig. Eine reine Startfehler-Zeile („nicht gestartet“, Exit-Code
99) hat weder Kopfzeile noch Zusammenfassung und wird daher wie jede
unvollständige Tagesdatei bewertet.

Scheitert ein Schrittprozess mit einem Exit-Code ungleich 0, schreibt der
Elternprozess das Gescheitert-Ereignis des Schritts (Versatz 3, z. B.
10803 für Spiele aktualisieren) ins EventLog.

Fehlerausgaben externer Werkzeuge (stderr) werden als Text ins Log übernommen
und beenden den Schritt nicht; maßgeblich ist der Exit-Code. Die privaten
Helfer `Write-NativeCommandOutput` und `Get-NativeCommandOutput` setzen dafür
`$ErrorActionPreference='Continue'` nur für die Dauer des Aufrufs. Ohne diese
Behandlung wertet Windows PowerShell 5.1 die erste stderr-Zeile als
abbrechende Ausnahme (beobachtet am 19.11.2026 bei `conda`).

Die Vollwartung schreibt zusätzlich ins
Windows-EventLog (Quelle `FullMaintenanceScript`): Start inklusive Version
(EventID 1001), Schritte (EventIDs nach [`EVENTIDS.md`](EVENTIDS.md)) – auch für
Temp-Verzeichnisse, Retrim je Laufwerk und die beiden Defender-Abschnitte –
sowie den Abschluss (1999). Der Abschlusstext in Ereignis 1999 und in der
Logdatei unterscheidet Erfolg
und Fehler: `Vollwartung ohne Fehler abgeschlossen in <Dauer>.` bei Exit-Code 0,
sonst `Vollwartung mit Fehlercode <Code> abgeschlossen in <Dauer>.`.
Bei mehreren gescheiterten Schritten folgt zusätzlich
`Gescheiterte Schritte: <Name> (Code <n>), …`; der Exit-Code nennt nur den
zuletzt gesetzten Schritt.
Die Ereignisstufe bleibt dabei `Information`; maßgeblich ist der Text.

Jeder Schritt hat einen Watchdog mit einer maximalen Laufzeit (Vorgaben siehe lokale
Backlog-Sammlung `Reports/IDEAS.md`).
Wrapper-Prozess (`CreateNoWindow`, umgeleitete Ausgabe). Dieser Prozess besitzt
kein Fenster, das auf `CloseMainWindow` reagieren könnte – ein sanfter Abbruch
über das Fenster ist deshalb in keinem Schritt möglich. Überschreitet ein
Schritt sein Zeitlimit, gilt eine Nachfrist von 30 Sekunden (EventID 2002, Typ
Warnung), in der er sich noch selbst beenden kann. Danach wird er samt
Prozessbaum gewaltsam beendet (EventID 2003, Typ Fehler); temporäre Aufgaben im
Benutzerkontext (Conda, CLI-Tools, Entwickler-Caches) werden dabei ebenfalls
gestoppt und entfernt. Die Datenträgerbereinigung beendet bei Zeitüberschreitung
sofort (`-ImmediateKillOnTimeout`), weil `cleanmgr` ohne eigenes Fenster läuft
und eine Nachfrist dort nichts bewirkt. Der Lauf setzt mit dem nächsten Schritt
fort; im Log erscheint die
Abschlusszeile mit dem Status `abgebrochen` und dem Grund
`Watchdog: Zeitlimit … überschritten`. `Invoke-MaintenanceStep` nimmt dafür
`-WatchdogMinutes` entgegen (0 deaktiviert den Watchdog für einen Schritt);
der Benutzerkontext-Lauf nutzt `-TimeoutMinutes`. Für Microsoft Store Updates
gilt ein Grundbudget von 4 Minuten plus 3 Minuten je gefundenem Update
(siehe Abschnitt Microsoft-Store-Updates). Beim Schritt `Defragmentierung` überwacht der
Watchdog jedes Laufwerk separat: HDDs (Defrag) mit 15 Minuten, SSDs (Retrim)
mit 4 Minuten, bei großen Volumes mehr (mindestens eine Minute je angefangenem
Terabyte, z. B. 8 Minuten bei 7,2 TB). Ein hängendes Laufwerk wird abgebrochen,
die übrigen werden weiter verarbeitet; nach einem harten Abbruch wartet der
Schritt 30 Sekunden, damit sich der Laufwerkoptimierungsdienst fängt. Der
Schritt erscheint anschließend als `abgebrochen`.

Der Watchdog lässt sich für einen ganzen Lauf abschalten: mit
`-DisableWatchdog` beim Start oder während des Laufs mit der Taste `t`; ein
weiteres `t` aktiviert ihn wieder. Im abgeschalteten Modus läuft die
Zeitmessung weiter, aber keine automatische Abbruchaktion greift – auch nicht
in den internen Wartezeiten von Store-, WSL- oder Werkzeugaufrufen. Die
Schritte dürfen dadurch beliebig lange laufen. Startet der Lauf mit
`-DisableWatchdog`, zeigt das TUI die Timeout-Werte ausgegraut und ohne
`←`/`→`-Bedienung; die gespeicherten Werte bleiben unverändert und gelten
wieder, sobald `t` den Watchdog erneut einschaltet. Das Umschalten erscheint
als EventID 2013 im Anwendungsprotokoll.

Nach jedem Schritt erscheint im Konsolenfenster eine Statuszeile mit Dauer und
Exit-Code, z. B. `SFC ScanNow in 12,3 Sekunden abgeschlossen, Exit-Code = 0`.

Während des Laufs bricht die Taste `n` den aktuellen Schritt ab und überspringt
ihn; danach läuft die Wartung mit dem nächsten Schritt weiter. Einmal `n`
beendet den Schritt sanft (30 Sekunden Karenz), zweimal `n` sofort. In beiden
Fällen entfallen die restlichen Teilabschnitte des laufenden Schritts. `Esc`
nimmt ein Überspringen zurück, solange der Schritt noch läuft. Ein `c`
während eines laufenden Überspringens (Stufe 1) wechselt zum Abbruch und
beginnt dort bei Stufe 1; bei Überspringen Stufe 2 ist der Schritt bereits
beendet (Hinweis mit EventID 2015). Ein `n` während eines Abbruchs der Stufen
1 bis 3 wechselt zum Überspringen und beginnt bei Stufe 1; bei Abbruch Stufe 4
ist der Prozessbaum bereits unterwegs, und der Wechsel wird mit EventID 2015
abgelehnt. Bei einem Wechsel wird zuerst die alte Signaldatei auf `0` gesetzt,
damit `n` und `c` nie gleichzeitig aktiv sind.

Während des Laufs beendet die Taste `c` den Durchlauf gestuft: einmal `c`
lässt den aktuellen Schritt zu Ende laufen, danach folgen keine weiteren
Schritte; zweimal `c` überspringt zusätzlich die restlichen Teilabschnitte des
laufenden Schritts; dreimal `c` beendet den laufenden Schritt nach 30 Sekunden
Karenz; viermal `c` beendet den Prozessbaum sofort. `Strg+C` wirkt wie die
vierte Stufe. `Esc` nimmt einen Abbruch der Stufen 1 bis 3 zurück, solange der
laufende Schritt noch nicht beendet ist; bei Stufe 3 gilt das während der
Karenz. Stufe 4 lässt sich nicht zurücknehmen. Ein in einem de-elevierten
Kindprozess gelesenes `c` wird über die Signaldatei an den Hauptprozess
weitergegeben, damit die Stufe nicht verloren geht. Bei Stufe 3 und 4 werden
auch die temporären Aufgaben im Benutzerkontext gestoppt und ihr Prozessbaum
beendet; der Wrapper beendet sich zusätzlich selbst, sobald der aufrufende
Wartungsprozess nicht mehr existiert (z. B. nach dem Schließen des Fensters).
Nach dem Ende des Schrittprozesses wird dessen Ausgabe höchstens 10 Sekunden
eingesammelt; hält ein Enkelprozess die Pipe offen, erscheint eine Warnung
(EventID 2016) und der Lauf fährt fort, statt zu blockieren. Meldet der
Kindprozess das Ende seiner Aktion, aber der Prozess läuft weiter, wird er nach
30 Sekunden Nachfrist beendet und der Schritt als erledigt gewertet. Endet der
Prozess innerhalb der Nachfrist von selbst, erscheint nur eine
Informationszeile im Tageslog; erst nach Ablauf der Nachfrist wird der
Prozessbaum beendet und EventID 2002 als Warnung protokolliert. Die Taste
`s` während des Laufs schaltet den Shutdown nach
Wartungsende ein; ein zweites `s` nimmt ihn zurück. Die Taste `r` schaltet
stattdessen den Neustart nach Wartungsende ein; ein zweites `r` nimmt ihn
zurück. Shutdown und Neustart schließen sich aus: Die zuletzt gewählte Aktion
gilt. Ist eine Aktion aktiv, wird auch bei einem Fehler-Exit-Code heruntergefahren
bzw. neu gestartet. Beide laufen mit 60 Sekunden Vorlauf (`shutdown /a` bricht
sie ab). Der Aufruf läuft über `Invoke-MaintenancePowerAction`; im Tageslog
steht vor der Zeile des Diagnose-Pakets zum Beispiel „Auf Benutzerwunsch wird
der Rechner 1 Minute nach Wartungsabschluss heruntergefahren (shutdown /s /t 60
/c "WinMaintenance abgeschlossen.").“ – beim Neustart analog mit `/r` und „neu
gestartet“. Eine Ablehnung durch `shutdown.exe` erscheint zusätzlich als
EventID 2008 im Anwendungsprotokoll. Die Taste `t` schaltet den Watchdog für
den restlichen Lauf aus und mit einem weiteren `t` wieder ein.

Während des Laufs zeigt das Skript zwei Fortschrittsbalken: den
Gesamtfortschritt und den Fortschritt des aktuellen Schritts. Beide beziehen
sich nur auf die in der TUI aktiven Schritte; die Statuszeile zeigt z. B.
`Schritt 1/1`, wenn nur Spybot-Update ausgewählt ist.

Der erste Balken heißt `Windows-Wartung`, der zweite `Hauptschritt #<n>`.
Beide sind gleich lang und beginnen an derselben Spalte. Im Balken steht links
der Prozentwert und die Nummer (`ca. 31%  |  Schritt 6/20:` bzw.
`ca. 13%  |  Unterpunkt 2/7:`), rechtsbündig folgt der Name des Schritts bzw.
des aktuellen Unterpunkts. Sonderzustände erscheinen zusätzlich als Marker in
geschweiften Klammern rechtsbündig im Balken mit einem Leerzeichen zum rechten
Rand (`{S}`/`{R}` am Gesamtbalken, `{n}`/`{c}` am Schrittbalken), z. B.
`Windows-Wartung [ca. 41%  |  Schritt 1/1: … Spiele aktualisieren {R} ]`.
In Windows PowerShell 5.1 und PowerShell 7 mit Ansicht `Classic` erlaubt
`Write-Progress` keinen Text innerhalb des grafischen Balkens; dort steht der
Marker rechtsbündig am Ende der Statuszeile des jeweiligen Balkens. Jeder Hauptschritt übergibt seine Unterpunkte
inzwischen ausdrücklich an `Invoke-MaintenanceStep -SubStepNames`; dadurch
erscheint `Unterpunkt i/n` auch beim ersten Lauf, ohne auf historische
Abschnittsmarker zu warten. Statische Listen (z. B. SFC, MiKTeX, Defender,
Store) stehen im Skript; dynamische Listen werden vor dem Schritt günstig
ermittelt: Laufwerke über `Get-Volume`, Conda-Environments über
`Get-CondaEnvironmentPath`, CLI-Werkzeuge und Entwickler-Caches über ihre
Definitionsfunktionen. ArtCraft, Java und VirtualBox zeigen ihre Phasen
(Prüfung/Installation bzw. Basisinstallation/Extension Pack), Bloatware seine
17 Einträge. Die Datenträgerbereinigung bleibt bei einem einzigen
`cleanmgr`-Aufruf für alle Volumes; sie zeigt die in den Detaileinstellungen
aktiven Unterpunkte Temp-Verzeichnisse, Papierkorb und cleanmgr.

Alle Abschlussmarker werden unabhängig von der Statusart ausgewertet:
`erledigt`, `uebersprungen`, `gescheitert` und `abgebrochen`, jeweils optional
mit `nach <Dauer>`. Ein übersprungener oder gescheiterter Unterpunkt zählt
damit ebenso als abgeschlossen wie ein erfolgreicher. Endet der Hauptschritt,
gelten noch offene Unterpunkte als beendet; der Balken bleibt nicht auf einem
offenen Eintrag stehen. Die Temp-Bereinigung läuft mit `-SkipStepLog` innerhalb
von Schritt 11, und Schritt 10 wird erst nach JDownloader, BleachBit und OCCT
abgeschlossen. Erfolgreiche Defragmentierungs- und Retrim-Laufwerke schreiben
ihren Abschlussmarker wieder ins Log.

Die erwarteten Laufzeiten kommen aus einem rollierenden Median der jüngsten
Tageslogs (bis zu 12 Läufe, je Schritt bis zu 10 Beispiele). Liegen weniger als
zwei Läufe vor, gilt der eingebaute Vorgabewert. Der Balken folgt einer
asymptotischen Zeitkurve: Bei der erwarteten Dauer steht er etwa bei 71 %,
danach nähert er sich langsam 99 %. So bleibt er auch bei unbekannten
Verläufen in Bewegung, ohne vorzeitig 100 % zu behaupten.

Zwischenergebnisse korrigieren ihn nach oben: ein vom Werkzeug gemeldeter
Prozentwert (`sfc`: „Überprüfung 31 % abgeschlossen.“, DISM:
Fortschrittsbalken), der Abschluss eines Unterabschnitts (z. B. Steam innerhalb
von „Spiele aktualisieren“) mit seinem historischen Zeitanteil, und die
tatsächliche Dauer bereits erledigter Schritte im Gesamtbalken. Der angezeigte
Prozentwert fällt nie zurück. Bei umgeleiteter Ausgabe (Task Scheduler, CI) oder
gesetztem `WINMAINTENANCE_TEST_NO_PROGRESS=1` bleibt die Anzeige aus.

Sonderzustände erscheinen auf einen Blick als Balkenfarbe und als kurzer Marker
rechtsbündig im Balken bzw. in der Statuszeile:

| Balken | Zustand | Auslöser | Farbe | Marker |
|---|---|---|---|---|
| Gesamt (`Windows-Wartung`) | Shutdown nach Wartungsende | `s` | Rot | `{S}` |
| Gesamt (`Windows-Wartung`) | Reboot nach Wartungsende | `r` | PS 5.1: Cyan (schwarze Schrift); PS 7: Magenta (Dunkelviolett) | `{R}` |
| Einzelschritt (`Hauptschritt #n`) | Überspringen | `n` | PS 5.1: Cyan (schwarze Schrift); PS 7: Magenta (Dunkelviolett) | `{n}` |
| Einzelschritt (`Hauptschritt #n`) | Abbruch | `c` | Rot | `{c}` |

Im Normalzustand bleibt die Standardfarbe unverändert. In **PowerShell 7 mit
Ansicht `Minimal`** wird jeder Balken einzeln über eine ANSI-Farbsequenz vor der
Aktivität eingefärbt; die Marker und die Breiten bleiben dabei gleich, weil
SGR-Sequenzen bei der Breitenberechnung nicht zählen. In **Windows PowerShell
5.1** und in **PowerShell 7 mit Ansicht `Classic`** färbt `Write-Progress` die
gesamte Fortschrittsfläche gemeinsam über
`$Host.PrivateData.ProgressForegroundColor`/`ProgressBackgroundColor` (Rot
gewinnt gegenüber Magenta); die Marker am rechten Rand der beiden Balken bzw.
Statuszeilen zeigen dort weiterhin genau, welcher Zustand welchen Balken
betrifft. Unter **Windows PowerShell 5.1** werden Magenta-Zustände klassisch
als `Cyan` mit `Black` (Vordergrund `Black`, Hintergrund `Cyan`) dargestellt;
unter **PowerShell 7 mit Ansicht `Classic`** bleibt es unverändert bei `White`
auf `DarkMagenta`. Eine Änderung der Konsolen-Farbtabelle findet nicht statt.
Zuvor wurde Orange über `DarkYellow` (Index 6) dargestellt, das auf manchen
Rechnern nahezu weiß erscheint; der frühere temporäre Paletteneingriff auf
RGB (255,135,0) wirkte unter modernem PowerShell/Windows Terminal nicht
zuverlässig. Die ANSI-Ansicht verwendet passend Magenta (`38;5;201`). Die
Originalfarben werden beim ersten Eingriff gespeichert und bei Normalzustand,
beim Schließen des Schrittbalkens sowie am Laufende wiederhergestellt.
Unter **Windows PowerShell 5.1** zeichnet `Write-Progress` klassisch am oberen
Fensterrand (ab Zeile 3, etwa 8 Zeilen hoch). Damit die Steuerungshinweise
(`t`, `n`, `c`, `Esc`, `r`/`s`) nicht überdeckt werden, fügt `TUI.ps1` vor
ihnen unter PS5 acht Leerzeilen ein; unter PowerShell 7 bleibt die Ausgabe
unverändert.

### Eingeschränkter Benutzermodus (ohne UAC)

Wird die UAC-Erhöhung abgebrochen oder schlägt sie fehl, bricht das Skript
nicht ab. Es läuft im Benutzerkontext weiter und deaktiviert beim Start alle
Schritte bzw. Detailoptionen, die Administratorrechte benötigen (SFC/DISM,
Chocolatey, Bloatware, DISM WinSxS-Bereinigung, MiKTeX-Shared-Setup, Java,
ArtCraft, VirtualBox-Update, Datenträgerbereinigung, Defragmentierung, Windows
Update). `-SkipElevation` erzwingt diesen Modus ohne UAC-Abfrage; der TUI-Ablauf
bleibt dabei unverändert. Die Definitionsupdates von Defender und Spybot laufen
ohne Erhöhung; die Unteroption "Systemscan durchführen" mit Defender-Schnellscan
und Spybot-Systemscan bleibt ohne UAC aus. Die TUI zeigt den Hinweis „Ohne UAC
(Admin-Freigabe) sind manche Wartungsschritte nicht zugänglich.“ und stellt die
betroffenen Zeilen ausgegraut und abgewählt dar; sie lassen sich nicht
einschalten, und auch erhöhte Unteroptionen sind gesperrt. Die gespeicherte
Auswahl bleibt erhalten und gilt beim nächsten erhöhten Lauf wieder. Nach dem
Start meldet die Konsole „Das Wartungsskript läuft im eingeschränkten
Benutzermodus ohne UAC-Freigabe.“, das Tageslog nennt zusätzlich die nicht
verfügbaren Schritte (EventID 2010).
Nutzbar bleiben Spiele/Launcher, CLI-Tools, Conda, Linux-Systeme (WSL und Remote
Linux; VirtualBox und Systemscan eingeschränkt), AV- und Spyware-Definitionen
(ohne Systemscan), JDownloader, BleachBit, Microsoft Store und die
Abschlussmeldung. Im eingeschränkten Modus erscheinen keine
UAC-Abfragen. Programm-Updates, die Administratorrechte verlangen (Rai Pal
unter `Program Files`, LyX außerhalb des Benutzerprofils, OCCT unter
`Program Files\Zubehoer`), werden ohne Download mit Warnung übersprungen;
Datenabfrage, Datenbasis-Aktualisierung
und Spielescan laufen weiter, soweit sie ohne Erhöhung möglich sind. Einen
eigenen Exit-Code gibt es dafür nicht; **99** bleibt für eine abgebrochene
Erhöhung reserviert.

MiKTeX bildet einen Sonderfall: Das Skript ermittelt **vor** der TUI und vor
der Rechteprüfung, ob ein Shared-Setup oder ein Benutzer-Setup vorliegt
(`Get-MikTexCommand` und `Test-MikTexSharedSetup`, Ergebnis im Vorab-Log). Ein
Benutzer-Setup läuft ohne `--admin` im Benutzerkontext und bleibt deshalb auch
ohne UAC wählbar; der TUI erhält dafür `-MikTexNoElevation`. Gesperrt wird
MiKTeX nur bei einem Shared-Setup oder wenn das Setup nicht ermittelbar ist
(konservativ). EventID 2010 nennt MiKTeX entsprechend nur in diesen Fällen als
nicht verfügbar.

### Exit-Codes und EventIDs

Der Exit-Code entspricht der **Position des Schritts** im Ablauf (1–18; Position
19 ist die Zusammenfassung). **19** bedeutet: Der Lauf endete vor der
Zusammenfassung (harter, unkontrollierter Abbruch, z. B. Konsolenfenster
geschlossen); ein kontrollierter Abbruch (**97**) schreibt die Zusammenfassung
noch und hinterlässt eine vollständige Logdatei. Die Bereiche **90–99** sind
für skripteigene Codes reserviert: **99** ist für eine abgebrochene
UAC-Erhöhung reserviert (die Wartung läuft stattdessen eingeschränkt), **98**
Fehler beim Finalisieren der Logdateien, **97** Benutzerabbruch während des
Laufs (`c` oder `Strg+C`), **95** ein aktiver paralleler Lauf (siehe oben),
**96** Parameter- oder Konfigurationsfehler.
Teil-Exit-Codes sind Bitmasken der Einzelaktionen eines Schritts.

Die vollständige Übersicht – Schrittpositionen, reguläre Exit-Codes,
Teil-Exit-Codes und alle EventIDs je Schritt – steht zentral in
[`EVENTIDS.md`](EVENTIDS.md). Diese Datei ist die verbindliche Quelle; bei
Änderungen an Schritten oder Ereignissen wird sie im selben Commit
aktualisiert. Die EventIDs der Schritte folgen dem Schema
`10000 + Schritt-ID * 100 + Versatz` (Start, Abschluss, übersprungen,
gescheitert, Info, Warnung, Fehler).

| Bereich | Bedeutung |
|---:|---|
| 0 | Erfolg |
| 1–20 | Position des Schritts im Ablauf |
| 21 | Zusammenfassung nicht erreicht (harter Abbruch) |
| 95 | Paralleler Lauf aktiv; neuer Wartungslauf abgelehnt (interaktiv nur Konfigurationsmodus) |
| 90-97 | reserviert; 97 = Benutzerabbruch während des Laufs, 96 = Parameter- oder Konfigurationsfehler, 95 = aktiver Parallellauf |
| 98 | Finalisierung der Logdateien fehlgeschlagen |
| 99 | reserviert (UAC-Erhöhung abgebrochen; Wartung läuft eingeschränkt) |

### Temporäres Arbeitsverzeichnis

Das Hauptskript legt parallel zu `WinMaintenance.json` und
`WinMaintenance.secrets` das Verzeichnis `temp_WinMaintenance` an (im Repo
unter `Scripts`, im Bundle unter `Deploy`). Alle temporären Dateien des Laufs
entstehen darin: die
Abbruch-, Skip- und Watchdog-Signale, Staging- und Diagnoseordner,
Kontext-Wrapper, Hilfsskripte, Downloads und Ausgabedateien. Am Laufende
entfernt das Skript das Verzeichnis vollständig, auch bei Abbruch oder Fehler
(`finally`). Lässt es sich am Skriptort nicht anlegen oder beschreiben, wird
`temp_WinMaintenance` im systemeigenen Temp-Verzeichnis verwendet; ist auch
das nicht möglich, bleibt das systemeigene Temp-Verzeichnis selbst die Basis.
Kindprozesse erhalten den Pfad über `WINMAINTENANCE_TEMP_ROOT`. Die
Temp-Bereinigung nimmt das Verzeichnis aus, damit die Dateien des laufenden
Schritts erhalten bleiben.

### Diagnose-Paket

Scheitert ein Schritt oder läuft er in den Watchdog-Timeout, sammelt das
Skript die Informationen zunächst in einem Staging-Ordner und fasst sie am
Laufende zu **einer** ZIP unmittelbar neben dem Log zusammen. Die
Aufnahmeordner und Schritt-Steuerdateien liegen seit 0.50.0 im temporären
Arbeitsverzeichnis `temp_WinMaintenance`, nicht im Benutzer-Temp (davor
`%LOCALAPPDATA%\WinMaintenance\staging`). Die Datenträgerbereinigung leert das
Benutzer-Temp als ersten Unterpunkt und hätte die Aufnahme vor dem
Watchdog-Kill sonst gelöscht (Lauf 13.12.2026: `cleanmgr`).

```
%USERPROFILE%\WinMaintenance_2026-11-28_23-58.zip
```

Es entsteht kein separates Diagnoseverzeichnis. Die ZIP trägt denselben
Basisnamen wie die Logdatei. Da jeder Lauf einen eigenen Namen hat, werden
weder Log noch ZIP umbenannt. Ein vorhandenes Altverzeichnis
`%USERPROFILE%\WinMaintenance_Diagnose` wird beim Start unter
`Altbestand_WinMaintenance_Diagnose\` in die ZIP übernommen und danach
entfernt.

Inhalt: je Fehler ein Abschnittsordner `<yyyy-MM-dd_HH-mm-ss>_<Schritt>\`
mit den folgenden Dateien; im Wurzelverzeichnis zusätzlich `tageslog.txt` mit
der vollständigen Tagesdatei.

| Datei | Zweck |
|---|---|
| `zusammenfassung.txt` | Schritt, Status, Schritt- und Kind-Exit-Code, Dauer, Meldung, Engine, Erhöhung, Modulversion, Git-Commit |
| `umgebung.txt` | Betriebssystem, Kultur, Arbeitsverzeichnis, Laufwerke mit freiem Platz |
| `prozesse.txt` | laufende Prozesse nach dem Abbruch (PID, Eltern-PID, Startzeit, Arbeitsspeicher, CPU-Zeit, Threadanzahl, Kommandozeile) |
| `prozesse-vor-abbruch.txt` | dieselbe Aufnahme vor Karenz und Kill; zeigt den hängenden Prozessbaum (nur bei Watchdog-, Abbruch- oder Skip-Beendigung) |
| `ereignisse.txt` | letzte 50 Ereignisse der Quelle `FullMaintenanceScript` (6 Stunden) |
| `setupcln-log.txt` | letzte 200 Zeilen aus `setupact.log`, u. a. der Fortschritt von `cleanmgr` je Laufwerk |
| `aktion.ps1` | Quelltext der ausgeführten Schrittaktion |
| `schritt-ausgabe.txt` | eingefangene Standardausgabe und -fehler des Schritts |
| `aufnahmen/` | Staging- und Kindprotokolle, die beim Abbruch oder bei einem zwangsweise beendeten Schritt gesichert wurden |
| `konfiguration.json` | TUI-Konfiguration, falls vorhanden |
| `WinMaintenance.psd1` | Modulmanifest (Version, ReleaseNotes) |

Jeder Abschnitt erzeugt genau eine Logzeile (`Diagnose: … gesammelt in …`).
Konsole und Log nennen am Laufende den Pfad (`Diagnose-Paket: …`); das
EventLog erhält einmalig EventID **2004** (erstellt) bzw. **2005** (nicht
erstellbar). Ein Paket entsteht nur bei Fehlern und Timeouts, nicht bei Erfolg
oder einem sanften Skip. Der Store-Schritt ist eingeschlossen: Scheitert er im
Benutzerkontext, erzeugt der erhöhte Elternprozess den Abschnitt. Bewusst
nicht enthalten: Speicherabbilder (Größe, Rechte, vertrauliche Daten) und
Werkzeuglogs außerhalb der Tagesdatei. Die Schrittausgabe wird auf die letzten
4 MB gekürzt. Verknüpfungen (Junctions/Symlinks) in einem Abschnitt werden
nicht mitgezippt; nur reguläre Dateien und Verzeichnisse gelangen ins Paket.

Eine Ausnahme von der Skip-Regel gilt für zwei Sonderfälle: Wird der
Schritt-Prozess nach der Karenz zwangsweise beendet (zweites `n`, abgelaufene
30 Sekunden) oder hatte der Schritt sich bereits selbst als `erledigt`
gemeldet, entsteht ein Abschnitt mit `Status: uebersprungen` und den unter
`aufnahmen/` gesicherten Benutzerkontext- und Kindprotokollen. So bleibt
beispielsweise ein nach seiner Abschlussmeldung hängender Schritt
auswertbar, ohne dass jedes gewollte `n` ein Paket erzeugt.

Exit-Code **0** bedeutet Erfolg. Die Zusammenfassung hat keinen eigenen
Schritt-Fehlercode; sie protokolliert den endgültigen Gesamt-Exit-Code. Kann
die Zusammenfassung weder im Benutzerkontext noch im erhöhten Fallback
finalisiert werden, setzt das Skript den übergeordneten Exit-Code **98**.

## Modulfunktionen

### Öffentliche Funktionen (`Public/`)

| Funktion                       | Zweck                                                        |
|--------------------------------|--------------------------------------------------------------|
| `Start-WindowsMaintenance`     | Sitzung starten: EventLog-Quelle, Logverzeichnis, Stopwatch  |
| `Invoke-SfcScan`               | Systemdateiprüfung (`sfc /scannow`), Ergebnisauswertung Clean/Repaired/Failed/Unknown |
| `Repair-ComponentStore`        | Komponentenstore reparieren (`DISM /ScanHealth`, bei Bedarf `RestoreHealth`), Ergebnisauswertung |
| `Invoke-ComponentStoreCleanup` | Komponentenspeicher bereinigen (`DISM /Online /Cleanup-Image /StartComponentCleanup`), standardmaessig aus |
| `Invoke-DiskCleanup`           | Datenträgerbereinigung (`cleanmgr /sagerun:1`, nur Handler der Allowlist; DownloadsFolder, Recycle Bin, Treiber- und Sprachpakete ausgenommen); Papierkorb in eigenem Prozess, nach Timeout ein zweiter Versuch; `-SkipRecycleBin` und `-SkipCleanMgr` für die Detailauswahl |
| `Clear-TempDirectory`          | Temporäre Verzeichnisse leeren (erhöht; gesperrte Dateien werden übersprungen) |
| `Clear-CustomCleanupDirectory` | Benutzerdefinierte Verzeichnisse samt Inhalt (`-Path`) oder nur falls leer (`-EmptyOnlyPath`, leer oder nur Verzeichnisverwaltungsdateien wie `desktop.ini`/`.DS_Store`) entfernen; 10-Minuten-Regel, gesperrte Einträge und Verknüpfungen bleiben erhalten, Pfade werden geprüft |
| `Invoke-UserScript` | Benutzereigene Skripte (PowerShell, Batch, VBScript/JScript/WSF) als eigene Prozesse mit Zeitlimit ausführen; Admin-Skripte erhöht, Benutzer-Skripte de-eleviert, Ausgabe und Exit-Code im Log |
| `Clear-WindowsUpdateCache`     | Windows-Update-Download-Cache sicher leeren (`wuauserv`/`bits`/`dosvc` stoppen, Cache löschen, Dienste wieder starten) |
| `Optimize-Drive`              | Defragmentierung (HDD) bzw. Retrim/TRIM (SSD)                |
| `Update-ChocolateyPackage`    | `choco upgrade all -y` (bei Bedarf erhöht, UAC)              |
| `Update-AdditionalProgram`    | Schritt "Zusatzprogramme aktualisieren": 30 Programme aus dem Programm-Inventar (23 `sinnvoll automatisierbar` plus 7 freigegebene aus den übrigen Rubriken) über winget sowie LibreOffice mit Help Packs über die offiziellen MSI-Installer aktualisieren (erhöht); laufende Programme werden übersprungen, Fehler je Programm als Warnung protokolliert |
| `Update-LibreOffice`          | LibreOffice innerhalb der vorhandenen Release-Linie (Major.Minor; LTS bleibt LTS, Fresh bleibt Fresh) aktualisieren; Help Packs nur für bereits installierte Sprachen, offizielle MSI mit `/qn /norestart` |
| `Remove-Bloatware`            | Unerwünschte Programme entfernen (Registry/Appx/Dienste, erhöht); `-ExcludeName` nimmt einzelne Programme aus |
| `Update-MikTexPackage`        | MiKTeX-Paketdatenbank und Pakete aktualisieren (Shared-Setup mit `--admin` erhöht, Benutzer-Setup ohne `--admin` im Benutzerkontext), danach LyX über den offiziellen Installer (laufendes LyX wird übersprungen); Skip-Schalter `-SkipPackageDatabase`, `-SkipPackages`, `-SkipFndb`, `-SkipLyX` |
| `Update-JavaRuntime`          | Oracle JRE 8 (x64/x86) über `winget` aktualisieren, JAVA_HOME bei Bedarf nachziehen (erhöht) |
| `Update-VirtualBox`           | VirtualBox über `winget` aktualisieren, Extension Pack auf dieselbe Version bringen (erhöht) |
| `Update-CliTool`              | `opencode update`, `opencode plugin update`, `openspec update` (Standalone-CLI nur bei neuerer Version zusätzlich `openspec install`), `llmfit update`, `pi update`, `pi update --extensions` (Benutzerkontext); je Engine zusätzlich Pester (Manifest-Pin) und PSScriptAnalyzer (nur falls bereits installiert); mit `-IncludeCompanionTools` zusätzlich rea-agents, JDownloader, BleachBit und OCCT; Skip-Schalter je Werkzeug/Pester/PSScriptAnalyzer/Zusatzwerkzeug (`-SkipReaAgents` usw.) |
| `Update-ReaAgents`            | Globales npm-Paket `rea-agents` über `rea update --json` aktualisieren; vorhandene Frida-Bindung bei `module-load-failed` über den von rea gemeldeten Recovery-Befehl wiederherstellen und erneut prüfen; vorhandenen OpenCode-Skill und REA-MCP-Konfiguration abgleichen, `disabled: true` bleibt erhalten (Benutzerkontext) |
| `Update-CondaPackage`         | conda und optional alle Environments außer `base` (Benutzerkontext) |
| `Clear-DevCache`              | Entwickler-Caches leeren (pip, NuGet; prüft .NET-SDK und pip-Fallback; Benutzerkontext) |
| `Confirm-WslSudoCredential`   | WSL-sudo-Passwort prüfen/erfragen und verschlüsselt ablegen  |
| `Update-WslDistribution`      | apt-Update in der WSL-Distribution (sudo, Benutzerkontext)   |
| `Confirm-RemoteLinuxSudoCredential` | SSH- und sudo-Zugang je Remote-Linux-Gerät prüfen/erfragen und DPAPI-verschlüsselt ablegen (gespeichertes Passwort zuerst, NOPASSWD nur als Rückfall) |
| `Update-RemoteLinuxSystem`    | Remote-Linux-Geräte per SSH aktualisieren: apt-Update, Header-Pflege, full-upgrade, autoremove/autoclean, optionaler Neustart (`-RebootIfRequired`, `-ForceReboot`) |
| `Test-RemoteLinuxReachability` | Debug am Laufende: Remote-Linux-Geräte per SSH (BatchMode, ohne sudo/Passwortabfrage) auf Erreichbarkeit prüfen und bestmöglich Boot-ID, Uptime, Kernel, Systemzustand, Temperatur, Throttling, fehlgeschlagene Einheiten und letzte Journal-Fehlerzeilen sammeln; Nicht-Erreichbarkeit ist kein Fehler |
| `Invoke-DefenderMaintenance`  | Defender-Signaturen + Schnellscan; getrennt abwählbar mit `-SkipSignatureUpdate` / `-SkipQuickScan`; wartet auf eine laufende Schnellpruefung (`-ExistingScanWaitMinutes`, Standard 4) |
| `Update-Spybot`               | Spybot-Signaturen und Programm aktualisieren; optional System-Scan mit Bereinigung (erhöht); Update und Scan getrennt abwählbar (`-SkipSignatureUpdate`) |
| `Update-ArtCraftApplication`  | ArtCraft-Suite inklusive ArtCraft selbst, Launcher und darüber installierte Programme headless über MSI aktualisieren (erhöht, eine UAC-Abfrage) |
| `Update-GameLauncher`         | Schritt "Spiele aktualisieren": Steam, Ubisoft Connect, Epic Games Launcher, Knossos.NET, Meta Horizon Link, SideQuest und Rai Pal in dieser Reihenfolge; Standard-Watchdog 29 Minuten, bei realen Steam-Restdownloads adaptiv erweitert; Skip-Schalter je Anbieter |
| `Update-SideQuest`            | SideQuest über das offizielle GitHub-Release aktualisieren: `latest.yml`-SHA-512 prüfen, Setup still mit `/S` installieren; laufendes SideQuest wird übersprungen |
| `Update-SteamClient`          | Steam-Client und ausstehende Spiel-Downloads aktualisieren (Benutzerkontext, `-silent -login`, aktiviert pausierte/zurueckgestellte Manifeste, `steam://validate/<AppID>`, danach `-shutdown`) |
| `Update-JDownloader`          | JDownloader 2 headless aktualisieren (`-forceupdate`), Downloads für den Lauf deaktiviert, Benutzerkontext; läuft mit Schritt 10 (CLI-Tools) |
| `Update-BleachBitWinapp2`     | `bleachbit_console.exe --update-winapp2`, Größe und Stand der `winapp2.ini` im Log (Benutzerkontext); läuft mit Schritt 10 (CLI-Tools) |
| `Update-Occt`                 | Portable `OCCT.exe` unter `Program Files\Zubehoer` gegen das neueste `OCBase.OCCT.Personal`-Winget-Manifest prüfen, SHA-256/Signatur prüfen und `OCCT.exe` ersetzen (`OCCT.config.json` bleibt erhalten; erhöht); läuft mit Schritt 10 (CLI-Tools) |
| `Install-PendingWindowsUpdate`| Windows-Updates (PSWindowsUpdate; fehlt es: Skip)             |
| `Update-StoreApplication`     | Microsoft-Store-Updates über `store.exe`, mit Nachkontrolle und Versionsvergleich (Benutzerkontext) |
| `Update-StoreExternalApplication` | Unteroption zu Schritt 16: Store-fremde Anwendungen (z. B. KeePassXC) über winget aktualisieren, Installationsort bleibt erhalten |
| `Stop-WindowsMaintenance`     | Zusammenfassung/EventLog (Benutzerkontext)                   |

`Update-ChocolateyPackage` beendet Anwendungen, die ein Setup nach dem Upgrade
selbst startet, sofern sie nicht schon vor dem Upgrade liefen. Betroffen ist
derzeit **Ollama** (Tray-App `ollama app` und Server `ollama`): Der Installer
startet beide nach dem Update, ohne dass der Benutzer sie angefordert hat. Die
Liste steht in `Get-InstallerStartedApplication`; die Bereinigung läuft auch
nach einem fehlgeschlagenen Upgrade und schreibt eine Zeile ins Tageslog
(`Ollama: vom Installer gestartet und wieder beendet …` bzw.
`Ollama: lief bereits vor dem Update - nicht beendet.`).

Antwortet Windows Installer mit **1618** („ein anderer
Installationsvorgang läuft“), wartet der Schritt bis zu drei Minuten auf
dessen Ende und wiederholt `choco upgrade all -y` genau einmal. Bleibt es
bei 1618, endet der Schritt als `übersprungen`, nicht als Fehler; der Lauf
setzt fort und der nächste Lauf versucht es erneut. 1618 ist **kein**
Neustart-Signal. Ein tatsächlich ausstehender Neustart wird separat über
`Test-PendingReboot` erkannt (Component Based Servicing, Windows Update und
`PendingFileRenameOperations`) und vor dem TUI als Hinweiszeile angezeigt;
im Tageslog und in der Zusammenfassung stehen zusätzlich die auslösenden
Einträge, im EventLog die Warnung 2017.

`Update-AdditionalProgram` ist Schritt 3 (`Zusatzprogramme aktualisieren`,
TUI-Position #3, Gruppe `Updates`, standardmäßig aktiv, Watchdog 30 Minuten).
Der Schritt umfasst die feste winget-Auswahl in
`Private/Get-AdditionalProgramDefinition.ps1` mit 30 Programmen aus dem
Programm-Inventar vom 22.12.2026: 23 aus der Rubrik `sinnvoll automatisierbar`
(7-Zip, AllDup, Anki, Arduino IDE, calibre, Everything, FreeTube, Futuremark
SystemInfo, IrfanView, KVIrc, Mp3tag, qFlipper, Raspberry Pi Imager, Registry
Finder, Resource Hacker, StepMania 5, SumatraPDF, Total Commander, Universal
Radio Hacker, Winaero Tweaker, Winamp, WinRAR, XnView MP) sowie 7 per
`Entscheidung = WAHR` freigegebene Programme der übrigen Rubriken
(MusicBrainz Picard, SDRangel, Gpg4win, Synology Image Assistant, Virtual
Desktop Streamer, cyberJack Driver Package, Epson Printer Driver Security
Support Tool). Bewusst nicht aufgenommen sind `aMule`, `EliteG19s`,
`Pothos SDR environment`, `Sqirlz Morph`, `DVDFab 13`, `reWASD` und `TrackIR`;
`Virtual Desktop Service` wird über den Streamer aktualisiert,
`Total Commander 64+32-bit` ist nur der zweite Registry-Eintrag derselben
Installation.

Der gemeinsame Katalog `Get-AdditionalProgramCatalog` ergänzt LibreOffice als
Eintrag `libreoffice` und kennzeichnet winget-Programme als `winget:<ID>`.
`Get-WingetUpdateDefinition` delegiert an die feste Liste und behält den
Integrationstest-Schalter `WINMAINTENANCE_TEST_WINGET_APPS=1`. In den
Detaileinstellungen von #3 lässt sich jedes dieser Programme einzeln abwählen
(`additionalProgramsDisabled`); die Ausführung überspringt die abgewählten
Einträge über `-ExcludeId` und nennt sie in der Bilanz als `abgewaehlt`. Fehlt
winget, läuft LibreOffice weiter; ist nur LibreOffice abgewählt, laufen die
winget-Programme weiter. Sind alle Programme abgewählt, wird der Schritt mit
Warnung 10302 übersprungen.

Der Schritt läuft im erhöhten Hauptprozess; ohne Erhöhung wird er mit Warnung
10302 übersprungen (keine UAC-Abfrage). Je winget-Programm prüft er zuerst, ob
ein in der Definition genannter Prozess läuft: Dann wird das Update
übersprungen und gemeldet, es werden keine laufenden Programme beendet. Die
Prüfung auf Installation und die Versionsnachkontrolle nutzen `winget list
--id <ID> --exact --source winget`; ein nicht installiertes Programm wird ohne
Warnung übersprungen. Das Update selbst läuft als `winget upgrade --id <ID>
--exact --source winget --silent --disable-interactivity
--accept-package-agreements --accept-source-agreements`. Exit-Code `0` sowie
`3010`/`1641` gelten als Erfolg (bei `3010`/`1641` mit Neustarthinweis),
`-1978335189` als „bereits aktuell“. Andere Exit-Codes und unerwartete Fehler
werden je Programm als Warnung 10305 protokolliert; die übrigen Programme
laufen weiter. Fehlt `winget`, wird nur die winget-Liste mit Warnung 10305
übersprungen; die LibreOffice-Aktualisierung läuft trotzdem. Der Schritt endet
am Ende als `erledigt` mit einer Bilanzzeile (geprüft, aktualisiert, aktuell,
übersprungen, fehlgeschlagen).

`Update-LibreOffice` läuft im selben Schritt (EventID-Block 103xx) und bleibt
innerhalb der installierten Release-Linie (Major.Minor): Eine LTS-Installation
bleibt auf ihrer LTS-Linie, eine Fresh-/Bleeding-Edge-Installation auf ihrer
Fresh-Linie. Die Zielversion stammt aus der offiziellen Stable-Übersicht
(`https://download.documentfoundation.org/libreoffice/stable/`); Hauptpaket
und Help Packs werden als offizielle MSI-Dateien geladen, die SHA-256 wird
geloggt und die Installation erfolgt still mit `msiexec /i ... /qn /norestart`
(Exit-Code `3010`/`1641` gilt als Erfolg mit Neustarthinweis). Help Packs
werden nur für bereits installierte Sprachen aktualisiert (erkannt über
vorhandene Verzeichnisse unter `help\`, ersatzweise über die
Help-Pack-Einträge der Registry); neue Sprachen werden nicht ergänzt. Läuft
LibreOffice (`soffice`/`soffice.bin`), wird das Update mit Warnung 10305
übersprungen; Download-, MSI- und Help-Pack-Fehler werden je Sprache als
Warnung 10305 protokolliert, die übrigen Help Packs laufen weiter. Die
Integrationstest-Schalter `WINMAINTENANCE_TEST_WINGET_APPS=1`,
`WINMAINTENANCE_TEST_NO_LIBREOFFICE_UPDATE=1` und
`WINMAINTENANCE_TEST_NO_REA_UPDATE=1` halten den Sandkasten frei von echten
Aktualisierungen.

`PendingFileRenameOperations` wird paarweise ausgewertet: Nur eine echte
Umbenennung (Quelle und Ziel) gilt als Neustart-Signal. Ein leeres Ziel ist
eine reine Löschvormerkung, die keinen Installer blockiert - Windows und
Dienste wie Gaming Services legen sie bei jedem Start neu an (typisch
`gamingservicesproxy_*.dll.0`). Solche Einträge lösen deshalb keine Warnung
mehr aus.

Ein ausstehender Neustart allein blockiert SFC und DISM nicht. Entscheidend
ist, ob der Servicing-Stack gerade arbeitet: SFC und DISM warten auf dieselbe
CBS-Sperre wie eine laufende Transaktion. `Get-ServicingState` prueft deshalb
vor dem TUI die Prozesse `TiWorker.exe`, `TrustedInstaller.exe` und
`DismHost.exe`, offene CBS-Pakete (`PackagesPending`), nicht abgeschlossene
CBS-Sitzungen, einen von CBS gemeldeten Haenger (`HangDetect`), einen
haengenden `wuauserv` (`StopPending`) und die Update-Orchestrierung
(`MoUsoCoreWorker`). Ist eines dieser Signale gesetzt, überspringt der Lauf
SFC ScanNow, DISM, den zweiten SFC-Durchlauf und die DISM WinSxS-Bereinigung
temporaer. Die TUI zeigt die zwei Zeilen `Windows-Servicing ist aktiv: SFC
ScanNow und DISM sind deaktiviert, ebenso die WinSxS-Bereinigung.` sowie
`Grund: … Nach einem Neustart stehen sie wieder zur Verfügung.` an; SFC, DISM
und WinSxS sind ausgegraut, abgewählt und nicht umschaltbar. Das Log und
EventID 2018 halten den Befund fest. Die gespeicherte Auswahl bleibt
unveraendert und gilt beim naechsten Lauf ohne aktives Servicing wieder. Reine
Neustart-Marker loesen diese Sperre bewusst nicht aus. Die Ergebnisse aller Vorabpruefungen - Engine,
Rechtekontext, letzter Lauf, WSL-Passwortpruefung sowie Neustart- und
Servicing-Status - werden zu Beginn des eigentlichen Laufs unter
`--- Vorabpruefungen ---` in die Logdatei nachgetragen. Darunter folgt
`--- Vorabpruefungszeiten ---` mit der Laufzeit je Abschnitt in Millisekunden
(Bundle-Vorlauf, Modulimport, letzter Lauf, Neustart-Status, Servicing-Status,
MiKTeX-Setup, WSL- und Remote-Linux-Pruefung je Geraet, Konfiguration laden
sowie ggf. TUI bis zum ersten Bild und die Gesamtzeit bis zur TUI-Anzeige).
Mit `-Verbose` erscheinen die Messwerte zusaetzlich als `Vorabpruefung ...`-
Zeilen auf der Konsole.

Die WSL- und die beiden Remote-Linux-Vorprüfungen starten in eigenen
Runspaces, während der Hauptprozess das Modul importiert und die lokalen
Prüfungen ausführt. Die Worker laden nur die benötigten Moduldateien; die
Passwortabfragen bleiben im Hauptthread (Worker laufen mit `-NoPasswordPrompt`,
bei Bedarf holt der Hauptthread die Abfrage nach). `Get-ServicingState` prüft
zuerst mit `Get-Process`, ob einer der Servicing-Prozesse läuft, und ruft die
teure CIM-Abfrage nur bei einem Treffer auf. `Test-MikTexSharedSetup` entscheidet
zuerst anhand des Installationsorts (Benutzer- oder Shared-Standardpfad) und
ruft `initexmf --report` nur bei einem Pfad außerhalb der Standardorte auf.

Fehlt `PSWindowsUpdate`, schreibt `Install-PendingWindowsUpdate` eine Warnung
(Warnung des Schritts 17, EventID 11705) und überspringt den Unterpunkt
Windows-Updates; der restliche Wartungslauf bleibt unberührt. Die
Abschlusszeile des Schritts 20 lautet dann
`Windows Update in <Dauer> Sekunden abgeschlossen, Exit-Code = 0
(Windows-Updates uebersprungen: PSWindowsUpdate fehlt)` und erscheint gelb
statt grün; die Teilüberspringung wird über die Markerdatei des Schritts an
den Elternprozess gemeldet. Die Nachinstallation erfolgt nach Rückfrage (siehe
`AGENTS.md`, Regel 11). Meldet PSWindowsUpdate nach einer erfolgreichen
Installation einen Fehler (bekannt: `NullReferenceException` in 2.2.1.5),
prüft der Schritt erneut, ob noch Updates offen sind. Sind keine mehr
vorhanden, gilt er mit Warnung als erledigt statt als gescheitert;
`IgnoreReboot` unterdrückt die Neustart-Rückfrage, sofern das Modul den
Parameter anbietet. Die von PSWindowsUpdate gelieferten Objekte werden als
kompakte Zeile `Status=…; KB=…; Title=…` (plus ComputerName, Size, Result und
RebootRequired, soweit vorhanden) protokolliert; die frühere Umwandlung mit
`[string]` schrieb nur `System.__ComObject`.

`Optimize-Drive` verarbeitet ausschließlich `NTFS`, `ReFS`, `FAT`, `FAT32` und
`exFAT`; andere Dateisysteme (z. B. `ext4`, `btrfs`, `XFS`, `APFS`) werden ohne
Tool-Aufruf übersprungen. Festplatten werden defragmentiert, SSDs erhalten einen
Retrim/TRIM; die Ausgabe wird mit einer Abschnittsüberschrift je Laufwerk in die
Tageslogdatei geschrieben.

Hinweis: Microsoft dokumentiert für `defrag` nur NTFS, ReFS, FAT und FAT32.
exFAT ist für die Defragmentierung bewusst in der Whitelist enthalten; scheitert
`defrag` auf einem exFAT-Volume, steht die Meldung in der Tageslogdatei, der
Schritt läuft weiter. Ein Retrim ist dagegen nur auf NTFS und ReFS möglich: Auf
FAT-, FAT32- und exFAT-SSDs bricht `defrag /L` mit `0x8900002F`
(Dateisystemtyp nicht unterstützt) ab, deshalb überspringt der Schritt diese
Laufwerke vor dem Tool-Aufruf.

Der Hauptschritt schreibt seit 0.48.2 wieder eine Startsektion
`Defragmentierung` ins Tageslog; Konsole und EventLog hatten den Start
bereits, das Log begann bisher direkt mit dem ersten Laufwerk.

Der Exit-Code von `defrag` wird je Laufwerk ausgewertet. Meldet `defrag`, dass
auf dem Volume bereits ein anderer Vorgang läuft (`0x89000000`) oder dass die
Verbindung zum Laufwerkoptimierungsdienst unterbrochen ist (`0x89000010`),
wiederholt der Schritt das Laufwerk nach 30 Sekunden einmal. Bleibt ein Fehler
bestehen, gilt genau dieses Laufwerk als `uebersprungen` (Grund in der
Logdatei, Warnung 11705 im EventLog, Meldung `Defragmentierung: <Laufwerk>
nicht bearbeitet`); die übrigen Laufwerke laufen weiter und der Schritt endet
als `erledigt`. Anlass waren die Läufe am 26.11.2026 (Retrim auf `E:` wegen
eines laufenden Vorgangs nicht ausgeführt, aber als erledigt gewertet) und am
28.11.2026 (C: scheiterte nach dem Watchdog-Abbruch von E: mit `0x89000010`).

`Update-CondaPackage` aktualisiert zuerst `conda` selbst und danach alle
registrierten Environments außer `base` mit `conda update --all -y -p <Pfad>`.
Die TUI-Unteroption „Alle Environments vollständig aktualisieren“ (Standard:
**an**) steuert, ob die Environments mitlaufen; ist sie aus, aktualisiert der
Schritt nur `conda` selbst und schreibt eine Zeile ins Tageslog. Die
Unteroption ist an den Hauptpunkt gekoppelt und wird abgeschaltet, sobald
„Conda Update (Python)“ abgewählt ist.
Schlägt ein Environment fehl, werden die übrigen weiterhin versucht; der Schritt
schlägt am Ende fehl. Fehlerausgaben von conda – auch Fortschritts- und
Wiederholungshinweise wie ein urllib3-Retry bei einem Verbindungsabbruch –
werden ins Log geschrieben, beenden den Aufruf aber nicht; maßgeblich ist der
Exit-Code. Direkt aufeinanderfolgende identische Ausgabezeilen werden
zusammengefasst; das hält insbesondere lange Solver-Meldungen wie „the
constraint python 3.15.* cannot be fulfilled“ lesbar. Die Zeilen stehen als
lesbarer Text im Log: leere stderr-Zeilen erzeugen unter Windows PowerShell 5.1
keinen Typnamen `System.Management.Automation.RemoteException` mehr, und
`\uXXXX`-Sequenzen der Fehlermeldung werden aufgelöst. Anlass war der Lauf am 19.11.2026: Windows PowerShell 5.1 wertete
die erste stderr-Zeile („Retrying … after“) als abbrechende Ausnahme, obwohl
conda weiter versucht hätte. Der Watchdog beträgt **7 Minuten**: Das Auflösen
und Entpacken großer Environments (im Referenzsystem `radioconda` mit rund 300
Paketen) braucht über vier Minuten. Beim Vollauf am 15.11.2026 brach der
Watchdog nach 4:28 Minuten ab, während conda im Hintergrund weiterlief und die
Transaktion eine Minute später abschloss; der Schritt galt dadurch fälschlich
als fehlgeschlagen.

`Clear-DevCache` führt die in `Private/Get-DevCacheDefinition.ps1` hinterlegten
Cache-Bereinigungen aus (derzeit `python -m pip cache purge` mit den
Kandidaten `python`, `python3` und `py` sowie `dotnet nuget locals all
--clear`). Der Schritt hat keinen eigenen TUI-Eintrag und ist als Unteroption
der Datenträgerbereinigung implementiert: Im Modus `auto` (Standard) läuft
`Clear-DevCache` automatisch mit, sobald die Datenträgerbereinigung aktiviert
ist (als verborgener Unterpunkt von Schritt 11; er teilt Exit-Code und
EventID-Block der Datenträgerbereinigung und zählt nicht als eigener Schritt). In den
Detaileinstellungen von #12 lässt sich `devCache` auf `on` oder `off`
übersteuern. Die Bereinigung selbst läuft im Benutzerkontext. Eine weitere
Cache-Bereinigung ergänzt man durch einen zusätzlichen Eintrag in dieser
Liste; `Clear-DevCache` selbst muss nicht geändert werden.
Optionale Felder:

- `CommandCandidates`: weitere Befehlsnamen, die der Reihe nach probiert werden.
- `RequiresDotNetSdk`: der Befehl braucht ein installiertes .NET SDK, nicht nur
  die Runtime. Fehlt es, wird der Eintrag übersprungen.
- `CachePath`: Verzeichnis, das ohne verfügbares Kommando direkt geleert wird
  (für pip ist das `%LOCALAPPDATA%\pip\Cache`).

```powershell
[pscustomobject]@{
    Name        = 'eindeutiger Name'   # für -Name
    Command     = 'befehl-oder-pfad'
    Arguments   = @('argument1', 'argument2')
    Description = 'kurze Beschreibung'
}
```

Fehlt ein Werkzeug, wird der Eintrag übersprungen; fehlt beim NuGet-Eintrag
das .NET SDK (nur die Runtime ist vorhanden), gilt er ebenfalls als
übersprungen. Schlägt eine Bereinigung fehl, laufen die übrigen weiter und der
Schritt schlägt am Ende fehl. Der Abschluss steht als Zeile
`Caches: X bereinigt, Y übersprungen, Z fehlgeschlagen` im Log.

Fehlerausgaben externer Werkzeuge (stderr) werden als Text ins Log übernommen
und nicht als PowerShell-Ausnahme gewertet. Der Aufruf läuft dafür mit
`$ErrorActionPreference='Continue'`; maßgeblich ist der Exit-Code. Sonst würde
Windows PowerShell 5.1 ein `pip cache purge` mit leerem Cache als
`NativeCommandError` abbrechen, obwohl pip mit Exit-Code 0 endet.

`Update-MikTexPackage` aktualisiert die gefundene MiKTeX-Installation in drei
Schritten: Paketdatenbank, Pakete und FNDB. In den Detaileinstellungen von #6
lassen sich diese drei Schritte und das LyX-Update einzeln abwählen
(`-SkipPackageDatabase`, `-SkipPackages`, `-SkipFndb`, `-SkipLyX`); sind alle
vier abgewählt, überspringt das Skript den Schritt. `Test-MikTexSharedSetup`
entscheidet zuerst anhand des Pfads: `%LOCALAPPDATA%`/`%APPDATA%` gilt als
Benutzer-Setup, `%ProgramFiles%`, `%ProgramFiles(x86)%` und `C:\LaTeX` als
Shared-Setup; nur außerhalb dieser Standardorte wird `initexmf --report`
ausgewertet (Zeile `SharedSetup: yes|no`). So startet im Normalfall kein
externer MiKTeX-Prozess vor dem TUI. Das Ergebnis bestimmt, ob die Befehle mit
`--admin` laufen. Bei einer Benutzerinstallation unter `%LOCALAPPDATA%`
entfällt `--admin`, weil MiKTeX es dort mit „option --admin only makes sense for
a shared MiKTeX setup“ ablehnt. Der Kontext folgt dem
Setup: Ein Shared-Setup läuft erhöht (bei Bedarf über einen erhöhten
Kindprozess, eine UAC-Abfrage für alle drei Befehle). Ein Benutzer-Setup läuft
im Benutzerkontext; ist der Aufrufer erhöht, wird der Ablauf de-eleviert.
Dadurch entsteht bei einer Benutzerinstallation keine UAC-Abfrage, und MiKTeX
meldet nicht "security risk: running with elevated privileges". Fehlt MiKTeX,
wird der Schritt mit einer Warnung übersprungen (Warnung des Schritts 6).
Laufen bereits MiKTeX-Programme aus demselben Binärverzeichnis (z. B.
`xelatex.exe` oder `miktex-dvipdfmx.exe`), hält MiKTeX die FNDB-Dateien gesperrt.
`Get-MikTexRunningProcess` erkennt sie; `Update-MikTexPackage` überspringt dann
nur die FNDB-Aktualisierung mit einer Warnung (EventID 10605), statt mit
`Windows API error 32` den ganzen Schritt scheitern zu lassen. Die übrigen
Befehle laufen weiter, die Bilanz zählt die übersprungene FNDB-Aktualisierung
mit. Meldet ein Befehl einen vorübergehenden Netzwerk-Timeout (z. B. „Sorry, but:
Timeout was reached"), wird er als Warnung protokolliert (EventID 10605) und
der Schritt läuft weiter. Andere Befehlsfehler lassen die übrigen Befehle
weiterlaufen; der Schritt schlägt am Ende fehl (Fehler des Schritts 6). Der
Abschluss steht als Zeile `MiKTeX/LaTeX: X von 3 Befehlen erfolgreich, Y
fehlgeschlagen, Z übersprungen, N Netzwerkwarnungen.` im Log. Als letzter
Unterpunkt **LyX** folgt, sofern unter `C:\LaTeX\LyX` oder über den
Deinstallationseintrag gefunden: Die installierte Version wird mit der
aktuellen Version auf `https://www.lyx.org/Download` verglichen; bei Bedarf
lädt `Invoke-LyXUpdate` den offiziellen 64-Bit-NSIS-Installer ins temporäre
Arbeitsverzeichnis, protokolliert Größe, SHA-256 und Signaturstatus und
installiert still mit `/S /D=<Installationsordner>`. Das Setup ist laut
Prüfung `NotSigned` (LyX signiert per GPG); die Datei wird vor der Ausführung
auf Größe geprüft. Liegt die Installation außerhalb des Benutzerprofils und
läuft der Aufrufer im eingeschränkten Modus (`Update-MikTexPackage
-RestrictedMode`), wird ein verfügbares Update vor dem Download übersprungen
und als Warnung (EventID 10605) gemeldet. Läuft LyX bereits, ist eine Abfrage
nicht möglich oder schlägt der Download fehl, gilt der Unterpunkt als
übersprungen (Warnung mit EventID 10605); ein Setupfehler scheitert mit
Bit 8. Der Schritt läuft mit einem Watchdog von 15 Minuten, damit Downloads
und Installation abgeschlossen werden können.

`Update-JavaRuntime` aktualisiert ausschließlich **Oracle JRE 8** - getrennt
für x64 und x86 - über
`winget upgrade --id Oracle.JavaRuntimeEnvironment --architecture <x64|x86>`.
Temurin/OpenJDK ist bewusst nicht Bestandteil: Es wird über Chocolatey
verwaltet und nicht angefasst. Die installierten Architekturen und Versionen
werden aus der JavaSoft-Registrierung gelesen (HKLM 32/64 Bit). Aktualisiert
wird nur, wenn die Oracle-Baseline
(`https://javadl-esd-secure.oracle.com/update/baseline.version`) eine höhere
Build-Nummer meldet. Meldet winget `-1978335189` (0x8A15002B) trotz höherer
Baseline, fehlt das Manifest bei winget noch; das wird als Warnung des
Schritts 5 und als `ohne Update` protokolliert - nicht als `bereits aktuell` -
und bleibt manuell zu prüfen.

Der Oracle-Installer entfernt vor der Installation alle älteren JRE-8-Versionen,
auch die der jeweils anderen Architektur (Live-Fall 18.11.2026: das x64-Update
511 -> 513 entfernte die x86-Installation 511). Nach jedem Update wird deshalb
geprüft, ob eine zuvor installierte Architektur verschwunden ist. Fehlt sie,
stellt `winget install --id Oracle.JavaRuntimeEnvironment --architecture <...> --force`
sie in der Baseline-Version wieder her; schlägt das fehl, gilt der Schritt als
gescheitert (Fehler des Schritts 5). Eine vorhandene Plattform verschwindet
damit nie stillschweigend. `--force` ist nötig, weil winget das Paket
architekturübergreifend als installiert ansieht und sonst nur "kein Upgrade"
meldet.

Laufen Java-Prozesse der JRE-8-Installationen (z. B. JDownloader), wird das
Update im Standardlauf mit einer Warnung übersprungen. Der Schalter
`-StopJavaProcesses` beendet diese Prozesse vorab; er entspricht dem
TUI-Unterpunkt "abhängige Programme beenden (erzwingen)", der standardmäßig
deaktiviert ist. `JAVA_HOME` wird nur nachgezogen, wenn es auf die
aktualisierte JRE-8-Installation zeigt; zeigt es auf ein anderes JDK
(aktuell Temurin), bleibt es unverändert. Der Abschluss steht als Zeile
`Java: X aktualisiert, Y übersprungen (bereits aktuell), Z ohne Update,
R wiederhergestellt, F fehlgeschlagen.` im Log; bei laufenden Java-Prozessen
lautet der Zähler `Y übersprungen (laufende Java-Prozesse)`. Fehler
und übersprungene Läufe werden mit den Warnungs- und Fehler-EventIDs des
Schritts 5 protokolliert. Der
Schritt läuft mit einem Watchdog von 7 Minuten. Ein vom Oracle-Installer
eventuell neu angelegter Autostart-Eintrag (`SunJavaUpdateSched`) wird beim
nächsten Wartungslauf vom Bloatware-Schritt entfernt; dieser läuft bewusst vor
dem Java-Update.

`Update-CliTool` aktualisiert Kommandozeilentools über deren eigenen
Update-Befehl (derzeit `opencode update`, `opencode plugin update`,
`openspec update` mit Standalone-Binärupdate `openspec install` nur bei neuerer
Version, `llmfit update`, `pi update` und
`pi update --extensions`). Mit `-IncludeCompanionTools` folgen `rea-agents`,
JDownloader, BleachBit und OCCT als Unterpunkte desselben Schritts; im erhöhten
Vollauf werden die Benutzerwerkzeuge inklusive `rea-agents`, JDownloader und
BleachBit im de-elevierten Kindprozess ausgeführt, während OCCT erhöht im
Elternprozess läuft. In den Detaileinstellungen von #11 lassen sich die zwölf
Werkzeuge (opencode, opencode-Plugins, OpenSpec, llmfit, pi, pi-Erweiterungen,
Pester, PSScriptAnalyzer, JDownloader 2, BleachBit (winapp2.ini), OCCT und
rea-agents) einzeln abwählen (`-SkipOpencode` usw., `-SkipPester`,
`-SkipPSScriptAnalyzer`, `-SkipJDownloader`, `-SkipBleachBit`, `-SkipOcct`,
`-SkipReaAgents`); sind alle abgewählt, wird der Schritt übersprungen. Der
Kindprozess übergibt seine Zähler an den Elternprozess; OCCT zählt mit seinem
Ergebnis (aktualisiert, bereits aktuell oder übersprungen) in derselben
Gesamtsumme mit. Auch hier genügt für ein weiteres Werkzeug ein zusätzlicher
Eintrag in `Private/Get-CliToolDefinition.ps1` mit demselben Schema (`Name`,
`Command`, `Arguments`, `Description`, `UpToDatePattern`, optional
`VersionCheck`). Fehlt ein Werkzeug, wird es übersprungen; Fehler werden
gesammelt und der Schritt schlägt am Ende fehl. Der Abschluss steht als Zeile
`CLI-Tools: X aktualisiert, Y bereits aktuell, Z übersprungen, W fehlgeschlagen`
im Log; sie erscheint nach OCCT und umfasst auch dessen Ergebnis.

`Update-ReaAgents` aktualisiert das global installierte npm-Paket `rea-agents`
im Benutzerkontext über `rea update --json`. Meldet dessen
`optionalProviderReadiness` für Frida (`scope: native-module`) den Status
`unavailable` mit `reason: module-load-failed` und enthält es einen
`recovery`-Befehl, prüft WinMaintenance, ob das Frida-Paket vorhanden ist, und
führt nur dann den von rea genannten Recovery-Befehl aus (bei npm-Installation
`npm --prefix <frida-paket> run install --ignore-scripts=false`; kann die
native Bindung herunterladen oder bauen). Danach wird `rea update --json` erneut
ausgeführt und die Bereitschaft geprüft. Ist Frida nicht installiert
(`dependency-absent`) oder die Bindung bereits bereit, erfolgt keine Aktion;
bleibt die Recovery erfolglos, meldet WinMaintenance eine Warnung (EventID
11005), ohne die Aktualisierung abzubrechen. Ändert sich die Version, gleicht
`Sync-ReaAgentsOpenCode` vorhandene OpenCode-Installationen ab: Den Skill unter
`%USERPROFILE%\.agents\skills\reverse-engineer-anything` über `rea setup
--yes --skill-client shared --skill` und eine vorhandene REA-MCP-Konfiguration
in `%USERPROFILE%\.config\opencode` über `rea setup --yes --client opencode`.
Die Konfigurationsdatei wird vorher gesichert; war der REA-Eintrag deaktiviert
(`disabled: true`), darf das Setup die Deaktivierung nicht entfernen, sonst
wird die ursprüngliche Datei wiederhergestellt und eine Warnung 11005
gemeldet. Fehlt das `rea`-Kommando oder schlägt `rea update` fehl, wird das
Werkzeug mit Warnung 11005 übersprungen bzw. als fehlgeschlagen gezählt.

Zusätzlich zu den Definitionseinträgen aktualisiert `Update-CliTool` ohne
`-Name` je PowerShell-Engine (Windows PowerShell 5.1 und PowerShell 7) die dort
bereits installierten Module **Pester** (innerhalb der Hauptversion 6 auf den
Manifest-Pin) und **PSScriptAnalyzer** (auf die neuere stabile Fassung der
PowerShell Gallery). PSScriptAnalyzer wird nur aktualisiert, wenn er in der
jeweiligen Engine bereits installiert ist: Fehlt er, wird nichts installiert und
das Log meldet `nicht installiert` mit Installationshinweis. Nur bei einer
neueren Gallery-Fassung läuft `Install-Module -Name PSScriptAnalyzer
-RequiredVersion <Version> -Scope CurrentUser -Force -AllowClobber`; die neue
Version wird danach in einem eigenen Prozess geprüft und bei fehlgeschlagener
Prüfung wieder entfernt. Das Log nennt je Engine z. B. `PSScriptAnalyzer
(PowerShell 7): bereits aktuell (1.25.0)` oder `PSScriptAnalyzer (Windows
PowerShell 5.1): 1.24.0 -> 1.25.0 aktualisiert`. Pester bleibt unabhängig
davon auf den Manifest-Pin begrenzt.

Ob ein Werkzeug wirklich etwas geändert hat, entscheidet seine Ausgabe: Meldet es
selbst, dass nichts zu tun war (z. B. `opencode`: „already installed“, `llmfit`:
„No new models found“, `pi`: „already up to date“), zählt es als *bereits
aktuell*. Die Muster stehen je Eintrag in `UpToDatePattern`. Ohne Muster oder
ohne Treffer bleibt es bei *aktualisiert*; das ist der vorsichtige Standard,
weil nicht jedes Werkzeug eine eindeutige Meldung liefert.

Bei `openspec` wird die **Standalone-CLI** erwartet. Der Eintrag trägt ein
`VersionCheck`-Objekt: `openspec version --json` liefert die installierte,
`openspec version --check --json` die verfügbare Fassung (GitHub-Release). Ist
das Programm nicht installiert oder die installierte Version nicht ermittelbar,
wird der Eintrag übersprungen; es wird nie per npm nachinstalliert. `openspec
update` pflegt bei jedem Lauf die Installations-/Skill-Dateien im
Benutzerprofil (ohne Projekt/globale Skills wird die Meldung `No OpenSpec
directory found` als übersprungen gewertet). Nur bei nachweislich neuerer
Version läuft zusätzlich `openspec install` zum Ersetzen der Binärdatei; sonst
meldet das Log `openspec: bereits aktuell.` bzw. bei neuer Version
`openspec: 2.4.0 -> 2.5.0, Aktualisierung wird ausgeführt.`

Allgemein gilt für `VersionCheck`-Einträge: Ist die installierte Version nicht
ermittelbar, wird übersprungen und weder installiert noch aktualisiert. Ist die
verfügbare Version nicht ermittelbar, entfällt ein Binärupdate; nur ein
ausdrücklich als `AlwaysUpdate` markierter Pflegebefehl läuft weiter.

`llmfit` ist ein Chocolatey-Paket; das Programm selbst wird daher bereits in
Schritt 2 (`choco upgrade all`) aktualisiert. Der Eintrag hier ruft
`llmfit update` auf und frischt nur die Modelldatenbank aus HuggingFace auf
(`%APPDATA%\llmfit\hf_models_cache.json`).

OpenSpec wird als **Standalone-CLI** ohne npm betrieben. WinMaintenance ruft
`openspec update` bei jedem Lauf im Benutzerprofil auf (globale Skills, keine
Projektänderungen) und `openspec install` nur bei nachweislich neuerer Version.
Fehlt `openspec`, wird der Eintrag übersprungen; es gibt keine npm-Installation
mehr. Für alle `VersionCheck`-Einträge gilt: Ein fehlendes oder nicht
feststellbares Programm wird niemals installiert oder aktualisiert.

### ArtCraft Launcher und Suite

`Update-ArtCraftApplication` aktualisiert die ArtCraft-Suite: ArtCraft selbst
(Programm unter `%LOCALAPPDATA%\ArtCraft`), den ArtCraft-Launcher und die darüber
installierten Programme (CADCraft, EffectCraft, FigCraft, FilmCraft, PdfCraft,
SolidCraft, SoundCraft, Craft Anything und weitere Einträge aus
`Private/Get-ArtCraftDefinition.ps1`).

Der Launcher besitzt einen headless-Modus für Sammelinstallationen:
`artcraft-launcher.exe --install-msis <manifest>`. Er läuft ohne Fenster,
prüft SHA-256-Summe und Authenticode-Signatur jedes Pakets und installiert alle
MSIs hinter einer einzigen Berechtigungsabfrage. Der Schritt nutzt diesen Modus
für Pakete, die vom selben Herausgeber wie der Launcher signiert sind.
Unsignierte Pakete (SolidCraft) installiert er direkt mit `msiexec /qn`,
nachdem die SHA-256-Summe geprüft wurde. ArtCraft selbst stammt aus einer
Tauri-NSIS-Installation im Benutzerprofil und wird mit dem Setup derselben
Veröffentlichung still aktualisiert (`ArtCraft_…_x64-setup.exe /S /NS`); ein MSI
würde neben der vorhandenen Benutzerinstallation ein zweites, maschinenweites
Produkt anlegen. Dadurch entsteht keine UAC-Abfrage pro Programm: Im Vollauf ist
der Prozess bereits erhöht, ein direkter Aufruf erhöht einmalig über
`Invoke-ElevatedCommand`.

Die Versionen kommen aus der GitHub-API (`/releases/latest`), die Prüfsumme aus
dem Asset-Feld `digest` (Rückfall: `SHA256SUMS.txt`). Erkannt werden die
MSI-Namen `…-windows-x64.msi`, `…_x64_<Sprache>.msi` und für ArtCraft das
Setup `…_x64-setup.exe`; Tags wie `artcraft-v0.41.1` werden auf die reine
Version reduziert. Laufende Programme werden
übersprungen, damit Windows Installer die Dateien ersetzen kann. Antwortet
Windows Installer mit **1618** („ein anderer Installationsvorgang läuft“), gilt
das Paket ebenfalls als übersprungen, nicht als fehlgeschlagen; der nächste Lauf
versucht es erneut. Vorübergehende Netzwerkfehler bei der Release-Abfrage oder
beim Download (Zeitüberschreitung, nicht auflösbarer Host, abgelehnte
Verbindung) zählen nicht als Anwendungsfehler: Sie werden als Warnung
(EventID 10705) protokolliert, das betroffene Programm wird übersprungen und
der Schritt läuft weiter. Ein HTTP-Status 4xx (außer 408/429) bleibt dagegen ein
echter Fehler. Der Download hat ein hartes Zeitlimit von fünf Minuten; ein
hängender Download endet dadurch als Warnung und nicht erst nach dem
25-Minuten-Watchdog des Schritts. Der Abschluss steht als `ArtCraft: X
aktualisiert, Y bereits aktuell, Z übersprungen, W fehlgeschlagen, V
Netzwerkfehler.` im Log.

Geprüft am 15.11.2026: `--install-msis` mit dem SoundCraft-MSI lief ohne
Launcher-Fenster und mit genau einer UAC-Abfrage durch; die Ergebnisdatei neben
dem Manifest meldete Exit-Code 0. Das unsignierte SolidCraft-MSI lehnt der
Launcher im Sammelmodus ab, deshalb der direkte Weg.

### Spiele aktualisieren (Steam, Ubisoft, Epic, Knossos.NET, Meta Horizon Link, SideQuest, Rai Pal)

Der Schritt "Spiele aktualisieren" (`Update-GameLauncher`) fasst sieben
Anbieter in einem TUI-Auswahlpunkt zusammen und arbeitet sie in dieser
Reihenfolge ab:

1. **Steam** - Client und ausstehende Spiel-Downloads.
2. **Ubisoft Connect** - Launcher und die darüber verwalteten Spiele.
3. **Epic Games Launcher** - Launcher, Engines und installierte Apps.
4. **Knossos.NET** - Launcher, installierte Kampagnen und die FSO-Engine.
5. **Meta Horizon Link** - Client, Kernpaket und installierte Spielebibliothek.
6. **SideQuest** - offizielles GitHub-Release mit SHA-512-Prüfung und stillem NSIS-Setup.
7. **Rai Pal** - Programmaktualisierung und anschließender Spielescan.

In den Detaileinstellungen von #8 lassen sich die sieben Anbieter einzeln
abwählen (`-SkipSteam`, `-SkipUbisoft`, `-SkipEpic`, `-SkipKnossos`,
`-SkipMetaHorizon`, `-SkipSideQuest`, `-SkipRaiPal`); sind alle abgewählt, wird
der Schritt übersprungen. Der erhöhte Kindprozess erhält dieselben
Abwahlschalter.

Rai Pal läuft bewusst zuletzt, damit sein Scan die von Steam, Ubisoft, Epic und
Meta Horizon Link aktualisierten Stände sieht. Der Standard-Watchdog beträgt
**29 Minuten**; daraus werden Steam 9 Minuten und Ubisoft, Epic, Knossos.NET,
Meta Horizon Link, SideQuest sowie Rai Pal je 3 Minuten zugeteilt, 2 Minuten
bleiben als Reserve.

Vor dem Start des Schritts prüft `Get-GameLauncherAdaptiveTimeout` die
ausstehenden Steam-Updates. Aus `BytesToDownload − BytesDownloaded` aller Apps,
die ein Update anfordern und nicht auf „nur beim Start aktualisieren“ stehen,
wird die Restmenge gebildet. Steam erhält dann
`max(9, 4 + 5 × angefangene GB Restdownload)` Minuten; das Gesamtbudget wächst
auf `max(29, Steam-Minuten + 20)`. Eine zusätzliche Obergrenze gibt es nicht:
Liegen reale Downloads vor, dauert das Update eben seine Zeit, und die
Timeouts dienen der Erkennung irregulärer Hänger. Das erhöhte Budget gilt für
den äußeren Watchdog des Schritts und die innere Steam-Wartezeit; das Log nennt
Restmenge und beide Budgetwerte. Beispiele: 1,80 GB Restdownload ergeben
14 Steam-Minuten und 34 Minuten gesamt, 5,39 GB ergeben 34 Steam- und 54
Gesamtminuten. Läuft Steam oder ein Spiel, bleibt das Standardbudget.

Läuft ein Anbieter in einen Fehler, werden die übrigen weiterhin versucht;
der Schritt schlägt am Ende fehl, wenn mindestens ein Anbieter einen Fehler
gemeldet hat.

Knossos.NET meldet beim Start Launcher-, Kampagnen- und Engine-Aktualisierungen
selbst an (`auto_update` und `auto_update_fso_builds` in den Einstellungen). Der
Schritt startet den Launcher, wartet auf eine ruhige Phase und beendet nur die
Prozesse, die er selbst gestartet hat; ein bereits laufender Launcher wird
übersprungen. Während der Wartezeit bleiben die Fenster ausgeblendet.

Die ruhige Phase erkennt `Wait-GameLauncherIdle` an den kumulierten
E/A-Zählern der Prozesse und am Wachstum der übergebenen Protokolldateien. Die
E/A-Zähler werden über CIM aus `Win32_Process` gelesen
(`Get-ProcessIoTransferTotal`); die .NET-Klasse `System.Diagnostics.Process`
stellt `ReadTransferCount`/`WriteTransferCount` in keiner Engine bereit. Mit
`-IoNoiseThresholdBytes` gelten kleine Änderungen je Abtastintervall als
Hintergrundrauschen; der Epic Games Launcher nutzt 64 KiB, weil der neue
EGLv2-Launcher als Tray-Anwendung laufend wenige Bytes liest und schreibt.

Im erhöhten Wartungslauf wechselt der gesamte Schritt in den Benutzerkontext,
damit die Launcher keine Dateien als Administrator anlegen und Spiele später
nicht erhöht starten. Rai Pal liegt im Referenzsystem unter `Program Files`;
ein verfügbares Rai-Pal-Update installiert deshalb der erhöhte Elternprozess,
bevor der Benutzerkontext-Lauf beginnt. Das Setup erbt den erhöhten
Rechtekontext und zeigt **keine UAC-Abfrage** mehr.

Der Schritt meldet seinen Abschluss an den Elternprozess: `Complete-MaintenanceStep`
vermerkt bei `erledigt` eine Zeile in der Markerdatei des laufenden Schritts
(`WINMAINTENANCE_STEP_DONE_MARKER`), mit `clean` nur dann, wenn beim Abschluss
kein Überspringen oder Abbruch angefordert war. Bleibt der Prozess danach
hängen, erkennt der Elternprozess den regulaeren Abschluss und überschreibt das
Ergebnis nicht mit `uebersprungen` (Anlass: Lauf am 26.11.2026, Abschluss um
17:50:32, Stillstand bis 18:12). Ein spätes `n` auf einen bereits fertigen
Schritt wird mit EventID 2015 verworfen; die Staging- und Kindprotokolle
wandern in das Diagnose-Paket. Hat ein Schritt dagegen wegen `n` nur einen Teil
seiner Unterpunkte erledigt (`skip`), bleibt es bei der Meldung
`uebersprungen`.

**Steam:** Der Schritt liest die Bibliotheken aus
`steamapps\libraryfolders.vdf` und beobachtet die `appmanifest_*.acf`-Dateien:
`StateFlags` 4 bedeutet vollständig installiert, Bit 2 und die laufenden
Update-/Validierungs-Bits bedeuten offen.

Läuft Steam bereits oder ist ein Spiel aktiv (`RunningAppID` ungleich 0), wird
der Anbieter übersprungen, damit keine Sitzung beendet wird. Sonst startet er
`steam.exe -silent -login <AutoLoginUser>`, wartet auf `[Logged On` in
`logs\connection_log.txt` und lässt Steam die Downloads ausführen. Nach dem
Abschluss oder dem Zeitlimit beendet `steam.exe -shutdown` den Client wieder.
Reagiert Steam nicht innerhalb von 10 Sekunden auf `-shutdown` (typisch bei
einem offenen Anmeldefenster), beendet `Stop-SteamClient` die von
WinMaintenance gestarteten Prozesse `steam` und `steamwebhelper` zwangsweise
und vermerkt das im Tageslog; der Aufrufer hatte vor dem Start geprüft, dass
kein Steam lief. Nur wenn danach noch Steam-Prozesse laufen, erscheint der
Hinweis zum manuellen Schließen.
Während Anmeldung und Update werden die Fenster von `steam` und
`steamwebhelper` im Sekundentakt per `ShowWindow(SW_HIDE)` ausgeblendet; das
Client-Update kann den Client neu starten, der nächste Takt blendet auch das
neue Fenster wieder aus. Das Beenden am Ende bleibt davon unberührt.
Die Client-Version steht in `package\steam_client_win64.manifest`; ändert sie
sich während des Laufs, meldet das Log `Steam-Client aktualisiert`.
Fehlgeschlagene oder nicht bestätigte Anmeldungen führen zum Skip, nicht zum
Abbrechen des Wartungslaufs. Der Abschluss steht als
`Steam: X Spiele aktualisiert, Y bereits aktuell, Z übersprungen,
W fehlgeschlagen; Client: aktualisiert/bereits aktuell.` im Log.

Der **Steam-Client aktualisiert sich beim Start selbst**. Der Bootstrap prüft
vor der Anmeldung den Client-Update-Server (`bootstrap_log.txt`:
`Download skipped: … installed version X, existing pending version 0`); ist
eine neue Version verfügbar, lädt und installiert er sie und startet den
Client neu, bevor `[Logged On` erscheint. `-silent -login` verhindert das
nicht. Der Schritt vergleicht die Client-Version vorher/nachher und meldet
`Steam-Client aktualisiert: … -> …`; eine zusätzliche Update-Anforderung ist
deshalb nicht nötig.

Steam plant ausstehende Spiel-Updates selbst ein: `ScheduledAutoUpdate` im
App-Manifest steht dann Tage in der Zukunft, der Client protokolliert
`Update delayed`, und `-silent -login` allein lädt nichts. Pausierte Downloads
tragen `StateFlags` Bit 512. Solange Steam nicht läuft, bereitet der Schritt
beide Fälle vor dem Start vor (`Enable-SteamPendingDownload`): Er entfernt
Bit 512 aus `StateFlags` und setzt einen in der Zukunft liegenden
`ScheduledAutoUpdate`-Wert auf 0. Danach startet Steam und stößt für jede
ausstehende App `steam://validate/<AppID>` an; der laufende Client holt das
Update dann sofort (im Test 16.11.2026: 6 MB in unter einer Minute, aus
„Update delayed“ wurde ein abgeschlossenes Update). Das Log nennt
`pausierter Download wird aktiviert (Pause-Bit entfernt)`,
`geplante Aktualisierung (…) wird auf sofort umgestellt` sowie
`Update erzwungen (steam://validate/…; sofort ausstehend/geplante
Aktualisierung aufgehoben)`. Nicht erzwungen werden bewusst:

- Spiele, die Steam laut `AutoUpdateBehavior` 1 **nur beim Spielstart**
  aktualisiert,
- Apps ohne `StateFlags` Bit 2 (kein Update angefordert, etwa beim
  Deinstallieren).

Diese Fälle gelten als **übersprungen** und zählen nicht als Fehler; der
Schritt wartet nicht auf sie. Die Validierung prüft die Spieldateien und kann
dadurch modifizierte Dateien ersetzen – für den Regelfall ist das gewünscht,
weil ohnehin ein Update ansteht.

Bleibt ein Update trotz des Anstoßes erneut zurückgestellt – geplanter
Zeitpunkt wieder hinter dem Ende des Wartungsfensters und noch kein Byte
geladen –, gilt die App als übersprungen und wird als Warnung des Schritts 8
gemeldet; der Schritt wartet nicht darauf und schlägt nicht fehl. Beispiel
16.11.2026: SpaceEngine, `Update delayed for 810719 secs` (9,4 Tage),
`BytesDownloaded` 0.

**Ubisoft Connect:** Erkannt wird der Launcher über den Deinstallationseintrag
oder den Standardpfad `Program Files (x86)\Ubisoft\Ubisoft Game Launcher`. Läuft
`UbisoftConnect.exe` oder `upc.exe` bereits, wird der Anbieter übersprungen.
Andernfalls startet er still mit `UbisoftConnect.exe -uplay_silent`. Der
Launcher zeigt trotz dieses Schalters kurz ein Fenster; während der Wartezeit
blendet `Wait-GameLauncherIdle -HideWindows` die Fenster der Launcher-Prozesse
im Sekundentakt aus (`ShowWindow`, `SW_HIDE`), sodass auf dem Bildschirm nichts
erscheint. Weil die
Benutzereinstellung `autoPatching.enabled` im Referenzsystem **aus** ist, wird
sie für die Dauer des Laufs in `%LOCALAPPDATA%\Ubisoft Game Launcher\settings.yaml`
aktiviert und danach wieder auf den ursprünglichen Wert gesetzt; alle übrigen
Zeilen der Datei bleiben unverändert. Ubisoft Connect meldet kein Ergebnis je
Spiel zurück, deshalb nennt das Log Laufzeit und Erkenntnisstand
(`Ergebnis je Spiel nicht ermittelbar`). Ein Zeitlimit wird im Tageslog und
als Warnung (EventID 10805) protokolliert. Nur die von diesem Lauf gestarteten
Prozesse werden wieder beendet.

**Epic Games Launcher:** Der Launcher wird über den Deinstallationseintrag
gefunden, auch wenn er außerhalb von `Program Files` liegt (im alten Layout
z. B. unter `D:\SteamLibrary\Epic Games` mit
`Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe`). Seit dem EGLv2-Layout
liegt die EXE benutzerlokal direkt unter
`%LOCALAPPDATA%\Epic Games\Launcher\EpicGamesLauncher.exe`; die Erkennung prüft
diesen direkten Pfad zuerst und fällt auch ohne passenden Registry-Eintrag auf
`%LOCALAPPDATA%\Epic Games\Launcher` zurück. Läuft er bereits, wird der Anbieter
übersprungen. Sonst startet er mit `EpicGamesLauncher.exe -silent`; die Funktion
wartet auf eine ruhige Phase und blendet dabei `EpicGamesLauncher`,
`EpicWebHelper` und `EpicGamesUpdater` im Sekundentakt aus
(`-HideWindows`). Damit verschwindet auch das Fenster „Update verfügbar“, das
der Launcher bei einem Selbstupdate zeigt. Der neue Launcher (EGLv2, Rust/Tauri)
bleibt nach der Update-Prüfung als Tray-Anwendung aktiv und erzeugt weiter
kleine Hintergrund-E/A; die Wartezeit ignoriert deshalb Änderungen bis 64 KiB
je Abtastintervall als Rauschen und läuft nicht mehr ins Zeitlimit. Am Ende
beendet `Stop-StartedProcess` die selbst gestarteten Prozesse auch nach einem
Zeitlimit zwangsweise per `taskkill /T /F` samt Kindprozessen (z. B. den
WebView2-Prozessen); das Ausblenden hatte den Hauptfenster-Handle verborgen,
sodass ein sanftes Schließen nicht möglich war. Anschließend vergleicht sie die
App-Versionen aus `C:\ProgramData\Epic\UnrealEngineLauncher\LauncherInstalled.dat`
(Rückfall: die `.item`-Manifeste) und liest die Launcher-Installation erneut.
Geänderte Einträge werden mit alter und neuer Version protokolliert. Ändert
sich die Launcher-Version selbst, steht `Launcher: <alt> -> <neu>
(aktualisiert|aeltere Version)` und in der Bilanz `Launcher aktualisiert` bzw.
`Launcher-Rueckschritt`. Ist das Selbstupdate bereits unter
`C:\ProgramData\Epic\EpicGamesLauncher\Data\Update\Install` bereitgestellt
(je nach Layout direkt als `EpicGamesLauncher.exe` oder unter
`Portal\Binaries\Win64`), aber noch nicht aktiv, erscheint
`Update auf <Version> bereitgestellt; wird beim naechsten Start aktiv.` statt
„keine Aktualisierung erkannt“. Nur die selbst gestarteten Prozesse werden
beendet, auch wenn die Wartezeit ins Zeitlimit gelaufen ist.

**Meta Horizon Link:** Erkannt wird die Installation über den
Deinstallationseintrag `Meta Horizon Link` (früher `Oculus`) oder den
Standardpfad `Program Files\Meta Horizon`. Laufen der Client, `OVRLibrarian`,
`OculusDash` oder ein Spiel unter `Software\Software\<Anwendung>`, wird der
Anbieter übersprungen. Sonst startet `Support\oculus-client\Client.exe`
versteckt; der Client prüft beim Start Kern- und Bibliotheksaktualisierungen
und stößt bei Bedarf `OVRLibrarian` bzw. den Dienst `OVRLibraryService` an.
`Wait-GameLauncherIdle -HideWindows` blendet Client- und
Librarian-Fenster während der Wartezeit aus, beobachtet zusätzlich
`%LOCALAPPDATA%\Oculus\OVRLibrarian.log` und `OVRLibraryService.log` und
ignoriert kleine E/A-Änderungen des weiterlaufenden Clients als
Hintergrundrauschen (`-IoNoiseThresholdBytes 65536`). Ein Zeitlimit wird als
Warnung (EventID 10805) protokolliert. `Client.exe` ist eine
Electron-Anwendung, die ihr Fenster trotz `-WindowStyle Hidden` später selbst
zeigt; deshalb blendet der Nachlauf die Fenster der UI-Prozesse aus und beendet
sie. `OVRServer_x64` wird bewusst **nicht** beendet: Der Dienst `OVRService`
startet ihn sonst sofort neu und startet dabei `Client.exe` sichtbar erneut
(beobachtet am 27.12.2026).
Vorher und nachher liest der Anbieter das Kern-Manifest
`Manifests\oculus-client.json` (Rückfall `Support\oculus-client\version`) und
alle Anwendungsmanifeste unter `Software\Manifests\*.json` (ohne `.mini`).
Änderungen an Version oder VersionCode erscheinen als
`Kern aktualisiert: ... -> ...` bzw. `Bibliothek aktualisiert: <App> (alt -> neu)`;
die Abschlusszeile nennt `Kern aktualisiert/unveraendert; Bibliothek: X von Y
Anwendungen aktualisiert`. Beendet werden nur die von diesem Lauf gestarteten
UI-Prozesse `Client`, `OVRLibrarian`, `OculusDash`, `OculusClient` und
`RemoteDesktopCompanion`; ein kurzer Nachlauf blendet neu auftauchende Fenster
aus und beendet sie erneut.

**SideQuest:** Die Installation wird über den Deinstallationseintrag
(`DisplayName` beginnt mit `SideQuest`) oder den Standardpfad
`Program Files\Hardware\VR\SideQuest` erkannt; die Dateiversion von
`SideQuest.exe` hat Vorrang. Lässt sich SideQuest nicht ermitteln, wird der
Anbieter ohne Warnung übersprungen. Läuft SideQuest, wird das Update mit
Warnung 10805 übersprungen. Sonst liest `Update-SideQuest` das neueste Release
`SideQuestVR/SideQuest` über die GitHub-API, vergleicht den Tag mit der
installierten Version und lädt den Windows-Setup-Installer
(`SideQuest-Setup-*-x64-win.exe`) sowie `latest.yml`. Die Base64-SHA-512 aus
`latest.yml` wird gegen die heruntergeladene Datei geprüft; stimmt sie nicht
oder fehlt `latest.yml`, wird kein Setup ausgeführt. Die Installation läuft
still mit `/S`; anschließend wird die neue Version nachgeprüft.

**Rai Pal:** Die installierte Version wird über den Deinstallationseintrag und
die Dateiversion von `Rai-Pal.exe` ermittelt (im Referenzsystem
`C:\Program Files\Hardware\VR\RaiPal`). Ist eine neuere GitHub-Version
verfügbar, lädt `Update-RaiPalInstallation` `updater-windows.zip`, prüft die
SHA-256 gegen die Prüfsumme aus dem GitHub-Release (Feld `digest`), entpackt das
enthaltene `RaiPal-Setup.exe` und installiert es still mit
`/S /NS /D=<Installationsordner>`. Fehlt die Prüfsumme oder weicht sie ab,
bricht der Anbieter ab und startet kein Setup. Liegt die Installation unter
`Program Files`, erledigt das im Wartungslauf der erhöhte Elternprozess
(Abschnitt „Rai Pal (Update vorab)“ im Log); der de-elevierte Kindprozess
erhält dafür `-SuppressElevationPrompt` und stellt nie eine UAC-Abfrage. Im
eingeschränkten Modus (`Update-GameLauncher -RestrictedMode`) wird ein Update,
das Administratorrechte verlangt, nicht heruntergeladen und nicht installiert:
Es erscheint eine Warnung (EventID 10805) mit der verfügbaren Version, und
Rai Pal startet danach mit der installierten Version für Datenbasis und
Spielescan. Nur ein manuell ohne Erhöhung gestarteter Aufruf ohne
`-RestrictedMode` fragt die Erhöhung noch ab. Danach
startet Rai Pal für den automatischen Scan; beobachtet werden die Prozesse und
das Log `%APPDATA%\raicuparta\rai-pal\data\logs\Rai Pal.log`. Das Rai-Pal-Fenster
wird während des Scans mit `Wait-GameLauncherIdle -HideWindows` im
Sekundentakt ausgeblendet. Ist die Release-Abfrage nicht möglich (offline),
gilt der Anbieter als übersprungen, nicht als fehlgeschlagen. Läuft Rai Pal
bereits, wird nichts angefasst. Das Setup ist laut Protokoll `NotSigned`; die
Signatur wird protokolliert, die Inhaltsbindung leistet die SHA-256-Prüfung.

Alle Anbieter verwenden die EventIDs des Schritts 8: Warnungen und
Übersprünge erscheinen als `10802` bzw. `10805`, Fehler als `10806`; die
Meldung nennt den Anbieter (Steam, Ubisoft Connect, Epic Games Launcher,
Knossos.NET, Meta Horizon Link, SideQuest, Rai Pal). Die Teil-Exit-Codes sind
1 = Steam, 2 = Ubisoft Connect, 4 = Epic Games Launcher, 8 = Knossos.NET,
16 = Meta Horizon Link, 32 = Rai Pal und 64 = SideQuest. Die vollständige
Zuordnung steht in
[`EVENTIDS.md`](EVENTIDS.md).

Geprüft am 15.11.2026 (Steam): `-silent` allein blieb im Anmeldefenster; mit
`-silent -login rschwilden` meldete sich Steam über das gespeicherte Token an.
`-shutdown` beendete alle Steam-Prozesse. Alle 56 App-Manifeste standen auf
`StateFlags 4`.

`Remove-Bloatware` entfernt unerwünschte Programme, die bei Updates
unabsichtlich mitinstalliert werden. Die Liste steht in
`Private/Get-BloatwareDefinition.ps1` (derzeit NVIDIA App, NVIDIA
HD-Audiotreiber, Game Bar, Xbox, Xbox-Service, Microsoft Edge für Game Bar,
Java Auto Updater `jusched`, JackettService sowie die abgekündigten Microsoft-Komponenten
Microsoft 365 Companions, Cortana, Teams (classic), Teams Machine-Wide
Installer, Windows Subsystem for Android, Amazon Appstore, Skype, Xbox Console
Companion, WordPad und Windows PowerShell 2.0) und lässt sich durch einen
weiteren Eintrag ergänzen. Unterstützt werden sechs Typen:

| Typ | Erkennung | Entfernung |
|---|---|---|
| `Registry` | Uninstall-Schlüssel von HKLM (32/64 Bit) und HKCU, `DisplayName` per regulärem Ausdruck | `QuietUninstallString`/`UninstallString`; MSI als `msiexec /x <GUID> /qn /norestart`; NVIDIA-Komponenten (RunDll32 + `NVI2.DLL`) direkt mit `-silent -n`, Exit-Code 1 = Neustart erforderlich; sonst `cmd.exe /c` mit zusätzlicher Quote-Umschließung. Der Programmteil muss unter Program Files, Program Files (x86), System32 oder SysWOW64 liegen; Skript-Interpreter (cmd.exe, powershell.exe, wscript.exe, …) werden abgelehnt. |
| `Appx` | `Get-AppxPackage` (Paketname), optional mit `AllUsers = $true` für alle Benutzer | `Remove-AppxPackage` (optional `-AllUsers`) plus best-effort Entfernung der Bereitstellung; ein optionaler `InventoryKey` räumt den XPD-Inventareintrag auf (z. B. bei Microsoft 365 Companions) |
| `Service` | `Get-Service` (Dienstname) | Dienst stoppen, Starttyp `Disabled` (deaktiviert, nicht gelöscht) |
| `Autostart` | Run-/RunOnce-Werte in HKLM (32/64 Bit) und HKCU, Wertname oder Befehl per regulärem Ausdruck; optional zusätzlich ein Windows-Dienst (`ServiceName`, `ServiceImageMatch`) | Wert entfernen; optional Policy-Werte setzen (z. B. `EnableJavaUpdate=0`); einen passenden Dienst stoppen und auf `Disabled` setzen |
| `Capability` | CBS-Vorprüfung, dann `Get-WindowsCapability` (Capability-Name, Zustand `Installed`) | `Remove-WindowsCapability` (z. B. WordPad) |
| `OptionalFeature` | `Win32_OptionalFeature` (CIM, Feature-Zustand `Enabled`); Rueckfall: CBS-Vorpruefung und `Get-WindowsOptionalFeature` | `Disable-WindowsOptionalFeature -NoRestart` (z. B. Windows PowerShell 2.0); ein erforderlicher Neustart steht im Log |

Für `Capability` prüft `Test-BloatwareCbsPackagePresent` zuerst die
CBS-Paketliste in der Registry. Fehlt dort jedes passende Paket, ist der
Eintrag sicher nicht installiert; der teure DISM-Aufruf entfällt. Das ist
wichtig, weil `Get-WindowsCapability -Online` und
`Get-WindowsOptionalFeature -Online` auf einem System mit aktivem
Windows-Servicing mehrere Minuten brauchen können: Im Lauf 13.12.2026
kostete die vergebliche WordPad-Prüfung 4:24 Minuten, die
PowerShell-2.0-Prüfung 6:39 Minuten. Seit 0.50.0 fragt `OptionalFeature`
den tatsächlichen Feature-Zustand über `Get-BloatwareOptionalFeatureState`
(`Win32_OptionalFeature` per CIM) ab und cached das Ergebnis im
`InventoryCache`. Das Restpaket `Microsoft-Windows-PowerShell-V2-Client-Package`
täuscht die CBS-Vorprüfung damit nicht mehr; im Lauf 14.12.2026 kostete
PowerShell 2.0 weiterhin 4:24 Minuten, weil das Paket die Vorprüfung
passierte und DISM am hängenden `DismHost` scheiterte. Scheitert die
CIM-Abfrage, bleibt der bisherige Weg über CBS-Vorprüfung und DISM als
Rückfall aktiv.

Der Eintrag `Teams (classic)` entfernt das Appx-Paket `MicrosoftTeams` (Teams
free/classic) und den `Teams Machine-Wide Installer`. Die per Benutzer
installierte Squirrel-Version von Teams classic (`%LOCALAPPDATA%\Microsoft\Teams`)
wird bewusst nicht angefasst: Dafür gibt es keinen dokumentierten, sicheren
Deinstallationsweg für einen erhöhten Wartungslauf. Das neue Teams (`MSTeams`)
bleibt in jedem Fall erhalten.

Der Eintrag `Java Auto Updater (jusched)` deaktiviert den Autostart von
`jusched.exe` und setzt zusätzlich `EnableJavaUpdate=0` unter den
Java-Update-Policy-Schlüsseln (32/64 Bit), damit der Auto-Updater nicht
erneut aktiviert wird. Laufende Prozesse werden nicht beendet; die
Deaktivierung wirkt ab der nächsten Anmeldung. Der Eintrag `JackettService`
erkennt zusätzlich zum Run-Eintrag den Windows-Dienst `Jackett`
(`C:\ProgramData\Jackett\JackettService.exe`), stoppt ihn und setzt seinen
Starttyp auf `Disabled`. Ein bereits gestoppter und deaktivierter Dienst wird
ohne erneute Aktion übersprungen.

Vor jeder Deinstallation wird geprüft, ob der Eintrag überhaupt installiert
ist. Ein nicht installierter Eintrag wird übersprungen; das ist **kein
Fehler** und erzeugt weder einen fehlerindizierenden Exit-Code noch einen
EventLog-Fehler. Schlägt die Entfernung eines tatsächlich installierten
Eintrags fehl, werden die übrigen weiterhin versucht; der Schritt schlägt am
Ende fehl. Der Abschluss steht als Bewertungszeile im Log, z. B.:

```text
Bloatware: 1 von 18 unerwuenschten Programmen installiert, 1 deinstalliert.
```

Bei deaktivierten Diensten, Autostart-Einträgen bzw. Fehlern ergänzt die
Zeile die entsprechenden Zähler. Ist keiner der Einträge installiert, erscheint die Bewertungszeile
trotzdem (`0/<Anzahl> …`) und der Schritt wird mit Warnung (Warnung des
Schritts 4) übersprungen; Fehler beim Entfernen eines installierten Eintrags
werden mit der Fehler-EventID des Schritts 4 protokolliert. Der Schritt läuft
mit erhöhten Rechten und mit
deaktiviertem Watchdog, damit laufende Deinstallationen nicht gewaltsam
abgebrochen werden.

Die TUI-Unteroption „Bloatware-Autostarts deaktivieren“ auf dem Hauptbild fasst
die beiden Autostart-Unterpunkte in den Detaileinstellungen von #4 zusammen
(Java Auto Updater und JackettService, Standard je **an**). Sind beide aktiv,
zeigt sie `[x]`, bei nur einem aktiven `[·]` (hell und bedienbar) und bei
beiden aus `[ ]`. Die Leertaste auf der summierenden Option schaltet zuerst
alle Autostart-Unterpunkte aus und danach zwischen allen aus und allen an
(`[·]` → `[ ]` → `[x]` → `[ ]`); die beiden Detailoptionen lassen sich
einzeln schalten. In den Detaileinstellungen stehen zusätzlich die 16
Bloatware-Programme (Standard: alle an) sowie die zwei Autostart-Unterpunkte
zur Auswahl; abgewählte Namen gehen als `-ExcludeName` an `Remove-Bloatware`
und `Disable-BloatwareAutostart`. Ist der Schritt „Bloatware deinstallieren“
abgewählt, aber mindestens ein Autostart-Unterpunkt aktiv, deaktiviert
`Disable-BloatwareAutostart` die ausgewählten Autostart-Einträge bzw. den
Jackett-Dienst unabhängig davon (eigener Abschnitt `Bloatware-Autostarts` im
Log). Das erfordert weiterhin Administratorrechte.

### VolumeCaches-Allowlist (cleanmgr)

`Invoke-DiskCleanup` setzt `StateFlags0001` nur noch für die Handler einer
festen Allowlist (28 Einträge, Stand 30.11.2026). Alle anderen
`VolumeCaches`-Unterschlüssel werden auf 0 gesetzt und damit nicht
ausgeführt – auch Handler, die erst durch ein Windows-Update oder von
Drittanbietern hinzukommen. Das Log nennt die aktiven Handler und die
abgewählten mit dem Hinweis `Abgewaehlt (nicht in Allowlist):`.

Bewusst nicht in der Allowlist:

| Handler | Grund |
|---|---|
| `DownloadsFolder` | würde den Inhalt des Downloads-Ordners löschen |
| `Recycle Bin` | `Clear-RecycleBin -Force` leert den Papierkorb in Sekunden statt Minuten |
| `Device Driver Packages` | entfernt Treiberpakete; kann Geräte funktionsunfähig machen |
| `Language Pack` | entfernt Sprachdateien; kann die Anzeigesprache beschädigen |

Neue, geprüfte Handler werden in `Invoke-DiskCleanup.ps1` in der Variablen
`$allowedHandlers` ergänzt.

Den Papierkorb leert `Invoke-RecycleBinClear` vor cleanmgr in einem eigenen,
versteckten Windows-PowerShell-Prozess. Das Zeitlimit beträgt **120 Sekunden je
Versuch**; die Versuchszeile im Tageslog nennt es als `(Zeitlimit 120 s)`, die
tatsächliche Dauer steht in der Bilanzzeile. Läuft das Limit ab, wird der
Vorgang genau einmal wiederholt. Bleiben
danach Einträge übrig, nennt das Log die verbleibende Anzahl und der Schritt
scheitert sichtbar in der Zusammenfassung; cleanmgr läuft vorher noch. Damit
fällt ein nicht geleerter Papierkorb nicht mehr nur als Warnung durch.

### Temporäre Verzeichnisse

`Clear-TempDirectory` leert die in `Private/Get-TempDirectoryDefinition.ps1`
hinterlegten Verzeichnisse:

| Eintrag | Pfad |
|---|---|
| `Benutzer-Temp` | `%TEMP%` |
| `Windows-Temp` | `%SystemRoot%\Temp` |
| `Windows-SystemTemp` | `%SystemRoot%\SystemTemp` |
| `LocalService-Temp` | `%SystemRoot%\ServiceProfiles\LocalService\AppData\Local\Temp` |
| `NetworkService-Temp` | `%SystemRoot%\ServiceProfiles\NetworkService\AppData\Local\Temp` |
| `UWP-TempStates` | `%LOCALAPPDATA%\Packages\*\LocalCache\TempState` |
| `Windows-Update-Cache` | `%SystemRoot%\SoftwareDistribution\Download` |
| `CrashDumps` | `%LOCALAPPDATA%\CrashDumps` |

Die klassischen Temp-Verzeichnisse (`%TEMP%`, `%SystemRoot%\Temp`,
`%SystemRoot%\SystemTemp`) werden bewusst zusätzlich direkt geleert, weil
`cleanmgr` im Handler `Temporary Files` nur Dateien entfernt, die seit
mindestens 7 Tagen nicht mehr verwendet wurden (`LastAccess = 7`); neuere
Dateien blieben sonst liegen.

Im `Benutzer-Temp` bleiben die Kompatibilitäts-Proxy-Ordner von PowerShell 7
(`remoteIpMoProxy_*`) stehen. Sie gehören zum laufenden Prozess; nach dem
Löschen schlagen spätere Modulimporte fehl. Im Lauf am 19.11.2026 konnte die
Diagnose deshalb `Get-WinEvent` nicht laden und schrieb keine Ereignisse ins
Paket. Bestände früherer Sitzungen werden entfernt, sobald sie älter als
20 Stunden sind. WinMaintenance selbst erzeugt sie seit 0.41.3 nicht mehr;
andere PowerShell-7-Prozesse können weiterhin solche Ordner anlegen.

Ziele, die selbst eine Verknüpfung (Junction/Symlink) sind, werden nicht
geleert: Der erhöhte Lauf folgt keinem Reparse-Point, sondern überspringt das
Ziel und protokolliert es. Bei den Proxy-Ordnern wird ein Link nur als Link
entfernt, nie das dahinterliegende Verzeichnis.

Läuft ein Windows-Installer (Mutex `Global\_MSIExecute` oder eine aktive
`msiexec.exe`-Installation), wartet `Clear-TempDirectory` bis zu 60 Sekunden
und überspringt die Bereinigung dann mit einer Warnung. Ein Setup kann seine
Payload unter `%TEMP%` oder `%SystemRoot%\Temp` abgelegt haben; ein Löschen
während der Installation würde es beschädigen. Der Schritt endet als
`übersprungen`, nicht als Fehler, und der Lauf macht mit der
Datenträgerbereinigung weiter.

Weiterhin `cleanmgr` vorbehalten und deshalb hier nicht enthalten:

| cleanmgr-Handler | abgedeckte Pfade |
|---|---|
| `Windows Error Reporting Files` | `%ProgramData%\Microsoft\Windows\WER\` (ReportQueue und ReportArchive) |
| `System error memory dump files` | `%SystemRoot%\MEMORY.DMP` |
| `System error minidump files` | `%SystemRoot%\Minidump` |

`cleanmgr` löscht in `Temporary Files` allerdings nur Dateien, die seit
mindestens 7 Tagen nicht mehr verwendet wurden (`LastAccess = 7`). Neuere
Dateien bleiben dort liegen.

Gelöscht wird der Inhalt; die Verzeichnisse selbst bleiben bestehen. Gesperrte
oder gerade verwendete Dateien werden übersprungen und im Log gezählt – sie
führen zu keinem Fehler und damit zu keinem fehlerindizierenden Exit-Code.
Verknüpfungen (Junctions, Symlinks) werden nur als Verknüpfung entfernt, nicht
deren Ziel. Platzhalter wie `*` sind erlaubt; jeder Treffer wird einzeln
geleert. Weitere Verzeichnisse ergänzt man über einen zusätzlichen Eintrag in
`Get-TempDirectoryDefinition`.

Das Löschen erfordert erhöhte Rechte (Dienstekonten, Windows-Update-Cache);
ohne Erhöhung startet die Funktion einen erhöhten Kindprozess per UAC. In der
Vollwartung läuft die Bereinigung als Teil von Schritt 11
(Datenträgerbereinigung) und teilt sich dessen Exit-Code 12. Zuerst werden die
temporären Verzeichnisse geleert, danach wird `cleanmgr` gestartet. Beide
Aufrufe teilen sich ein Watchdog-Zeitbudget von **11 Minuten**. Bei
Zeitüberschreitung wird der Prozessbaum sofort beendet
(`-ImmediateKillOnTimeout`): `cleanmgr` läuft im versteckten Wrapper ohne
Fenster, eine Karenzzeit brächte nichts. Das Budget lag bis 0.41.3 bei
9 Minuten; am 25.11.2026 brauchte die Bereinigung nach Patchtagen mehr als
10 Minuten, der unmittelbar folgende Lauf nur 24 Sekunden. So verhindert ein
hängender `cleanmgr` nicht mehr die vorherige Temp-Bereinigung. Gegen den
bekannten `cleanmgr /sagerun`-Hänger am Fortschrittsfenster – der Prozess
wartet dort ohne Mausbewegung auf ein Neuzeichnen – startet
`Invoke-DiskCleanup` während des Aufrufs einen Hintergrund-Timer
(`Start-CleanmgrWindowKeepAlive`), der alle 2 Sekunden die Top-Level-Fenster
von `cleanmgr` per `RedrawWindow` neu zeichnet und `WM_MOUSEMOVE` sendet. Das
Log nennt die Anzahl der Impulse und Fensteraufrufe als Zeile
`cleanmgr-Fenster: …`; bleibt `cleanmgr` aus einem anderen Grund hängen,
greift weiterhin der Watchdog. Der
Windows-Update-Cache wird von Windows Update neu aufgebaut; hält ein laufendes
Update Dateien gesperrt, werden sie übersprungen. Der Abschluss steht als Zeile
`Temporaere Verzeichnisse: X Dateien und Y Verzeichnisse geloescht, es
verbleiben Z Eintraege in Benutzung, N MB freigegeben, M nicht vorhanden.` im
Log.

### Alte WinMaintenance-Logs löschen (Unteroption)

Das TUI bietet unter "Datenträgerbereinigung" die Unteroption **Alte
WinMaintenance-Logs löschen** (Standard: **aus**). Sie ist von der
Datenträgerbereinigung entkoppelt und lässt sich auch bei abgewähltem Schritt
aktivieren; ihr Zustand verändert die Anzeige des Hauptpunkts nicht. In den
Detaileinstellungen von #11 stehen außerdem **Temporäre Verzeichnisse leeren**,
**Papierkorb leeren** und **cleanmgr ausführen** (je Standard an, an den
Hauptpunkt gekoppelt, Konfigurationsschlüssel `cleanupTempDirectories`,
`cleanupRecycleBin`, `cleanupCleanMgr`), **Benutzerdefinierte Verzeichnisse**
(Liste aus Pfad und Schalter „samt Inhalt“/„falls leer“, initial
`%USERPROFILE%\Documents\temp\` mit „samt Inhalt“, standardmäßig an und bei
leerer Liste aus) und **Entwickler-Caches leeren** als `auto`/`on`/`off`
(Standard `auto`: folgt der Datenträgerbereinigung). Sind alle drei Kernaufgaben
abgewählt, gilt die Datenträgerbereinigung als aus; unabhängige Optionen laufen
weiter. `Invoke-DiskCleanup` nimmt dafür `-SkipRecycleBin` und `-SkipCleanMgr`
entgegen; bei `-SkipCleanMgr` bleiben auch die VolumeCaches-Registrywerte
unberührt. Das Skript ruft `Remove-MaintenanceLogArchive` unabhängig davon
auf (für Einzelaufrufe bleibt `Invoke-DiskCleanup -DeleteOldLogs`) und entfernt
im Benutzerprofil alle `WinMaintenance_*.log` und `WinMaintenance_*.zip` sowie
die Aufzeichnungen von `Start-RecordedRun.ps1` (`WinMaintenance-ConPTY_*.log`,
`WinMaintenance-ConPTY-RawANSI_*.log`, `WinMaintenance-Mitschnitt-*.log`) –
ausgenommen die Logdatei des laufenden Laufs und ihre Begleit-ZIP.
Aufzeichnungen, die noch geschrieben werden – geöffnet oder in den letzten
zehn Minuten geändert –, werden übersprungen und bleiben erhalten. Fremde
Dateien und Unterordner bleiben unberührt. Das Log nennt die Anzahl der
gelöschten LOG-, ZIP- und Aufzeichnungsdateien, die übersprungenen Dateien
sowie die freigegebene Datenmenge. Nicht löschbare Dateien erscheinen als
Warnung (EventID 2011), der Lauf läuft weiter.

### Benutzerdefinierte Verzeichnisse (Unteroption)

Unter **Datenträgerbereinigung** führt die Detailzeile **Benutzerdefinierte
Verzeichnisse** eine Liste von Verzeichnissen mit je einem Schalter pro Eintrag:
**samt Inhalt** entfernt Inhalt und Verzeichnis selbst (leer oder nicht leer),
**falls leer** entfernt das Verzeichnis nur, wenn es leer ist oder
ausschließlich bloße Verzeichnisverwaltungsdateien enthält (`desktop.ini`,
`Thumbs.db`, `ehthumbs.db`, `ehthumbs_vista.db`, `.DS_Store`, `.directory`,
`.localized`; Gross-/Kleinschreibung egal). Enthält ein solches Verzeichnis
eine sonstige Datei oder ein Unterverzeichnis, bleibt es unverändert und wird
als nicht leer gezählt. Initial ist `%USERPROFILE%\Documents\temp\` mit
„samt Inhalt“ eingetragen; der Punkt ist bei nicht leerer Liste standardmäßig
aktiv und bei leerer Liste aus. `EINFÜGEN` öffnet den mehrzeiligen Editor (dort
bleibt `Enter` für eine neue Zeile zuständig; `F3` schaltet für die aktuelle
Zeile zwischen „samt Inhalt“ und „falls leer“ um; die Spalte `Modus` zeigt den
Schalter), `Leertaste` schaltet den Punkt bei nicht leerer Liste um. Die
Beschreibung lautet in Listenhinweis, Detailblock, Legende
(`EINFÜGEN=Liste bearbeiten`) und Schritt-Hinweis einheitlich
`EINFÜGEN = bearbeiten`. Manuelles Abwählen bleibt erhalten; wird die Liste
geleert und später wieder gefüllt, startet der Punkt erneut aktiviert.
Gespeichert werden `cleanupCustomDirectories` (Liste aus `path` und `emptyOnly`;
`emptyOnly: false` = samt Inhalt, `true` = nur falls leer) und
`cleanupCustomDirectoriesEnabled`. Ältere reine String-Listen sind ungültig und
werden wie andere veraltete Schemata durch Standardwerte ersetzt.

Wird der Hauptpunkt **#11 Datenträgerbereinigung** abgewählt, wird die Option
automatisch mit abgewählt. Auf der Detailseite lässt sie sich bei verfügbarem
Hauptpunkt (inklusive UAC-Freigabe) und nicht leerer Liste umgekehrt manuell
wieder aktivieren; der Hauptpunkt bleibt dabei `[ ]`. Abhängigkeiten (z. B. beim
Laden der Konfiguration) erhalten diese manuelle Aktivierung; ein erneutes
Abwählen von #11 setzt sie wieder zurück.

Die Ausführung läuft als verborgener Unterpunkt von Schritt 11
(`Clear-CustomCleanupDirectory`, Watchdog 5 Minuten) und teilt Exit-Code 11
sowie EventID-Block 111xx. Sie ist von der Datenträgerbereinigung entkoppelt
und läuft bei aktiver Option und nicht leerer Liste auch bei abgewähltem
Hauptpunkt; ohne UAC-Freigabe bleibt sie aus. Einträge, die in den letzten zehn
Minuten geändert wurden, bleiben erhalten; bei einem frischen Verzeichnis wird
der Teilbaum übersprungen, bei „falls leer“ auch ein frisches
Verwaltungsdatei-Objekt. Gesperrte Dateien und Verzeichnisse werden nicht
gewaltsam geöffnet oder geschlossen, sondern übersprungen; Verknüpfungen werden
nicht betreten. Der Modus wird vom Skript in `-Path` (samt Inhalt) und
`-EmptyOnlyPath` (nur falls leer) getrennt; doppelt eingetragene Pfade werden
einmal verarbeitet, „samt Inhalt“ hat dabei Vorrang. Das Log nennt je Eintrag
den Modus und die Bilanz einschließlich der Anzahl nicht leerer Einträge der
Kategorie „nur falls leer“. Zulässig sind nur absolute lokale Laufwerkspfade
ohne Platzhalter, die keine geschützten System-, Programm-, Benutzer- oder
WinMaintenance-Bereiche betreffen. Ungültige oder nicht lesbare Einträge
erzeugen eine Warnung 11205, brechen den Schritt aber nicht ab.

**Aufzeichnung:** `Start-RecordedRun.ps1` startet WinMaintenance in einer nicht
erhöhten Shell zwingend mit `-SkipElevation`, damit der UAC-Selbstneustart keine
eigene Shell öffnet und der gesamte Lauf im ConPTY-Mitschnitt bleibt. In einer
erhöhten Shell erbt das Kind den erhöhten Token direkt. `-Source Repo`
(Standard) nutzt `Scripts\WinMaintenance.ps1`, `-Source Deploy` die
Einzeldatei-Fassung `Deploy\WinMaintenance.ps1` mit Arbeitsverzeichnis
`Deploy`. Das Deploy-Bundle entpackt Modul und TUI nach `Deploy\.module` und
entfernt diesen Ordner am Laufende nur, wenn keine andere aktive
Bundle-Sitzung ihn noch nutzt (`bundle-session-*.lock`); ein paralleler Start
im Konfigurationsmodus löscht damit nicht das Modul eines laufenden Laufs.

Die ConPTY-Konsole startet standardmäßig in der aktuellen Fenstergröße
(Rückfall 30 Zeilen × 120 Spalten) und folgt Fenster-Resizes live. Mit
`-Columns` und `-Rows` (Spalten/Zeilen, 40–500 bzw. 10–200) oder `-RandomSize`
(je Aufruf zufällig 100–140 Spalten und 25–39 Zeilen) lässt sich eine
**Startgröße** vorgeben: Sie bleibt aktiv, bis sich die Größe des sichtbaren
Fensters tatsächlich ändert; danach folgt der Recorder wieder dem Fenster.
Bei Plain-Aufzeichnung (auch automatischem Rückfall) wirkt die Startgröße
nicht. Der lokale Befehl `/rekorder` nimmt `PS7`/`PS5`, `Elevated`/`Unelevated`,
`Repo`/`Deploy` sowie für die Größe `auto`, `SpaltenxZeilen` (z. B. `140x40`)
oder `Zufall` entgegen; Groß-/Kleinschreibung ist egal. Er startet immer mit
`-NoWait`, damit sich das Fenster nach dem Lauf selbst beendet. Die Timeline
(`WinMaintenance-ConPTY_<Stempel>.log`) enthält nur die normalen
Konsolenmeldungen; reine TUI-Fortschrittsframes (Cursor speichern/wiederherstellen
bzw. Vollbild mit ausgeblendetem Cursor) sowie reine Leerzeichen-Löschzeilen der
PowerShell-7-Fortschrittsanzeige werden ausgeblendet. Die RawANSI-Datei
enthält weiterhin den vollständigen, exakten Ausgabestrom einschließlich aller
Frames.

### Benutzereigene Skripte

Der Hauptpunkt **Benutzereigene Skripte** (#18, Step-ID `UserScripts`) ist der
letzte Wartungsschritt vor der Zusammenfassung und standardmäßig **aus**. In den
Detaileinstellungen von #18 wird jedes konfigurierte Skript einzeln mit
Name, Pfad und Hinweis `Admin` oder `Benutzer` aufgeführt und per Leertaste
ein-/ausgeschaltet; auf der Detailseite startet `Enter` die Wartung, `EINFÜGEN`
öffnet den Listeneditor (dort fügt `Enter` eine neue Zeile ein). Dort steht ein
Skript pro Zeile im Format `Name | Pfad | Admin | Parameter` (`ja`/`nein` für
Admin, das Parameterfeld ist optional und darf Kommandozeilenargumente inklusive
Anführungszeichen enthalten); `%USERPROFILE%` und andere Umgebungsvariablen sind
erlaubt. Initial eingetragen ist `StartMenüCleaner` mit
`%USERPROFILE%\Documents\QuellCode\OpenCode_default\StartMenüCleaner\Skripte\startmenu.ps1`,
Admin-Rechten und den Parametern `-Repair -Backup`.

`Invoke-UserScript` startet jedes aktivierte Skript in einem eigenen Prozess im
Skriptverzeichnis mit einem Zeitlimit von 10 Minuten. Die Liste `userScripts`
wird über `Get-MaintenanceActionPrelude` als Objektarray vollständig in den
Watchdog-Kindprozess übernommen. Unterstützt werden `.ps1`
(laufende PowerShell-Engine), `.cmd`/`.bat` (`cmd.exe`) sowie `.vbs`, `.vbe`,
`.js`, `.jse`, `.wsf` und `.wsh` (`cscript.exe`); andere Endungen, fehlende
Dateien und Verknüpfungen werden mit Warnung abgelehnt. Die optionalen
Parameter werden nach Windows-Kommandozeilenregeln in einzelne Argumente
zerlegt (Leerzeichen trennen, doppelte Anführungszeichen gruppieren) und an
das Skript übergeben; ein nicht geschlossenes Anführungszeichen wird bereits
im Editor gemeldet. Skripte mit Admin-Kennzeichnung laufen nur im erhöhten
Kontext und werden ohne Erhöhung übersprungen; Skripte ohne Admin-Kennzeichnung
werden bei erhöhtem Wartungslauf de-eleviert. Ausgabe, Exit-Code, Laufzeit und
Timeout-Abbruch stehen im Tageslog; Fehler und Timeouts stoppen die übrigen
Skripte nicht, der Schritt scheitert am Ende aber mit Bilanz. Der Hauptpunkt
nutzt Exit-Code 18 und den EventID-Block 118xx. Fehlermeldungen aus dem
Watchdog-Kindprozess werden als UTF-8 geschrieben und gelesen, damit Umlaute
(z. B. in `StartMenüCleaner`) auch in der Abschlussmeldung und im Diagnose-ZIP
erhalten bleiben. Die UTF-8-Umstellung erfolgt im Kindprozess erst zum Schreiben
der Fehler-Markerzeile; während der Ausführung behalten verschachtelte
benutzereigene Skripte ihre Konsolen-Codepage, sodass auch deren Ausgabe im
Tageslog (z. B. `Änderung`, `Einträge`, `Übersprungen`) korrekt erscheint.
`Invoke-UserScript` setzt für die Dauer eines Kindprozesses die OEM-Codepage
des Systems und übergibt sie als `-StandardOutputEncoding` an
`Invoke-ExternalCommandWithTimeout`; dadurch bleiben Umlaute auch bei
abweichender `Console.OutputEncoding` des Hosts (z. B. UTF-8) erhalten.

### Windows-Update-Cache leeren (Unteroption)

das TUI bietet unter dem Schritt "Windows Update" die Unteroption
"Update-Cache vorher sicher leeren" an (Standard: **aus**). In den
Detaileinstellungen von #21 ist sie auch bei abgewähltem Hauptpunkt Windows
Update wählbar (benötigt Administratorrechte); wird der Hauptpunkt abgewählt,
wird die Option automatisch mit abgewählt. Ist sie aktiviert, führt die
Vollwartung die Funktion `Clear-WindowsUpdateCache` aus – vor
`Install-PendingWindowsUpdate`, bei abgewähltem Hauptpunkt auch isoliert.

Diese stoppt den Dienst `wuauserv` (Windows Update) sowie best-effort `bits`
und `dosvc` (Delivery Optimization), löscht den Inhalt von
`%SystemRoot%\SoftwareDistribution\Download` und startet zuvor laufende
Dienste wieder. Gesperrte Dateien – etwa weil Windows Update gerade aktiv ist
oder ein Neustart aussteht – werden übersprungen; der Schritt gilt dennoch als
erfolgreich. Ein Fehler bei der Cache-Leerung führt zum Exit-Code **20**
(Windows-Update-Schritt).

### JDownloader 2

`Update-JDownloader` läuft mit dem TUI-Schalter **CLI-Tools aktualisieren**
(Schritt 10), nach dem Conda-Update; einen
eigenen TUI-Eintrag gibt es nicht. Es erkennt die Installation an
`JDownloader.jar` und
`build.json` (übliche Orte unter `Program Files`, `Program Files (x86)` und
`%LOCALAPPDATA%`, auch `…\HTML\JDownloader`). Läuft JDownloader bereits
(Prozess mit `JDownloader.jar` oder `JDownloader.lock`), wird der Schritt
übersprungen, damit keine Sitzung beendet wird.

Für den Lauf wird `autostartdownloadoption` in
`cfg\org.jdownloader.settings.GeneralSettings.json` auf `NEVER` gesetzt und
`linkgrabberautostartenabled` deaktiviert; beide Dateien werden anschließend
unverändert zurückgeschrieben. Dadurch verarbeitet der Updater keine Downloads
und keinen Linkgrabber, obwohl JDownloader gestartet wird. Gestartet wird
`java -Djava.awt.headless=true -jar JDownloader.jar -forceupdate`; das Log
nennt Revision und Build-Datum vorher/nachher sowie die Dauer. Ein
Revisionswechsel gilt als Update. Der Updater wiederholt abgelehnte Anfragen
(HTTP 400/403/5xx) je nach Fehler über einen anderen Endpunkt; erst wenn keine
abgeschlossene Prüfung folgt, meldet der Schritt die Ablehnung als Warnung
(Warnung des Schritts 11). Eine erfolgreiche Prüfung ohne neue Revision gilt
als „bereits aktuell“ und erzeugt keine Warnung. Der Schritt läuft im
Benutzerkontext; ein erhöhter Aufrufer wird de-eleviert.

### BleachBit winapp2.ini

`Update-BleachBitWinapp2` läuft ebenfalls mit dem Schalter **CLI-Tools
aktualisieren** (Schritt 10). Es ruft `bleachbit_console.exe
--update-winapp2` auf.
BleachBit legt die Datei im Benutzerprofil unter
`%APPDATA%\BleachBit\cleaners\winapp2.ini` ab (nicht im Installationsordner);
der Schritt muss deshalb im Benutzerkontext laufen und wird bei erhöhtem
Aufrufer de-eleviert. Das Log nennt Exit-Code, Dauer sowie Größe und Stand der
Datei vorher/nachher; ist sie unverändert, steht dort `winapp2.ini
unveraendert`. Fehlt BleachBit, wird der Schritt mit Warnung des Schritts 11
übersprungen.

### OCCT

`Update-Occt` läuft ebenfalls mit dem Schalter **CLI-Tools aktualisieren**
(Schritt 10) als letzter Unterpunkt; einen eigenen TUI-Eintrag gibt es nicht.
Es liefert ein Ergebnisobjekt mit Status `aktualisiert`, `bereits aktuell`,
`uebersprungen` oder `abgebrochen`, das `Update-CliTool` in die Abschlusszeile
`CLI-Tools: ...` einrechnet.
Die portable Installation liegt standardmäßig unter
`C:\Program Files\Zubehoer\OCCT.exe` neben `OCCT.config.json`. Der eingebaute
OCCT-Updater ist GUI-basiert und wird nicht verwendet. Stattdessen liest
`Get-OcctRelease` die neueste stabile Personal-Fassung aus den
winget-Manifesten (`OCBase.OCCT.Personal`: Version, offizielle Download-URL,
SHA-256, Release-Datum). Da die v17-Launcher-EXE keine auswertbare Dateiversion
trägt, vergleicht `Update-Occt` den SHA-256 der vorhandenen `OCCT.exe` mit der
Prüfsumme der neuesten Fassung; bei Gleichstand lautet die Logzeile
`OCCT: bereits aktuell (<Version>).`

Bei einer neueren Fassung lädt der Schritt die offizielle Portable-EXE, prüft
Größe, SHA-256 und die gültige Authenticode-Signatur von OCBASE und ersetzt nur
`OCCT.exe`; `OCCT.config.json` bleibt unverändert erhalten. Für den Austausch
wird die neue Datei im Zielordner zwischengespeichert, die bisherige EXE
gesichert und bei einem Fehler zurückgeschrieben. Laufen Prozesse `OCCT` oder
`OCCTGUI` (oder werden sie während des Downloads gestartet), gilt der Schritt
als übersprungen, damit kein Stresstest gestört wird. Fehlt OCCT, schlagen
Release-Abruf oder Download fehl, wird mit Warnung des Schritts 11
(EventID 11105) übersprungen; abweichende Prüfsummen oder Signaturen sind
Fehler (EventID 11106). Das Ersetzen unter `Program Files` benötigt
Administratorrechte: Im erhöhten Vollauf läuft nur OCCT im Elternprozess,
während die übrigen CLI-Werkzeuge, JDownloader und BleachBit de-eleviert
bleiben. Ein direkter, nicht erhöhter Aufruf erhöht einmalig über
`Invoke-ElevatedCommand`; im eingeschränkten Modus wird ein nötiges Update ohne
UAC-Abfrage und ohne Download übersprungen.

### Microsoft-Store-Updates

`Update-StoreApplication` nutzt die bereits mit aktuellen Store-Versionen
mitgelieferte **Store-CLI `store.exe`** im Benutzerkontext. Die bisherige
winget-Quelle `msstore` erkennt hier vor allem klassische Win32-Programme und
ist kein vollständiger Ersatz für die Update-Suche der Store-App.
Es wird nichts zusätzlich installiert und keine private WinRT-API verwendet.
Fehlt `store.exe` (z. B. auf älteren Windows-/Store-Versionen), wird mit
Warnung des Schritts 16 übersprungen; dann die Store-App manuell prüfen/aktualisieren.

Der Schritt läuft nur, wenn er im TUI aktiviert ist. Ist er abgewählt,
erscheint `Microsoft Store Updates uebersprungen (TUI).` und der Fortschritt
zählt ihn nicht mit.

Ablauf ohne Namens- oder Herausgeberfilter:

1. Appx-Versionen des angemeldeten Benutzers erfassen.
2. `store updates` ausführen (maximal 60 Sekunden). Die CLI listet die
   Angebote und fragt danach interaktiv, ob sie sofort installiert werden
   sollen. Im nicht-interaktiven Betrieb (umgeleitete Standardeingabe) kann
   sie diese Frage nicht lesen und schreibt
   `Failed to read input in non-interactive mode.`; die Liste davor ist
   vollständig, der Exit-Code bleibt 0. Beide Rückfragezeilen erscheinen
   nicht im Log; stattdessen steht dort einmal der Hinweis, dass die CLI im
   nicht-interaktiven Betrieb nicht nachfragen kann.
3. Bei installierbaren Updates `store updates --apply` ausführen (maximal
   **120 Sekunden plus 180 Sekunden je installierbarem Update**). Die
   Installation übernimmt `--apply`; zusätzlich wird eine `y`-Zeile
   geschrieben, damit ältere CLI-Versionen, die noch nachfragen, ebenfalls
   installieren. Danach wird die Standardeingabe geschlossen.
4. `store updates` zur Nachkontrolle (maximal 30 Sekunden) und erneuter
   Appx-Versionsvergleich. Die Installation läuft nach `--apply` asynchron
   weiter; die Nachkontrolle pollt deshalb bis zu fünf Minuten (Vorgabe
   `CompletionTimeoutSeconds`, 15 Sekunden Abstand) und bewertet erst
   danach. Aktualisiert sich der Microsoft Store selbst, beendet der
   Store-Neustart die CLI mit `0xC000013A`; die Nachkontrolle wird in
   diesem Fall nach 10 Sekunden wiederholt (bis zu drei Versuche).
   Der äußere Watchdog beginnt mit vier Minuten und
   wird nach der Suche um drei Minuten je installierbarem Update erweitert.
   Die Nachkontrolle ist ein weiterer Aufruf derselben Liste; bleibt ein
   veraltetes Angebot im Cache, wiederholt sich dessen Tabelle deshalb.
   Die Store-fremde Suche wiederholt `0xC000013A` ebenfalls bis zu dreimal.

Die Kopfzeile „Updates available (N found)" zählt auch externe Anwendungen
mit (etwa winget-Apps wie KeePassXC); die Store-CLI installiert erkennbar
nur den Store-managed-Anteil („Store-managed update(s) available“), dessen
Anzahl im Installationshinweis mitgeliefert wird. Unbekannte Formatabweichungen, fehlende
oder widersprüchliche Angaben brechen vor der Installation ab. Das Budget
wird aus der installierbaren Anzahl berechnet, nicht durch wiederholte
Lebenszeichen verlängert. Beispiel: Bei drei installierbaren Updates
erhält der Installationsprozess 11 Minuten, der gesamte
Benutzerkontext-Kindprozess einschließlich Zusammenfassung 13 Minuten. Die
Budgetgrenzen gelten weiterhin endlich.

Ist kein Update installierbar (nur „External application updates“),
wird nichts installiert, die Liste mit Warnung des Schritts 19 gemeldet und der
Schritt als `uebersprungen` abgeschlossen.

Wurde eine Installation angestoßen, aber kein Appx-Versionsanstieg nachgewiesen,
schließt der Schritt als `erledigt` mit Warnung 11905 ab; die Warnung nennt die
manuell zu prüfenden Apps. Ohne verfügbare Updates endet der Schritt wie
Windows Update als `erledigt` (Grundzeile mit explizit null Aktualisierungen).
`uebersprungen` bleibt den Fällen vorbehalten, in denen nichts installiert
werden kann (nur externe Anwendungen, Store-CLI fehlt).

Der Hauptschritt heißt in TUI und Konsole weiterhin `Microsoft Store Updates`.
Der innere Update-Lauf protokolliert im Tageslog und EventLog als
`Store-Aktualisierung`; seine Unterpunkte sind `Store-Suche`,
`Store-Installation` und `Store-Nachkontrolle`. Damit sind die äußere
Konsolendauer (inklusive Store-fremder Anwendungen) und der innere
Store-Schritt eindeutig unterscheidbar.

#### Unteroption: Store-fremde Anwendungen selbst aktualisieren

das TUI bietet unter dem Schritt „Microsoft Store Updates“ die Unteroption
„Store-fremde Apps (z. B. KeePassXC) selbst aktualisieren“ an (Standard: aus).
Sie ist nur aktivierbar, wenn der Store-Schritt aktiviert ist, und wird
gemeinsam mit ihm in der Konfiguration gespeichert (`storeExternalUpdates`).

Ablauf (zweigeteilt, ohne zusätzliche UAC-Abfrage während des Laufs):

1. Im Benutzerkontext: `Get-StoreExternalApplicationPlan` führt `store updates`
   aus, wertet den Abschnitt „External application updates“ aus und speichert
   nur die Anwendungsnamen als Plan. Installiert wird hier nichts.
2. Im bereits erhöhten Hauptprozess: `Update-StoreExternalApplication` liest den
   Plan. Läuft der Prozess nicht erhöht, wird mit Warnung des Schritts 16 übersprungen.
3. Nur bekannte Anwendungen werden aktualisiert. Die Zuordnung steht im
   Modul (aktuell `KeePassXC` → winget-Paket `KeePassXCTeam.KeePassXC`,
   Quelle `winget`, nicht `msstore`). Unbekannte Anwendungen bleiben unverändert
   und werden mit Warnung des Schritts 19 gemeldet.
4. Der Installationsort wird aus der Uninstall-Registrierung gelesen. Das
   Update läuft nur, wenn er genau einmal vorkommt und unterhalb von
   `Program Files` bzw. `Program Files (x86)` liegt. Andere Orte (etwa
   Benutzerverzeichnisse) werden übersprungen, damit der Installationsort nicht
   verändert wird.
5. `winget upgrade --id … --exact --source winget --silent` läuft im
   erhöhten Hauptprozess. Exit-Code `-1978335189` bedeutet „kein neueres
   Paket“ und wird ohne Warnung behandelt.
6. Nach dem Update werden Version und Installationsort erneut geprüft. Eine
   Änderung des Installationsorts oder eine ausbleibende Versionsänderung wird
   mit Warnung des Schritts 19 gemeldet.

Die Zusammenfassung wird erst nach diesem Schritt geschrieben, damit die
Ausgaben der Store-fremden Anwendungen davor im Log stehen. Fehler in diesem
Ablauf verändern den Exit-Code des Store-Schritts nicht; sie werden als
Warnung des Schritts 19 protokolliert. Die Store-Suche im Benutzerkontext erhält dafür
zwei Minuten zusätzlich zum Watchdog.

Ausgabe und native Exit-Codes werden für jede Phase protokolliert.
**Kein Update gefunden** ergibt `erledigt` mit Grundzeile und explizit null
Aktualisierungen. **Nichtnull-Exit-Codes, Zeitüberschreitungen, weiterhin
installierbare Updates oder eine nicht eindeutige Nachkontrolle** ergeben
Fehlerereignis des Schritts 19; der Schritt- und Gesamtcode ist **19**.
Ausnahme: Listet die Nachkontrolle ausschließlich Angebote, deren Version
gleich oder älter als die installierte Appx-Version ist (Stale-Cache der
Store-CLI, z. B. Angebot 7.6.9.0 bei installiertem 7.7.0.0), gilt das nicht
als Fehler, sondern wird mit Warnung des Schritts 19 protokolliert. Da die Store-CLI
nur den lokalisierten Anzeigenamen nennt (`AVC Encoder-Videoerweiterung`) und
`Get-AppxPackage` den Paketnamen (`Microsoft.AVCEncoderVideoExtension`), ordnet
`Test-StoreUpdateOfferStale` zusätzlich über zusammenhängende Wortfolgen ab zwei
Wörtern zu (längste zuerst). Eine Wortfolge zählt nur bei genau einem Treffer;
beim vollständigen Namen werden alle Varianten gemeinsam geprüft (etwa
`Windows Terminal` neben `Windows Terminal Preview`). Bleibt die Zuordnung
mehrdeutig, gilt das Angebot konservativ als echt. Beispiel: `AVC Encoder`
passt auf `Microsoft.AVCEncoderVideoExtension` – Angebot 1.1.47.0, installiert
1.1.57.0, also Warnung statt Exit-Code 19.
Nachgewiesene Appx-Versionsanstiege werden mit Paketname und alter/neuer
Version geloggt. Hinweis: Im „Updates available“-Kopf verbleiben nach der
Installation externe Anwendungen (die die CLI nicht installieren kann);
das wird mit Warnung des Schritts 19 gemeldet und als `erledigt` abgeschlossen.
Diese Anwendungen müssen manuell aktualisiert werden.

**Einschränkung der Store-CLI:** Vor der Suche wird der geplante Task
`\Microsoft\Windows\InstallService\ScanForUpdatesAsUser` best-effort
angestoßen, damit die CLI nicht auf einem veralteten Cache arbeitet. Dennoch
deckt `store.exe` als Preview nicht alle Update-Typen ab, die das vollständige
Microsoft-Store-GUI verwaltet. Beispiele, die die CLI typischerweise nicht
anzeigt oder erst nach einem GUI-Scan erkennt: Systemkomponenten wie die
WebP-Bilderweiterung, manche Inbox-Apps (z. B. Windows-Editor) sowie
Desktop-Bridge-Apps wie WinSCP. Für diese Lücken bleibt das Store-GUI die
autoritative Quelle; gegebenenfalls müssen sie dort manuell aktualisiert
werden.

Die Store-CLI ist derzeit Preview. Nicht erkannte/anders lokalisierte
Antworten sind kein Aktualitätsnachweis. Bei erfolgreichem Aufruf ohne
nachweisbaren Appx-Versionsanstieg wird mit Warnung des Schritts 16 übersprungen,
statt eine Installation zu behaupten (etwa bei Win32-Apps oder asynchronen
Installationen). Gleichzeitige automatische Updates können ebenfalls einen
Versionsanstieg verursachen: der Vergleich beweist die Änderung, nicht den
alleinigen Auslöser. Andere Benutzerkonten werden nicht geprüft; auch die
Store-CLI garantiert keine lückenlose Abdeckung jeder App-Art.

### AV- und Spyware-Definitionen (Defender und Spybot)

Der Schritt #15 fasst Defender und Spybot zusammen. Die Definitionsupdates
(Defender-Signaturen und Spybot-Signatur/Programm) hängen am Hauptpunkt; der
Defender-Schnellscan und der Spybot-Systemscan sind an die Unteroption
"Systemscan durchführen" gekoppelt. `Invoke-DefenderMaintenance` aktualisiert
die Signaturen und startet danach den Schnellscan. Läuft zu diesem Zeitpunkt
bereits eine Defender-Überprüfung (typisch der geplante Schnellscan oder eine
Vollprüfung), wird sie nicht doppelt gestartet: Bei einer laufenden
**Schnellprüfung** wartet der Schritt standardmäßig bis zu 4 Minuten
(`-ExistingScanWaitMinutes`, 0 schaltet das Warten ab), bis sie abgeschlossen
ist, und übernimmt das Ergebnis; bei einer laufenden **Vollprüfung** gilt der
Schnellscan als abgedeckt und wird mit Warnung (EventID 11505) übersprungen.
Läuft die vorhandene Prüfung auch nach der Wartefrist noch, gilt der
Schnellscan als übersprungen (Warnung des Schritts 15), der Schritt scheitert
nicht. Das verhindert den Fehler "Auf dem Gerät wird bereits eine Überprüfung
ausgeführt" (EventID 11506/11503), wenn der tägliche Defender-Scan zeitgleich
startet. Die laufende Überprüfung erkennt WinMaintenance primär über das
Defender-Ereignisprotokoll (`Microsoft-Windows-Windows Defender/Operational`:
1000 Start, 1001 abgeschlossen, 1002 abgebrochen, 1005 nach Fehler beendet;
Zuordnung über die Scan-ID, `Scan Parameters Index` 2 = Vollprüfung;
`Get-DefenderRunningScanFromEventLog`). `Get-MpComputerStatus` meldet während
eines laufenden Scans noch die Zeiten des zuletzt abgeschlossenen Scans und
dient nur als Rückfall, wenn das Ereignisprotokoll nicht lesbar ist.

### VirtualBox und Extension Pack (Detailoption unter Linux-Systeme aktualisieren)

VirtualBox-Update ist eine Detailoption unter **Linux-Systeme aktualisieren**
(#13) und benötigt Admin-Rechte.

`Update-VirtualBox` liest die installierte Version aus der Registrierung
(`HKLM:\SOFTWARE\Oracle\VirtualBox`), vergleicht sie mit der aktuellen Version
von der Oracle-Distribution (`https://download.virtualbox.org/virtualbox/LATEST.TXT`)
und aktualisiert die Basisinstallation bei Bedarf über
`winget upgrade --id Oracle.VirtualBox`.

Danach wird das Extension Pack auf dieselbe Version gebracht: Download der
passenden `.vbox-extpack`, Prüfung der SHA256-Summe gegen die `SHA256SUMS`
derselben Version und Installation über `VBoxManage extpack install --replace`.
Die PUEL-Lizenz wird automatisch akzeptiert, indem der von VBoxManage
ausgegebene SHA256-Digest im zweiten Aufruf übergeben wird; eine
Lizenzprüfsumme ist damit nicht im Code hinterlegt.

Wird der Standard-Dateiname `Oracle_VM_VirtualBox_Extension_Pack-<Version>.vbox-extpack`
nicht ausgeliefert (HTTP 404, obwohl die Datei in der Verzeichnisliste steht),
liest der Schritt die Verzeichnisliste derselben Version und weicht auf den dort
genannten Namen mit Build-Nummer aus, zum Beispiel
`Oracle_VirtualBox_Extension_Pack-7.2.22-175245.vbox-extpack`. Erst wenn auch
dieser Download scheitert, gilt das Extension Pack als übersprungen.

Sonderfälle:

- **Laufende virtuelle Maschinen:** Der Schritt wird mit Warnung (Warnung des
  Schritts 13) übersprungen; ein Update der Basisinstallation während des Betriebs ist nicht
  möglich.
- **Dienst `VBoxSDS` deaktiviert:** Der Schritt stellt den Dienst auf
  „Manuell“, startet ihn und stellt ihn am Ende wieder auf „Deaktiviert“
  zurück. VBoxManage erhält nach dem Start bis zu drei Versuche mit zwei
  Sekunden Pause, weil der Dienst unmittelbar nach dem Start vereinzelt noch
  nicht antwortet. Bleibt es dennoch wirkungslos, steht die Originalausgabe
  von VBoxManage samt Exit-Code im Log; das Extension Pack wird mit Warnung
  (Warnung des Schritts 13) übersprungen.
- **Dienst lief bereits:** bleibt unangetastet, er wird also nicht gestoppt.
- **Keine laufende Maschine:** `VBoxManage list runningvms` liefert eine leere
  Liste; der Schritt gilt als geprüft und aktualisiert weiter. Ein leeres
  Ergebnis wird nicht mehr mit „antwortet nicht“ verwechselt.
- **Download nicht möglich oder Prüfsumme falsch:** kein Abbruch des Laufs,
  sondern Warnung des Schritts 13 mit Klartextgrund im Log.
- **Neustartbedarf** (MSI-Exit-Code 3010/1641) wird im Log vermerkt.

Mit `-SkipExtensionPack` lässt sich nur die Basisinstallation aktualisieren.
Fehler protokolliert der Schritt mit der Fehler-EventID des Schritts 13.

### Spybot-Update

`Update-Spybot` ist der Aktualisierungsschritt für Spybot – Search & Destroy 2.
Die Hauptaufgabe ist das Signatur- und Programmupdate über
`SDUpdateCmd.exe /silent /taskbarhide`. Die Installation wird über die
Deinstallationseinträge (`Spybot - Search & Destroy`) bzw. die
Standardverzeichnisse erkannt.

Der System-Scan ist in den Detaileinstellungen von #15 als "Spybot-Systemscan"
(Standard aus) eine eigene Option und an die Haupt-Unteroption "Systemscan
durchführen" gekoppelt; das Definitionen-/Programmupdate hängt am Hauptpunkt
(Standard an). Wird der Spybot-Systemscan eingeschaltet, aktiviert die TUI das
Update als Vorschlag mit; danach lassen sich beide unabhängig schalten. Sind
alle Definitions- und Scanoptionen abgewählt, wird der Schritt mit Begründung
übersprungen. Ohne System-Scan lautet die Abschlusszeile:

`Spybot: Signaturen aktualisiert, kein System-Scan (Unteroption aus).`

Das Zeitlimit des Schritts steht im TUI und bleibt mit Cursor ←/→ frei
editierbar. Vorgabe sind **11 Minuten** für die Definitionsupdates; die
Unteroption "Systemscan durchführen" erhöht es automatisch um **35 Minuten** auf
46 und nimmt den Aufschlag beim Abwählen wieder zurück (Untergrenze: der
Standardwert von 11 Minuten). Wird der Hauptpunkt AV- und Spyware-Definitionen
abgewählt, entfällt der Aufschlag ebenfalls automatisch.

Mit `-Scan` (bzw. aktivierter Unteroption) laufen Scan und Bereinigung in
einem Aufruf:

| Phase | Aufruf |
|-------|--------|
| Scan und Bereinigung | `SDScan.exe /scan /autoclean /silent /taskbarhide /autoclose` |

`/autoclean` bedeutet in der Schalterliste von `SDScan.exe` „initiates
automatic removal of results after scan“: Der Scanner löst die Funde selbst und
legt danach die Bereinigungsdatei `Cleaning\<Zeitstempel>.xml` ab.

`SDCleaner.exe` kennt **keinen Dateiparameter**. Seine Schalterliste nennt nur
`autoclean` („cleans problems from last scan“), `autoclose`, `SDFiles` und
`forcereclean`. Messungen auf dem Referenzsystem:

| Aufruf | Ergebnis |
|--------|----------|
| `SDUpdateCmd.exe /silent /taskbarhide` | 23 s, Signaturupdate erfolgreich |
| `SDScan.exe /scan /autoclean /silent /taskbarhide /autoclose` (**eigene Konsole**) | 15:03 min Scan, „7 items found“; **7 bereinigt**, 7 Quarantäne-ZIPs, neue `Cleaning\261114-114941.xml` + `*.cleaning.log` |
| derselbe Aufruf mit **umgeleiteter Standardausgabe** | blieb über 30 Minuten ohne Datei hängen |
| `SDScan.exe /scan /silent /taskbarhide /autoclose` (ohne `/autoclean`) | 12:40–15:21 min, 7 Funde, nur Textbericht, keine Bereinigung |
| `SDCleaner.exe "<cleaningInstructions.xml>" /autoclean /silent /taskbarhide /autoclose` | 2 s, Exit-Code 0, keine neue Bereinigungsdatei, keine Quarantäne (zweimal geprüft) |
| `SDCleaner.exe /autoclean` (ohne Datei) | 0,7 s, Exit-Code 0, keine neue Bereinigungsdatei |
| `SDScanCmd.exe /silent /taskbarhide /fixall` | nach 78 Minuten abgebrochen: kein Ergebnis, kein Report, keine Datei-E/A trotz voller CPU-Last |

Der Scan läuft daher mit `-DirectOutput` (eigenes, verstecktes Fenster).
Auf der Referenzversion 2.9.85.200 stürzt `SDScan.exe` **nach** dem Bereinigen in
`BrowsAlyzer3Lib.dll` ab (Zugriffsverletzung `0xc0000005`, Delphi-Dialog
„Runtime error 203“). Die Bereinigung ist zu diesem Zeitpunkt bereits
geschrieben, der Exit-Code lautet trotzdem 0. Das ist ein Fehler von Spybot; der
Schritt wertet ihn nicht als Fehlschlag, solange die neue Bereinigungsdatei
vorliegt (Warnung des Schritts 18 nur bei abweichendem Exit-Code).

`SDScanCmd.exe` und die Auftragsdatei `cleaningInstructions.xml` werden deshalb
nicht mehr verwendet; `Get-SpybotInstallation` verlangt nur noch
`SDUpdateCmd.exe` und `SDScan.exe`.

`Invoke-ExternalCommandWithTimeout` setzt Argumente vor dem Start einzeln in
Anführungszeichen (`ConvertTo-ProcessArgumentString`); damit kommen Pfade mit
Leerzeichen als ein Argument an.

Die Bereinigung wird **nicht** am Exit-Code festgemacht: `SDScan.exe` meldet
auch dann 0, wenn nichts gelöst wurde. Beleg ist allein eine neue
Bereinigungsdatei aus diesem Lauf. Fehlt sie bei vorhandenen Funden, schreibt
der Schritt „Bereinigung ohne Wirkung“ ins Log und eine Warnung (Warnung des
Schritts 18);
in der Abschlusszeile steht dann `Bereinigung ohne Wirkung` statt
`Bereinigung ausgeführt`. Ohne Funde lautet der Zusatz `keine Funde zu lösen`.

Funde stehen einzeln im Log: Spybot legt nach Scan und Bereinigung eine
Bereinigungsdatei unter `ProgramData\Spybot - Search & Destroy\Cleaning` ab;
`Get-SpybotScanReport` liest sie, `Write-SpybotScanReport` schreibt die Funde
ins Log. Gezählt werden alle Punkte der Datei; Spybot setzt `found` auch dann auf
0, wenn ein Punkt beim Lösen schon weg war (etwa eine bereits gelöschte
Protokolldatei) – gelöst wurde er trotzdem. Spybots Prüfvermerk `ftStatus`
(„Fehler bei Überprüfung!“) ist kein Fund und wird nicht mitgezählt:

```
Funde: 7 (bereinigt 7, Fehler 0) - Quelle: Cleaning\261113-1010.xml
  - 7-Zip: Folder history (Registrierungswert, bereinigt)
  - Log: setupact.log (Datei, bereinigt)
  ... und 5 weitere Funde
```

Ein wiederkehrender Befund sind die beiden Einträge `Windows: Installation
Sources` unter `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Setup`
(32- und 64-Bit-View). Spybot leert dort den Inhalt, statt den Wert zu löschen;
die leeren Zeichenketten bleiben bestehen und werden deshalb in jedem Lauf
erneut gefunden und als „bereinigt“ gemeldet (Messungen am 14. und 15.11.2026).
Das ist kein Fehler und erfordert keine Aktion. Die Zahl „bereinigt“ kann
dadurch außerdem Punkte enthalten, die beim Lösen bereits weg waren
(`found="0"`); die Einzelzeilen nennen diesen Fall mit „beim Lösen nicht mehr
vorhanden“.

Die Zusammenfassung nennt Fundzahl, Bereinigungsstatus und Scandauer, zum
Beispiel `Spybot: Signaturen aktualisiert, Scan: 7 Funde, 7 bereinigt
(Bereinigung ausgeführt, Dauer 00:12:40).` Fehlt die Bereinigungsdatei, weicht
der Schritt auf den Textbericht `Logs\Checks.*.txt` aus; dort stehen die Funde
als „nicht bereinigt“ und die Abschlusszeile meldet „Bereinigung ohne Wirkung“.

Ein fehlgeschlagenes Signaturupdate ist kein Abbruchgrund: der Scan läuft mit
den vorhandenen Signaturen weiter, die Abschlusszeile weist das Update jedoch
als fehlgeschlagen aus (Warnung des Schritts 18). Ein Scan-Exit-Code außerhalb von
0/2/4/6 (Spybot-Codes für Funde) oder ein Watchdog-Abbruch lässt den Schritt
scheitern (Fehler des Schritts 18). Fehlt Spybot,
wird der Schritt mit der Warnung des Schritts 18 übersprungen. Mit `-SkipSignatureUpdate` entfällt das
Update; `-ScanTimeoutMinutes` (Standard 30) begrenzt den Scan samt
Bereinigung.

#### Immunisierung (bewusst nicht automatisiert)

Spybot kann Browser und Systemkomponenten immunisieren. `Update-Spybot` führt
das nicht aus: Die Kommandozeilen-Immunisierung ist in der freien Edition
lizenzgesperrt. Getestet am 14.11.2026 mit `SDImmunizeCmd.exe /immunize
/silent /taskbarhide` und `SDImmunize.exe /immunize /silent /autoclose` (dem
Aufruf aus Spybots eigener Aufgabe „Refresh immunization“); beide öffnen einen
modalen Dialog „Lizenz benötigt“ (Professional, Corporate, Technician, OEM
Anti-Spyware). Ein unbeaufsichtigter Lauf bliebe daran hängen, deshalb bleibt
der Schritt bei Update, Scan und Bereinigung. In der freien Edition ist die
Immunisierung manuell über die Spybot-Oberfläche möglich; mit einer Lizenz
ließe sich der Aufruf später ergänzen.

### Ubuntu-Update über WSL (Teil von Linux-Systeme aktualisieren)

`Update-WslDistribution` prüft, ob `wsl.exe` vorhanden ist und die
Standarddistribution (bzw. `-Distribution <Name>`) `apt-get` bereitstellt.
Andernfalls wird der Schritt mit Warnung (Warnung des Schritts 14) übersprungen. Die
WSL-Sitzung selbst läuft im Benutzerkontext; nur die Update-Befehle werden per
`sudo` ausgeführt:

```bash
apt-get update
apt-get -y dist-upgrade
apt-get -y autoremove
apt-get -y autoclean
```

**sudo-Passwort:** Es liegt DPAPI-verschlüsselt (an Benutzer und Rechner
gebunden) in der gemeinsamen Secrets-Datei `WinMaintenance.secrets` unter dem
Schlüssel `wsl`, immer neben der `WinMaintenance.json`: bei einem Repo-Lauf
unter `Scripts\WinMaintenance.secrets`, bei einem Bundle-Lauf unter
`Deploy\WinMaintenance.secrets`. Datei und Staging-Ordner sind per
`.gitignore` ausgeschlossen und werden nicht ins Deploy-Bundle oder die ZIP
aufgenommen; die Datei erhält eine auf den aktuellen Benutzer beschränkte ACL
und wird über einen gesperrten Staging-Ordner atomar geschrieben. Die Kopfzeile
nennt Version und Zeitpunkt der Erstellung sowie der letzten Änderung, jede
weitere Zeile einen Eintrag `schlüssel=<DPAPI-Hex>`. Weicht das gespeicherte
Passwort ab oder fehlt
der Eintrag, fragt `Confirm-WslSudoCredential` einmalig nach, prüft die Eingabe
und aktualisiert die Datei; andere Schlüssel bleiben erhalten. Eine fehlende
Datei ist unkritisch, Altbestände unter `.secrets/` werden weder migriert noch
als Rückfall gelesen. Die erste Abfrage erfolgt direkt nach der Erhöhung, also in
derselben UAC-Phase. Liegt ein gespeichertes Passwort vor, prüft
`Test-WslAptAndSudoPassword` apt-Verfügbarkeit und Passwort in einem einzigen
WSL-Aufruf; die apt-Fähigkeit wird je Distribution im Prozess gecacht. Das
Passwort wird ausschließlich über die Standardeingabe an `sudo` übergeben und
erscheint niemals im Log – die Unix-Ausgabe des Updates dagegen schon.

Im TUI läuft der Countdown unabhängig vom Passwortstatus. Fehlt das Passwort
nach der Abfrage, bleibt der WSL-Teil von „Linux-Systeme aktualisieren“ zunächst
aus; erst das Aktivieren im TUI löst eine erneute Abfrage aus, und nur bei
Erfolg bleibt er an. Nach dem TUI fragt `Update-WslDistribution -NoPasswordPrompt`
nicht mehr nach. Meldet `Confirm-WslSudoCredential` „WSL nicht verfügbar“ oder
„kein apt“, erfolgt keine Passwortprüfung und keine Abfrage; der WSL-Teil ist
gesperrt, und vor dem TUI erscheint „WSL mit einem apt-gesteuerten Unix ist nicht
verfügbar.“

### Remote Linux aktualisieren (Teil von Linux-Systeme aktualisieren)

Der Remote-Teil von Schritt 13 (`Linux-Systeme aktualisieren`,
`Update-RemoteLinuxSystem`) aktualisiert die in
`Get-RemoteLinuxDeviceDefinition` hinterlegten Geräte über ihre SSH-Aliase. Die
SSH-Verbindung nutzt `ssh.exe` ausschließlich per Key (`BatchMode=yes`,
`ConnectTimeout=8`, `StrictHostKeyChecking=accept-new`). Nicht erreichbare
Geräte und eine belegte Paketverwaltung werden mit Warnung übersprungen; die
übrigen Geräte laufen weiter. Fehler bei Installation, Header-Prüfung oder
`apt-get` führen zum Scheitern des Schritts (Exit-Code 15).

Je Gerät läuft folgendes Remote-Bash-Skript als root (Teil des Schritts 13, EventID-Block 113xx).
sudo-Passwort wird `sudo -k -S -p "" bash -s` verwendet; sudo liest die
Passwortzeile aus der Standardeingabe und bash führt den Rest als Skript aus.
Bei NOPASSWD wird `sudo -n bash -s` genutzt. Passwort und Skript werden nie in
die Kommandozeile geschrieben:

```bash
apt-get update
# Linux-Header fuer den laufenden Kernel und Metapaket fuer kuenftige Kernel
apt-get install -y "linux-headers-${KVER}" "$META_PKG"   # nur falls noetig
# Verifikation von Paketstatus und /lib/modules/${KVER}/build/Makefile
apt-get purge -y <alte linux-headers-*/linux-kbuild-*>
apt-get -y full-upgrade
apt-get -y autoremove
apt-get -y autoclean
```

- **Header-Pflege:** Sind `linux-headers-$(uname -r)` bereits installiert und
  `/lib/modules/$(uname -r)/build/Makefile` vorhanden, werden die Header nicht
  erneut installiert; nur ein fehlendes Metapaket wird ergänzt. Das Metapaket
  wird aus der Kernel-Kennung abgeleitet
  (`...+rpt-rpi-v8` → `linux-headers-rpi-v8`, `...+rpt-rpi-2712` →
  `linux-headers-rpi-2712`, `...+rpt-rpi-v7` → `linux-headers-rpi-v7`), auf
  generischem Debian als `linux-headers-<dpkg-Architektur>`. Erst nach
  erfolgreicher Prüfung werden installierte Header-/Kbuild-Pakete mit einer
  älteren Paketversion als der laufende Kernel entfernt; Metapakete bleiben
  unberührt. Anschließend prüft das Skript erneut den build-Symlink.
- **Zeitlimit:** Der Schritt hat standardmäßig 20 Minuten Watchdog (im TUI
  änderbar); zusätzlich begrenzt ein internes SSH-Zeitlimit jeden Geräte-Lauf.
- **Neustart:** Ein neuerer Kernel (`linux-image-*` mit höherer Paketversion)
  oder `/var/run/reboot-required` setzt `Neustart erforderlich: ja`. Die
  Detailoption `remoteLinuxReboot` („Neustart bei Bedarf ausführen“, Standard
  aus) löst dann `systemctl reboot` verzögert aus und wartet bis zu 180 s über
  die Boot-ID auf die Rückkehr. Die zusätzliche Unteroption
  `remoteLinuxRebootForce` („Neustart Remote-Geräte“, Standard aus, auf dem
  Hauptbild und in den Detaileinstellungen schaltbar) startet jedes in den
  Detaileinstellungen ausgewählte Gerät nach erfolgreicher Aktualisierung
  unabhängig vom Neustartbedarf neu (`-ForceReboot`). Sind beide Optionen aktiv,
  erfolgt trotzdem nur ein Neustart je Gerät. Ohne aktive Neustart-Option wird
  ein Bedarf nur protokolliert (EventID 11304).
- **sudo-Zugang:** Zuerst wird ein vorhandenes DPAPI-gespeichertes Passwort
  geprüft; nur wenn es fehlt oder ungültig ist, wird NOPASSWD automatisch
  erkannt. Das Passwort liegt als gerätespezifischer Eintrag
  (`remote-linux-rpi3` bzw. `remote-linux-rpi5`) in der gemeinsamen
  Secrets-Datei `WinMaintenance.secrets` neben `WinMaintenance.json` (Repo unter
  `Scripts\WinMaintenance.secrets`, Bundle unter `Deploy\WinMaintenance.secrets`);
  die ACL ist auf den aktuellen Benutzer beschränkt. Es wird
  nie protokolliert und erscheint nicht in der Kommandozeile. Der Neustartpfad
  wurde real mit `systemctl reboot` und Boot-ID-Bestätigung geprüft.
- **Log:** Je Gerät stehen Systemkontext (Hostname, OS, Kernel, Architektur,
  Uptime, Temperatur, Speicher), Header-Status, apt-Ausgabe, verbleibende
  Header-/Kbuild-Pakete, Status nach der Aktualisierung, Boot-ID und
  Neustartbedarf im Tageslog. Die Geräte-Unterpunkte erscheinen im zweiten
  Fortschrittsbalken.
- **Debug am Laufende:** Nach der Zusammenfassung und vor einer eventuellen
  Shutdown-/Neustart-Anforderung prüft `Test-RemoteLinuxReachability` alle
  bekannten Remote-Linux-Geräte noch einmal per SSH im BatchMode (ohne sudo und
  ohne Passwortabfrage). Je Gerät werden Erreichbarkeit, SSH-Meldung,
  Boot-ID, Uptime, Kernel, Systemzustand, Temperatur, Throttling,
  fehlgeschlagene Einheiten und die letzten Journal-Fehlerzeilen bestmöglich
  protokolliert. Ein Gerät, das zu diesem Zeitpunkt nicht erreichbar ist, ist
  **kein Fehler** und ändert den Exit-Code nicht (z. B. ausgeschaltet); die
  Zeile erscheint gelb im Tageslog und als Info-Ereignis 2020 im EventLog.
  Die Prüfung entfällt bei `-SkipRemoteLinuxUpdate`, im Testkontext
  (`WINMAINTENANCE_TEST_NO_REMOTE=1`) und ohne `ssh.exe`.

### Rechtekontexte

- `Update-ChocolateyPackage`: Läuft der Aufrufer nicht erhöht, wird `choco` über
  `Start-Process -Verb RunAs` in einem erhöhten Prozess gestartet
  (UAC-Bestätigung erforderlich).
- `Update-CondaPackage`: Aktualisiert zuerst `conda` selbst und danach alle
  registrierten Environments außer `base` (mit `-SkipEnvironments` nur `conda`
  selbst). Läuft der Aufrufer erhöht, wird der
  gesamte Ablauf über eine temporäre geplante Aufgabe im Benutzerkontext
  ausgeführt. Die Aufgabe wird nach dem Lauf entfernt; Voraussetzung ist der
  laufende Task-Scheduler-Dienst. Der Installationsort wird über `CONDA_EXE`,
  `_CONDA_ROOT`, den `PATH` und bekannte Anaconda-/Miniconda-Orte ermittelt;
  abweichend kann `-CondaRoot` angegeben werden.
- `Update-StoreApplication` und `Stop-WindowsMaintenance`: laufen im
  Benutzerkontext. Das Skript führt Schritt 16 (Store), Schritt 18 (Benutzereigene Skripte) und Schritt 19 (Zusammenfassung) in einem
  de-elevierten Kindprozess aus. Beide schreiben direkt in die Tageslogdatei.
- Der Benutzerkontext-Kindprozess startet über `conhost.exe --headless` (ab
  Windows 10 Version 1809). `powershell.exe -WindowStyle Hidden` allein genügt
  nicht, wenn Windows Terminal das Standardterminal ist: Windows zeigt dann ein
  leeres Terminalfenster im Vordergrund, solange der Kindprozess läuft
  (gemessen am 14.11.2026: 44 s während des Store-Schritts). Dieselbe Logik
  (`Get-HeadlessConsoleAction`) nutzt auch der erhöhte Kindprozess von
  `Invoke-ElevatedCommand`, `Clear-TempDirectory` und `Remove-Bloatware`
  (`Start-Process -Verb RunAs`); `conhost` gibt dessen Exit-Code nicht weiter,
  deshalb lesen die Aufrufer ihn aus der Markerdatei des Wrappers.

### Interne Hilfsfunktionen (`Private/`)

`Write-MaintenanceEvent` (EventLog), `Start-MaintenanceStep` /
`Complete-MaintenanceStep` (Zeitmessung + EventIDs des Schritts),
`Initialize-MaintenanceEventLog` (EventLog-Quelle),
`Write-MaintenanceLogSection` (Abschnittsüberschriften in der Logdatei),
`Write-MaintenanceProgress` (zwei Fortschrittsbalken: Gesamt und aktueller
Schritt), `Format-MaintenanceProgressStatus` (links-/rechtsbündige
Balkenbeschriftung), `Get-MaintenanceAbortStage` (liest die Abbruchstufe aus
der Signaldatei), `Stop-MaintenanceContextProcess` (beendet verwaiste
Benutzerkontext-Prozessbäume über die PID-Datei des Wrappers),
`New-MaintenanceLogPath` (freier Laufname `WinMaintenance_YYYY-MM-DD_HH-mm`,
bei Kollision mit Sekunde und Zähler),
`Get-MaintenanceProcessSnapshot` (Prozessaufnahme mit Eltern-PID und
Kommandozeile für die Diagnose),
`Remove-MaintenanceStackTrace` (entfernt PowerShell-Aufrufspuren aus dem
Logtext; die Rohausgabe bleibt im Diagnose-Paket),
`Get-DevCacheDefinition` (Liste der Cache-Bereinigungen für `Clear-DevCache`),
`Test-DevCachePrerequisite` (prüft z. B. das .NET SDK),
`Get-MaintenanceTempRoot`, `Initialize-MaintenanceTempRoot` und
`Remove-MaintenanceTempRoot` (temporäres Arbeitsverzeichnis
`temp_WinMaintenance` anlegen, an Kindprozesse weiterreichen und am Laufende
vollständig entfernen),
`Get-BloatwareOptionalFeatureState` (Feature-Zustand per CIM mit Cache),
`Get-TempDirectoryDefinition` (Liste der temporären Verzeichnisse für
`Clear-TempDirectory`), `Remove-TempDirectoryContent` (rekursives Löschen mit
Zählung der übersprungenen Einträge),
`Invoke-RecycleBinClear` (Papierkorb-Leerung mit Zeitlimit),
`Get-CliToolDefinition` (Liste der CLI-Aktualisierungen für `Update-CliTool`),
`Get-RequiredPesterVersion` (liest den Manifest-Pin),
`Remove-HigherPesterVersion` (entfernt höhere 6.x-Versionen),
`Test-MikTexSharedSetup` (Shared- oder Benutzerinstallation),
`Test-TransientNetworkError` (trennt Netzwerk- von Anwendungsfehlern),
`Get-WslDistribution` / `Test-WslAptDistribution` (WSL-Distribution und
apt-Eignung), `Get-MaintenanceSecret` / `Set-MaintenanceSecret` /
`ConvertFrom-MaintenanceSecretsText` / `ConvertTo-MaintenanceSecretsText` /
`Get-MaintenanceModuleVersion` (DPAPI-Secrets-Datei) sowie
`Test-WslSudoPassword` (Passwortprüfung), `Test-WslAptAndSudoPassword`
(apt- und Passwortprüfung in einem WSL-Aufruf) und
`Invoke-WslBashScript` (Bash-Skript in der WSL-Distribution ausführen),
`Get-DiskMediaType` (Zuordnung Volume -> physischer Datenträger),
`Resolve-CondaExecutable` (Conda-Installation finden) sowie
`Test-IsElevated` / `Test-IsUnelevated` und die Kontexthelfer
(`New-ContextCommandWrapper`, `Get-HeadlessConsoleAction`,
`Invoke-ElevatedCommand`, `Invoke-UnelevatedCommand`). Wrapper und Kindskript
werden dabei vor dem erhöhten Start zum Lesen geöffnet und bleiben bis zum
Prozessende gesperrt, damit sie zwischen Staging und Ausführung nicht ersetzt
werden können. Für VirtualBox, WSL und Spybot kommen
`Get-VirtualBoxInstallation`, `Get-VirtualBoxLatestVersion`,
`Get-VirtualBoxExtensionPack`, `Get-VirtualBoxRunningMachine` und
`Install-VirtualBoxExtensionPack` (VirtualBox) sowie `Get-SpybotInstallation`
(Spybot) hinzu. Alle EventIDs stehen in [`EVENTIDS.md`](EVENTIDS.md) und werden
durch `Tests\WinMaintenance.EventIds.Tests.ps1` geprüft.

Für die Teil-Exit-Codes und die Konsole kommen
`New-MaintenanceFailureException` (Bitmaske aus der Teilliste),
`New-MaintenanceContextFailureException` (Kindprozess-Fehler),
`Get-MaintenanceChildScriptText` (Kindskript mit Marker und Exit-Code),
`Format-MaintenanceChildCall` (Aufrufzeile aus Kommando und
Parameter-Hashtable, ohne manuelles Quoting),
`Get-MaintenanceFailureSummary` (Markerzeile auslesen) und
`Get-MaintenanceFailureMarker` hinzu. Dazu kommen `Get-RecycleBinState`
(Papierkorb über `SHQueryRecycleBin`), `Test-IsUserCancellationException`
(UAC-Abbruch in der Ausnahmekette) und `Test-SteamAppDeferred` (von Steam
zurückgestellte Updates). Die Diagnose-Abschnitte erzeugt
`New-MaintenanceDiagnosticSection` im Staging-Ordner
(`Get-MaintenanceDiagnosticStagingRoot`); `Complete-MaintenanceDiagnosticArchive`
fasst sie zu einer ZIP neben dem Tageslog zusammen und
`Import-MaintenanceLegacyDiagnosticArchive` übernimmt das alte Diagnoseverzeichnis.

## Systemdateien manuell reparieren (SFC + DISM)

Die SFC/DISM-Gruppe (Schritte 1–3) folgt dem manuellen Ablauf überein. Die
Reparatur in der richtigen Reihenfolge ausgeführt funktioniert wie folgt
(auf einer **erhöhten** Eingabeaufforderung):

1. **SFC ausführen** – SFC prüft und repariert geschützte Windows-Systemdateien.
   `sfc /scannow` – dauert 5–15 Minuten. Können Fehler nicht repariert werden,
   weiter mit DISM.
2. **Komponentenstore prüfen** – DISM erkennt tiefere Beschädigungen im WinSxS-
   Komponentenstore: `dism /online /cleanup-image /scanhealth` – dauert 1–3
   Minuten und meldet `No corruption`, `Repairable` oder `Not repairable`.
3. **Komponentenstore reparieren** – wichtigster Schritt; DISM repariert den
   WinSxS-Store, aus dem SFC seine Dateien bezieht:
   `dism /online /cleanup-image /restorehealth` – dauert 5–20 Minuten.
   Bei Fehler `0x800f081f` ist eine ISO als Quelle nötig
   (`/Source:D:\sources\install.wim`).
4. **SFC erneut ausführen** – nach DISM kann SFC nun Dateien reparieren, die
   vorher nicht reparierbar waren: `sfc /scannow`.
5. **Logs prüfen** bei verbleibenden Fehlern:
   - DISM-Log: `C:\Windows\Logs\DISM\dism.log`
   - SFC-Log: `C:\Windows\Logs\CBS\CBS.log`
   - Darin nach `Cannot repair member file` oder `0x800f081f` suchen.

Die Vollwartung bildet diesen Ablauf seit 0.47.1 so ab: **SFC ScanNow** ist
der Hauptschritt, **DISM RestoreHealth** eine standardmaessig deaktivierte
Unteroption. SFC und DISM sind unabhaengig waehlbar: Das Aktivieren von DISM
schaltet SFC automatisch mit ein, ein spaeteres manuelles Abwaehlen von SFC
laesst DISM jedoch aktiv. DISM prueft zuerst mit `ScanHealth` und ruft
`RestoreHealth` nur bei einem reparierbaren Store auf. Der zweite
SFC-Durchlauf hat keine eigene TUI-Option mehr und laeuft nur, wenn SFC und
DISM aktiv sind und mindestens einer von beiden tatsaechlich repariert hat;
sein Timeout entspricht immer dem ersten SFC-Lauf (Standard 6 Minuten). Die
Auswertung steht als `SFC-Ergebnis` bzw. `DISM-Ergebnis` im Tageslog. Die
SFC-Auswertung normalisiert geschützte Leerzeichen, weiche Trennzeichen,
unsichtbare Trenner und seit 0.48.2 auch UTF-16-NUL-Bytes. `sfc.exe` liefert
seine Ausgabe über die native Pipeline mit eingestreuten NUL-Zeichen; der
Logschreiber entfernt sie, die Auswertung erhielt sie bisher unverändert und
meldete deshalb trotz sauberer Meldung `Unknown` (Lauf 13.12.2026). Die
Erkennung funktioniert auch dann, wenn ein Zeilenumbruch mitten in
"Integritätsverletzungen" liegt.

Die **DISM WinSxS-Bereinigung** (`StartComponentCleanup`) ist ein
eigener, standardmaessig deaktivierter TUI-Schritt nach Bloatware mit 41-Minuten-Watchdog. Sie entfernt
abgeloeste Komponenten, macht installierte Updates gegebenenfalls nicht mehr
deinstallierbar und laeuft deshalb nur auf ausdrueckliche Auswahl. Bei aktivem
Windows-Servicing wird sie wie SFC/DISM gesperrt.

## Ideen & Backlog

Die Backlog-Sammlung `Reports/IDEAS.md` ist bewusst nicht Teil des Repositories
(der Ordner `Reports/` ist per `.gitignore` ausgeschlossen) und bleibt lokal
beim Maintainer. Jeder Eintrag
trägt dort einen Status (`Idee`, `Geplant`, `In Arbeit`, `Erledigt`,
`Verworfen`). Öffentliche Fehlerberichte und Wünsche gehören in den
Issue-Bereich.

## Entwicklung

```powershell
# Falls die Execution Policy AllSigned/Restricted ist, nur für diese Sitzung freischalten:
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force

# Tests (Pester-Version aus PrivateData.WinMaintenance.PesterVersion, derzeit 6.3.0;
# Installation: Install-Module Pester -RequiredVersion 6.3.0 -Scope CurrentUser)
Invoke-Pester -Path .\Tests

# Tests parallel über Pester Run.Parallel (Runspace je Testdatei, kürzere Wandzeit)
.\Tools\Invoke-TestsParallel.ps1

# Beide Engines gleichzeitig (PS 5.1 + PS 7, 6 Runspaces je Engine)
.\Tools\Invoke-TestsParallel.ps1 -Engine All

# Statische Analyse (einmalig: Install-Module PSScriptAnalyzer -Scope CurrentUser)
# Kalt (oder mit -NoCache) rund 30-35 s, mit Datei-Cache unter 1 s.
.\Tools\Invoke-Lint.ps1

# Lint-Cache ignorieren und alle Dateien neu analysieren
.\Tools\Invoke-Lint.ps1 -NoCache

# Zeitanalyse von Linting und Tests (beide Engines)
.\Tools\measure-performance.ps1
```

**Werkzeug-Caches:** PowerShell legt seinen `ModuleAnalysisCache` unter
`%LOCALAPPDATA%\Microsoft\Windows\PowerShell` ab (PowerShell 7:
`%LOCALAPPDATA%\Microsoft\PowerShell`). Fehlt `LOCALAPPDATA` oder ist der Wert
relativ, entsteht der Pfad im Arbeitsverzeichnis. Die Skripte unter `Tools\`
normalisieren `LOCALAPPDATA`, binden den Cache für Kindprozesse an den
Benutzerordner und entfernen Reste im Repository; die `.gitignore`-Regel bleibt
als Sicherheitsnetz.

Der Lint-Cache liegt unter `%LOCALAPPDATA%\WinMaintenance\LintCache` und wird
über Dateiinhalt, relativen Pfad, Einstellungen, PSScriptAnalyzer-Version und
PowerShell-Engine invalidiert. Die Einstellungsdatei wird einmal geladen und
als Hashtable verwendet; alle Cache-Fehltreffer laufen in einem
Pipeline-Aufruf und werden über `ScriptPath` den Dateien zugeordnet.
`-NoCache` erzwingt einen vollständigen Lauf. `Reports\` und `Deploy\` werden
nicht gelintet (lokale Auditartefakte bzw. generiertes Bundle). `WinMaintenance.psm1`
lädt alle Funktionen aus `Private\` und `Public\` gebündelt in einem Skriptblock
und behält je Datei die `$PSScriptRoot`-Pfade bei; bei einem Ladefehler fällt es
auf einzelne Dot-Source-Aufrufe zurück.

Neue Funktionen kommen als eigene Datei nach `WinMaintenance\Public\<Verb-Noun>.ps1`
und werden in `FunctionsToExport` im Manifest eingetragen.

**Release:** Ändert ein Push die `ModuleVersion`, wird anschließend automatisch
der Tag `v<Version>` gepusht. Er löst den Release-Workflow
(`.github/workflows/release.yml`) aus, der das Deploy-Bundle prüft und
`Deploy\WinMaintenance-<Version>.zip` als Release-Asset veröffentlicht. Reine
Dokumentations- oder Teständerungen ohne Versionsbump erzeugen kein Release.
Der Drift-Check (`Build\Build-Deploy.ps1 -Check`) vergleicht den Quell-Hash,
entpackt das eingebettete Modul und prüft dessen Payload-Hash, gleicht
`Deploy\SHA256SUMS.txt` gegen das Bundle ab und stellt sicher, dass die
ausgelieferte ZIP dasselbe Bundle enthält. Ein manipuliertes Bundle oder eine
abweichende ZIP lässt den Workflow scheitern.

**Encoding:** Alle `*.ps1`/`*.psm1`/`*.psd1` als UTF-8 **mit BOM** speichern. Windows
PowerShell 5.1 interpretiert BOM-lose UTF-8-Dateien als ANSI; Sonderzeichen wie `→`
führen dann zu Parse-Fehlern.

## Lizenz

Das Projekt steht unter einer Doppellizenz, ähnlich wie bei Rust-Projekten üblich:
**MIT OR Apache-2.0**. Nutzer können wählen, unter welcher der beiden
Lizenzen sie es verwenden.

- [LICENSE-MIT](LICENSE-MIT) – MIT-Lizenz, Copyright (c) 2026 Dr. Michael G. Erfurth
- [LICENSE-APACHE](LICENSE-APACHE) – Apache-Lizenz, Version 2.0

Die Lizenz gilt für den gesamten Inhalt des Repositories: Modul, Skripte,
Tests, Konfiguration und Dokumentation. Nicht dazu gehören fremde Werke, die
nur aufgerufen oder eingebunden werden (Pester, PSScriptAnalyzer, Chocolatey,
winget, conda und die übrigen Wartungswerkzeuge); sie bleiben unter ihren
eigenen Lizenzen.

Offizielle deutsche Übersetzungen gibt es für keine der beiden Lizenzen: Die
Apache Software Foundation lehnt Übersetzungen ausdrücklich als
rechtsverbindlich ab, und auch für die MIT-Lizenz existiert keine amtliche
Fassung. Maßgeblich ist deshalb allein der englische Text; die Lizenzdateien
bleiben einsprachig.

Wer Änderungen beiträgt, stellt sie – ohne ausdrückliche anderslautende
Erklärung – unter dieselbe Doppellizenz, ohne zusätzliche Bedingungen
(Abschnitt 5 der Apache-Lizenz 2.0).

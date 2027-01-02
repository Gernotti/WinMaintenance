# WinMaintenance – Versionshistorie

Stand: 2. Januar 2027 · Aktuelle Version: 0.76.0

Die Liste nennt die wesentlichen Änderungen in Kurzform ohne Anspruch auf absolute Vollständigkeit.


## 0.76.0 - 2027-01-02

### Vorabprüfungen bis zum TUI beschleunigt

- **Parallele Worker:** WSL- und Remote-Linux-Prüfung laufen in eigenen Runspaces, während der Hauptprozess das Modul importiert und die lokalen Checks ausführt. Die Worker laden nur die benötigten Moduldateien (kein voller Modulimport); interaktive Passwortabfragen bleiben im Hauptthread (`-NoPasswordPrompt` im Worker, Nachholen bei Bedarf).
- **Remote Linux:** `Test-RemoteLinuxSudoAccess -Detailed` erkennt Verbindungsfehler (Exit-Code 255, Startfehler, Zeitlimit) direkt beim sudo-Test; der separate `ssh … true`-Aufruf entfällt. RPi3 und RPi5 werden parallel geprüft.
- **WSL:** Mit gespeichertem Passwort prüft `Test-WslAptAndSudoPassword` apt-Verfügbarkeit und sudo-Passwort in einem WSL-Aufruf; die apt-Fähigkeit wird je Distribution im Prozess gecacht.
- **Servicing:** `Get-ServicingState` filtert die bekannten Prozessnamen per `Get-Process` vor; ohne Treffer entfällt die teure CIM-Abfrage.
- **MiKTeX:** `Test-MikTexSharedSetup` entscheidet zuerst anhand des Installationspfads (Benutzer- oder Shared-Standardort); `initexmf --report` läuft nur noch bei einem Pfad außerhalb der Standardorte.
- **Messung:** Mit der 0.75.2-Zeitmessung (`-Verbose`, `-SkipElevation -NoPasswordPrompt`, TUI nach dem ersten Bild mit Esc beendet, Median aus drei warmen Läufen) sank die Zeit bis zur TUI-Anzeige:
  - PS 5.1 Repo: 6,08 s → 3,57 s (−41 %)
  - PS 5.1 Deploy: 7,38 s → 4,20 s (−43 %)
  - PS 7 Repo: 8,15 s → 5,33 s (−35 %)
  - PS 7 Deploy: 11,98 s → 7,30 s (−39 %)
  Einzelne Checks: MiKTeX 380–404 ms → 28–30 ms, Servicing 290–396 ms → 144–200 ms, WSL warm 451–512 ms → 281–425 ms, Remote je Gerät etwa 1,1–1,3 s (RPi3) bzw. 0,53–0,79 s (RPi5) auf 0,70–0,86 s bzw. 0,49–0,64 s; die Wartezeit im Hauptthread für beide Remote-Geräte zusammen 1,8 s → rund 25–42 ms. Ein WSL-Kaltstart (gestoppte Distribution) dominiert weiterhin mit 2–3 s.
- **Tests/Doku:** Tests für WSL-Kombiprüfung und apt-Cache, Detailed-Erkennung der Remote-Verbindung, Servicing-Vorfilter, MiKTeX-Shared-Pfad sowie die Worker-Struktur ergänzt; README, Manifest auf 0.76.0, ReleaseNotes und Deploy-Bundle 0.76.0 aktualisiert.

## 0.75.2 - 2027-01-02

### Zeitmessung der Vorabprüfungen bis zur TUI-Anzeige

- **Einzelzeiten in Millisekunden:** Das Hauptskript misst Bundle-Vorlauf (nur Deploy), Modulimport, letzter Lauf, Neustart-Status, Servicing-Status, MiKTeX-Setup, WSL-sudo-Prüfung, Remote-Linux-Prüfung je Gerät (RPi3/RPi5) und gesamt, Konfiguration laden, TUI bis zum ersten Bild und die Gesamtzeit bis zur TUI-Anzeige. Die Werte stehen im Tageslog unter `--- Vorabpruefungszeiten ---` und mit `-Verbose` zusätzlich als Zeilen `Vorabpruefung …: X.Y ms` auf der Konsole.
- **TUI-Zeitstempel:** Das TUI schreibt nach dem ersten `Write-TuiScreen` UTC-Ticks in die von `WINMAINTENANCE_TUI_TIMING_FILE` vorgegebene temporäre Datei; das Hauptskript berechnet daraus Startzeit des TUI-Kindprozesses bis zum ersten Bild und räumt die Datei auf.
- **Deploy-Vorlauf:** Der Bundle-Vorlauf setzt den gemeinsamen Startzeitpunkt und misst Extraktion bzw. Wiederverwendung einschließlich Sitzungssperre.
- **Tests/Doku:** Neuer `WinMaintenance.PreflightTiming.Tests.ps1`; Integrationstest prüft die Logabschnitte; README, Manifest auf 0.75.2, ReleaseNotes und Deploy-Bundle 0.75.2 aktualisiert.

## 0.75.1 - 2027-01-02

### Datenträgerbereinigung: Argumente im Kindprozess bilden

- **Logbefund 01.01.2027 23:37:** Der Lauf endete mit Exit-Code 11, weil `Datenträgerbereinigung` mit „Es wurde kein Positionsparameter gefunden, der das Argument `$null` akzeptiert“ scheiterte. Die Splat-Hashtable `$diskCleanupArguments` wurde in 0.75.0 vor `Invoke-MaintenanceStep` als lokale Variable angelegt; die Aktion läuft bei aktivem Watchdog aber in einem Kindprozess, der nur `$script:`-Variablen über das Prelude erhält. Dort war die Variable leer, und `Invoke-DiskCleanup` bekam ein positionsloses `$null`-Argument.
- **Korrektur:** `Scripts/WinMaintenance.ps1` baut `$diskCleanupArguments` jetzt innerhalb der Aktion aus `$script:cleanupRecycleBin` und `$script:cleanupCleanMgr` auf. `Clear-TempDirectory` und `Invoke-DiskCleanup` (Papierkorb, cleanmgr) laufen damit wieder wie vorgesehen.
- **Tests:** `WinMaintenance.CleanupSequence.Tests.ps1` prüft Aufbau und Reihenfolge im Aktionstext; `WinMaintenance.ActionPrelude.Tests.ps1` prüft generisch, dass Aktionen keine unqualifizierten Variablen aus dem Hauptskript verwenden (erlaubt sind lokale Zuweisungen und der Kindprozess-Kontext `$maintenanceModule`).
- **Version/Doku:** Manifest auf 0.75.1, ReleaseNotes, `VERSIONSHISTORIE.md` und Deploy-Bundle 0.75.1 aktualisiert.

## 0.75.0 - 2027-01-01

### TUI: Drei-Zustands-Rotation und vollständige Datenträgerbereinigung

- **Drei Zustände mit gemerkter Teilauswahl:** Punkte mit zusammengefassten Detailoptionen rotieren mit der Leertaste über `[ ] → [·] → [x] → [ ]`. Eine anfangs reine Auswahl wechselt nur zwischen `[ ]` und `[x]`; `[·]` wird durch eine gemischte Detailauswahl freigeschaltet und stellt danach die zuletzt gemischte Auswahl wieder her. Die Sitzungsdaten liegen in `partialSnapshots`, nicht in der JSON-Konfiguration. Angewendet auf Hauptpunkte mit Kerngruppen (Zusatzprogramme, Bloatware, MiKTeX, Spiele, CLI-Tools, Datenträgerbereinigung, AV-Definitionen, Benutzereigene Skripte) sowie die Sammeloptionen „Systemscan durchführen“ und „Bloatware-Autostarts deaktivieren“.
- **Systemscan:** Aus reinem `[ ]` schaltet die Leertaste jetzt `[x]` (beide Scanarten an); bei manuell gemischter Auswahl geht es von `[·]` nach `[x]`, dann `[ ]` und zurück zu `[·]`. Der bisherige Wechsel `[ ] ↔ [·]` ist behoben.
- **Unabhängige Details entkoppelt:** DISM RestoreHealth, Bloatware-Autostarts, alte WinMaintenance-Logs, Entwickler-Caches, Benutzerdefinierte Verzeichnisse und Update-Cache verändern die Anzeige ihres Hauptpunkts nicht mehr. Beispiel: Datenträgerbereinigung `[ ]`, alte Logs `[x]`.
- **Datenträgerbereinigung vollständig:** Neue Detailoptionen Temporäre Verzeichnisse leeren, Papierkorb leeren und cleanmgr ausführen (Standard an, an #11 gekoppelt; `cleanupTempDirectories`, `cleanupRecycleBin`, `cleanupCleanMgr`). `Invoke-DiskCleanup` um `-SkipRecycleBin` und `-SkipCleanMgr` erweitert; ohne cleanmgr bleiben die VolumeCaches-Registrywerte unberührt. Sind alle drei Kernaufgaben aus, gilt #11 als aus; unabhängige Optionen laufen weiter. Konfigurationsschema nun 62 Detailoptionen.
- **Logbefund 01.01.2027 15:04:** Der Lauf endete mit Code 6, weil `miktex --admin fndb refresh` an einer FNDB-Datei scheiterte, die ein parallel laufender `xelatex`-Prozess gesperrt hielt (Windows API error 32). Neuer privater Helfer `Get-MikTexRunningProcess`; laufen MiKTeX-Programme aus dem Binärverzeichnis, überspringt `Update-MikTexPackage` die FNDB-Aktualisierung mit Warnung 10605, zählt sie in der Bilanz als übersprungen und führt die übrigen Befehle weiter aus.
- **Tests/Doku:** Tests für Rotation, Freischaltung, unabhängige Details, Datenträgerbereinigungs-Details, Skip-Schalter und MiKTeX-Prozesserkennung; README, EVENTIDS-Bezug, Manifest auf 0.75.0, ReleaseNotes und Deploy-Bundle 0.75.0 aktualisiert.

## 0.74.1 - 2026-12-31

### TUI: Teilstatus bei Systemscan und eigenständigen Unteroptionen

- **Systemscan durchführen:** Die Haupt-Unteroption von #15 zeigt jetzt `[x]` nur, wenn der Schalter aktiv ist und Defender-Schnellscan sowie Spybot-Systemscan aktiv sind; bei nur einer aktiven Scanart erscheint `[·]`, ohne aktive Scanart `[ ]`. Die Leertaste schaltet weiterhin den Master-Schalter um; die Detailoptionen bleiben einzeln steuerbar (`Get-TuiOptionAggregateState` mit optionalem `MasterFlag`, Definition mit `Children`/`MasterFlag`).
- **Teilweise aktive Hauptpunkte:** `Test-TuiStepPartialActive` erkennt neben `ToggleWhenParentOff` nun auch eigenständige Detailoptionen (`IndependentWhenParentOff`): DISM RestoreHealth bei #1, Bloatware-Autostarts bei #4, alte Logs/Entwickler-Caches (manuell an)/Benutzerdefinierte Verzeichnisse bei #11 und Update-Cache bei #17. Dadurch zeigt der Hauptpunkt `[·]`, wenn er abgewählt ist, aber eine dieser Unteroptionen wirksam bleibt; der zweite SFC-Durchlauf allein zählt nicht, da er ohne SFC-/DISM-Reparatur nicht läuft. Detailseite und Detailblock nutzen dieselbe Logik.
- **Tests:** Neue Tests in `WinMaintenance.Tui.Tests.ps1` (Systemscan-Aggregat, Master-Schalter, Teilbelegung eigenständiger Optionen) und `WinMaintenance.TuiRender.Tests.ps1` (`[x]`/`[·]`/`[ ]` Systemscan, `[·]` bei abgewählten Hauptpunkten mit unabhängiger Unteroption); bestehender Render-Test angepasst.
- **Version/Doku:** Manifest auf 0.74.1, ReleaseNotes, README, `VERSIONSHISTORIE.md` und Deploy-Bundle 0.74.1 aktualisiert.

## 0.74.0 - 2026-12-31

### Benutzerdefinierte Verzeichnisse: „löschen falls leer“ je Eintrag

- **Neuer Modus pro Eintrag:** Jeder Eintrag der benutzerdefinierten Verzeichnisse hat jetzt den Schalter `emptyOnly` (`false` = samt Inhalt löschen, `true` = nur löschen, falls leer). Als leer gilt ein Verzeichnis, wenn es keine Einträge enthält oder ausschließlich bloße Verzeichnisverwaltungsdateien (`desktop.ini`, `Thumbs.db`, `ehthumbs.db`, `ehthumbs_vista.db`, `.DS_Store`, `.directory`, `.localized`). Sonstige Dateien oder Unterverzeichnisse gelten als Inhalt; solche Verzeichnisse bleiben unverändert und werden als nicht leer gezählt. Die 10-Minuten-Regel gilt auch für Verwaltungsdateien.
- **Clear-CustomCleanupDirectory:** Neuer Parameter `-EmptyOnlyPath` für die Kategorie „nur falls leer“; `-Path` bleibt „samt Inhalt“. Bilanz um `SkippedNotEmpty` erweitert; Log nennt Modus je Eintrag und nicht leere Einträge; doppelte Pfade werden einmal verarbeitet, „samt Inhalt“ hat Vorrang. Neuer privater Helfer `Get-CustomCleanupMetadataFileName`; `Remove-CustomCleanupTree` um `-EmptyOnly` erweitert.
- **TUI:** Der EINFÜGEN-Editor der Verzeichnisliste hat eine Spalte `Modus` (`samt Inhalt`/`falls leer`); `F3` schaltet den Schalter für die aktuelle Zeile um. Der Modus bleibt beim Zeilen-Hinzufügen/Zusammenführen und über Neuladen erhalten. Optionstext und Detailhinweis beschreiben den Schalter.
- **Konfigurationsschema:** `cleanupCustomDirectories` speichert jetzt Objekte aus `path` und `emptyOnly` (statt String-Liste); ältere Konfigurationen werden wie bisher verworfen. TUI- und Skriptvalidierung, Export/Import und Action-Prelude-Übertragung angepasst.
- **Tests:** Neue Tests in `WinMaintenance.CustomCleanup.Tests.ps1` (leer, nur Verwaltungsdateien, Inhalt, Unterverzeichnis, frische Verwaltungsdatei, gemischte Kategorien/Dublette) und `WinMaintenance.CustomCleanupTui.Tests.ps1` (F3-Umschaltung je Eintrag, Modusspalte, Zeilen-Synchronisation, JSON-Roundtrip, Schemaverweigerung); ActionPrelude-Test für Objektarray.
- **Doku/Version:** README, Manifest auf 0.74.0, ReleaseNotes, `VERSIONSHISTORIE.md` und Deploy-Bundle 0.74.0 aktualisiert.

## 0.73.0 - 2026-12-31

### Defender-Schnellscan: laufende Prüfung zuverlässig erkennen

- **Laufende Defender-Überprüfung aus dem Ereignisprotokoll:** `Invoke-DefenderMaintenance` und `Wait-DefenderScanCompletion` erkennen eine bereits laufende Überprüfung jetzt primär über das Defender-Operational-Protokoll (Ereignisse 1000 Start, 1001 fertig gestellt, 1002 abgebrochen, 1005 nach Fehler beendet; Zuordnung über die Scan-ID, `Scan Parameters Index` 2 = Vollprüfung). Anlass war der Vollauf vom 31.12.2026 11:29: Der geplante Defender-Schnellscan lief von 11:48:35 bis 11:51:28; `Get-MpComputerStatus` meldete währenddessen weiterhin die Zeiten des zuletzt abgeschlossenen Scans (30.12. 22:22:53–22:25:10). Dadurch blieb die laufende Prüfung unerkannt, `Start-MpScan` scheiterte mit „Auf dem Gerät wird bereits eine Überprüfung ausgeführt“ und Schritt 15 endete mit Exit-Code 15 samt Diagnose-Paket.
- **Neue private Helfer:** `Get-DefenderRunningScanFromEventLog` liest das Protokoll (nicht lesbar → `Available = $false`), `Get-DefenderRunningScanFromEvents` wertet die Ereignisse aus. `Get-MpComputerStatus` und `Get-DefenderRunningScanKind` bleiben als Rückfall erhalten, wenn das Protokoll nicht verfügbar ist.
- **Tests:** `WinMaintenance.Defender.Tests.ps1` um Ereignisauswertung (Start/Ende/Abbruch/Fehler, Scan-ID, Voll-/Schnell-/benutzerdefinierte Prüfung, unlesbare Ereignisse), nicht lesbares Protokoll sowie Ereignisprotokoll-basierte Wartungs-, Vollprüfungs-, Wettlauf-, Timeout- und Fehlerfälle erweitert; Integrationstest-Helfer deaktiviert das echte Protokoll per `WINMAINTENANCE_TEST_NO_DEFENDER_EVENTLOG`.
- **Doku:** README-Abschnitt zu Defender aktualisiert; Manifest auf 0.73.0, ReleaseNotes, `VERSIONSHISTORIE.md` und Deploy-Bundle 0.73.0 aktualisiert.

## 0.72.0 - 2026-12-30

### Frida-Bindung bei rea-agents automatisch wiederherstellen

- **Frida-Recovery in `Update-ReaAgents`:** `rea update` wird jetzt als `rea update --json` ausgeführt und die `optionalProviderReadiness` ausgewertet. Meldet Frida (`scope: native-module`) `status: unavailable` mit `reason: module-load-failed` und einen `recovery`-Befehl, führt WinMaintenance diesen nur aus, wenn das Frida-Paket vorhanden ist; anschließend wird `rea update --json` erneut ausgeführt und die Bereitschaft geprüft. Bei `dependency-absent`, bereits funktionierender Bindung oder fehlendem Frida-Paket erfolgt keine Aktion.
- **Neue private Helfer:** `ConvertFrom-ReaAgentsUpdateOutput`, `Get-ReaAgentsFridaReadiness` und `Invoke-ReaAgentsFridaRecovery`; Recovery-Fehler (fehlendes npm, Exit-Code, weiterhin nicht bereite Bindung) werden als Warnung (EventID 11005) protokolliert, ohne die Aktualisierung abzubrechen.
- **Tests:** Neue Tests in `WinMaintenance.ReaAgents.Tests.ps1` für JSON-Auswertung, erfolgreiche Recovery mit erneuter Prüfung, Überspringen bei nicht installiertem Frida oder fehlendem Paket, fehlgeschlagene Recovery, weiterhin nicht bereite Bindung und fehlendes npm.
- **Doku/Fix:** README-Abschnitt zu `Update-ReaAgents` erweitert und dortige EventID-Angabe für Warnungen von 11105 auf 11005 korrigiert; `EVENTIDS.md` um die Frida-Bindung ergänzt.
- **Version/Doku:** Manifest auf 0.72.0, ReleaseNotes, `VERSIONSHISTORIE.md` und Deploy-Bundle 0.72.0 aktualisiert.

## 0.71.6 - 2026-12-29

### Logkonsistenz: Store-Abschluss vor benutzereigenen Skripten

- **Reihenfolge in der Konsole:** Die Abschlussmeldung des Schritts „Microsoft Store Updates“ erscheint jetzt vor „Benutzereigene Skripte“ und vor der Zusammenfassung; zuvor wurde sie erst nach der Zusammenfassung ausgegeben. Im ConPTY-Mitschnitt `WinMaintenance-ConPTY_2026-12-29_11-59.log` stand `Microsoft Store Updates in 58.5 Sekunden abgeschlossen, Exit-Code = 0` um 12:44:17.243 hinter „Benutzereigene Skripte“ (12:44:11.108), während Tageslog und EventLog den Store-Abschluss um 12:44:02 verbuchen. Die Konsolenausgabe folgt damit Tageslog und EventLog; Fehlerpfade holen die Meldung weiterhin nach.
- **Tests:** Neuer Regressionstest in `WinMaintenance.Progress.Tests.ps1` prüft, dass der Store-Abschluss vor dem Abschnitt „18. Benutzereigene Skripte“ ausgegeben wird.
- **Version/Doku:** Manifest auf 0.71.6, ReleaseNotes, `VERSIONSHISTORIE.md` und Deploy-Bundle 0.71.6 aktualisiert.

## 0.71.5 - 2026-12-29

### Performance: Modulimport und kalter Lint-Lauf

- **Gebündelter Modulimport:** `WinMaintenance\WinMaintenance.psm1` lädt alle Funktionen aus `Private\` und `Public\` in einem kombinierten Skriptblock statt per 277 einzelnem Dot-Sourcing; `$PSScriptRoot` wird je Datei durch ihren Verzeichnispfad ersetzt, sodass `Get-MaintenanceModuleVersion`, `Get-RequiredPesterVersion` und Diagnose-/Update-Funktionen unverändert funktionieren. Bei einem Ladefehler greift der Rückfall auf einzelne Dot-Source-Aufrufe. Gemessen: Modulimport 1,349 s → 0,162 s (PS 5.1, −88 %) und 1,572 s → 0,499 s (PS 7, −68 %); die parallele Pester-Suite sank durch die schnelleren Kindprozesse von 127,8 s/126,9 s auf 76,9 s/76,7 s.
- **Lint-Einstellungen und Sammelaufruf:** `Tools\Invoke-Lint.ps1` lädt die Einstellungsdatei einmal als Hashtable und analysiert alle Cache-Fehltreffer in einem Pipeline-Aufruf (`Invoke-ScriptAnalyzer`), ordnet die Befunde über `ScriptPath` zu und schreibt den Datei-Cache unverändert fort. Gemessen: Kaltlauf PS 5.1 41,9 s → 32,6 s (−22 %), PS 7 im Lastvergleich etwa 4 % schneller; Cache-Lauf 1,871 s/1,659 s → 0,616 s/0,457 s.
- **Tests:** Neuer Test für gebündelten Modulimport samt `$PSScriptRoot`-Pfaden (`WinMaintenance.Tests.ps1`) und ein Mehrdatei-Test für den Lint-Sammelaufruf und die Cache-Zuordnung (`WinMaintenance.LintCache.Tests.ps1`); 1332/1332 Tests in PS 5.1 und PS 7, PSScriptAnalyzer 0 Befunde, Deploy-Drift aktuell.
- **Version/Doku:** Manifest auf 0.71.5, ReleaseNotes, `README.md`, `VERSIONSHISTORIE.md` und Deploy-Bundle 0.71.5 aktualisiert.

## 0.71.4 - 2026-12-29

### Hotfix: Watchdog-Kindskript nach 0.71.3

- **Regression aus 0.71.3:** In der Kindskript-Vorlage in `Scripts\WinMaintenance.ps1` wird `$maintenanceModule` jetzt korrekt escapt (`` & `$maintenanceModule ``). Zuvor expandierte der doppelt gequotete Here-String den Ausdruck zu `& WinMaintenance`; jeder Schritt im Watchdog-Kindprozess scheiterte sofort mit „Begriff WinMaintenance nicht erkannt“, erzeugte einen Diagnoseabschnitt und der Lauf endete nach Benutzerabbruch mit Exit-Code 97.
- **UTF-8-Fehlerausgabe:** `Import-Module`, Modulvariable, Logpfad-Zuweisung und Prelude stehen jetzt im `try`-Block des Kindskripts. Frühe Fehler durchlaufen damit den UTF-8-`catch`; die zuvor in Tageslog und `schritt-ausgabe.txt` entstandenen `U+FFFD`-Ersatzzeichen („ausführbaren“, „Prüfen“) werden vermieden.
- **Regressionstest:** `WinMaintenance.ActionPrelude.Tests.ps1` prüft, dass die Kindskript-Vorlage den escapten Modulaufruf enthält und alle Setup-Schritte nach `try {` liegen.
- **Version/Doku:** Manifest auf 0.71.4, ReleaseNotes, `VERSIONSHISTORIE.md` und Deploy-Bundle 0.71.4 aktualisiert.

## 0.71.3 - 2026-12-29

### Logauswertung: Hauptschritte 13 und 15 vollständig protokolliert

- **Linux-Systeme aktualisieren (#13) und AV- und Spyware-Definitionen (#15):** Die zusammengeführten Hauptschritte schreiben im Tageslog wieder eine eigene Abschnittsüberschrift (`=== Linux-Systeme aktualisieren | … ===` bzw. `=== AV- und Spyware-Definitionen | … ===`), ein Startereignis (11300/11500), ein Abschlussereignis (11301/11501) und eine Abschlusszeile (`=== … erledigt nach … | … ===`). Bisher entstanden nur die Abschnitte und Ereignisse der Unterpunkte; die Hauptschritte waren im Tageslog und EventLog nicht als eigene Schritte erkennbar.
- **Tests:** Integrationstests prüfen die angepasste Ereignisanzahl und -reihenfolge sowie die neuen Abschnitts- und Abschlusszeilen in `WinMaintenance.Integration.AllSteps.Tests.ps1`, `WinMaintenance.Integration.AllStepsOptions.Tests.ps1`, `WinMaintenance.Integration.HddDefrag.Tests.ps1`, `WinMaintenance.Integration.Servicing.Tests.ps1` und `WinMaintenance.Integration.SfcFailure.Tests.ps1`.
- **Version/Doku:** Manifest auf 0.71.3, ReleaseNotes, `VERSIONSHISTORIE.md` und Deploy-Bundle 0.71.3 aktualisiert.

## 0.71.2 - 2026-12-29

### OpenSpec auf Standalone umgestellt, Update-Regel für fehlende Programme

- **OpenSpec (Standalone):** Die npm-Installation wurde außerhalb von WinMaintenance auf die Standalone-CLI (`%LOCALAPPDATA%\Programs\openspec\openspec.exe`, `openspec version` = `(standalone)`) umgestellt; npm-Paket, Shims und leeres `@fission-ai`-Verzeichnis wurden entfernt. `Get-CliToolDefinition` nutzt jetzt `openspec update` bei jedem Lauf (Arbeitsverzeichnis Benutzerprofil, globale Skills; `No OpenSpec directory found` gilt als übersprungen) und `openspec install` nur bei nachweislich neuerer Version laut `openspec version --check --json`.
- **Nur installierte Programme aktualisieren:** `Update-CliTool` überspringt Einträge mit `VersionCheck` jetzt, wenn die installierte Version nicht ermittelbar ist (fehlendes Programm oder fehlgeschlagene lokale Abfrage); es wird weder blind installiert noch aktualisiert. Ist die verfügbare Version nicht ermittelbar, entfällt das Binärupdate; nur ein per `AlwaysUpdate` markierter Pflegebefehl läuft. Die übrigen Update-Funktionen wurden geprüft und überspringen fehlende Programme bereits.
- **Tests/Doku:** Definitionstest auf Standalone umgestellt; Tests für „nur update bei aktueller Version“, „update + install bei neuerer Version“, „übersprungen bei fehlender/unbekannter Installation“, „update ohne verfügbare Version“ und No-Op-Meldung ergänzt. TUI-Beschriftung, README und ReleaseNotes aktualisiert.
- **Version/Doku:** Manifest auf 0.71.2, ReleaseNotes, `VERSIONSHISTORIE.md` und Deploy-Bundle 0.71.2 aktualisiert.

## 0.71.1 - 2026-12-28

### Bugfixes aus Logauswertung 28.12.2026 (PS 5.1)

- **Fortschritt: idempotentes `CompleteStep`:** `Write-MaintenanceProgress -CompleteStep` beendet sich bei leerem/whitespace Schrittnamen früh, statt `Write-Progress -Activity ''` aufzurufen. Unter Windows PowerShell 5.1 lehnt `Write-Progress` eine leere Activity ab; bei aktivem Schritt „Benutzereigene Skripte“ wurde der Store-Abschluss zuvor erst nach dem bereits abgeschlossenen Folgeschritt aufgerufen, sodass die Ausnahme über den Trap als `ScriptHalted` endete. Das Hauptskript schließt den Store-Fortschritt jetzt direkt nach dem Store-Schritt ab; der spätere Aufruf ist ein No-op. Damit endet der Lauf unter PS 5.1 wieder mit dem vorgesehenen Exit-Code, Konsolen-Zusammenfassung, Debug-Remote-Linux-Zeilen, Reboot-/Shutdown-Aktion und Diagnose-ZIP.
- **Papierkorb: Exit-Code unter PS 5.1:** `Invoke-RecycleBinClear` öffnet nach `Start-Process -PassThru` vor `WaitForExit` das Prozess-Handle und sichert einen `$null`-ExitCode als `-1` ab. Windows PowerShell 5.1 lieferte sonst einen leeren Exit-Code (`Exit-Code ,` in den Logzeilen des Laufs 11:13).
- **Tests:** neue Regressionstests für `CompleteStep` mit leerem Schrittnamen sowie für die ExitCode-Ermittlung nach Handle-Zugriff; Testlauf unter Windows PowerShell 5.1 und PowerShell 7.
- **Version/Doku:** Manifest auf 0.71.1, ReleaseNotes, `VERSIONSHISTORIE.md` und Deploy-Bundle 0.71.1 aktualisiert.

## 0.71.0 - 2026-12-27

### Wartungsschritte neu geordnet und zusammengeführt

- **AV- und Spyware-Definitionen (#15):** Die bisherigen Schritte 18 (Defender Update + Schnellscan) und 19 (Spybot-Update) sind zu einem Hauptpunkt „AV- und Spyware-Definitionen“ zusammengeführt. Der Hauptpunkt besitzt die Unteroption „Systemscan durchführen“. In den Detaileinstellungen hängen die Definitionsupdates für Defender und Spybot am Hauptpunkt; Defender-Schnellscan und Spybot-Systemscan sind an die Unteroption gekoppelt (nur bei aktiver Unteroption und ausreichenden Rechten wirksam). Gemeinsamer Exit-Code ist 15, EventID-Block 115xx; Teil-Exit-Code-Bits: Defender (1), Spybot (2).
- **Linux-Systeme aktualisieren (#13):** Ubuntu-Update (WSL) und Remote Linux aktualisieren sind zu einem Hauptpunkt „Linux-Systeme aktualisieren“ zusammengeführt. Die Unteroption „Neustart Remote-Geräte“ bleibt bestehen und liegt an derselben Hauptzeile. VirtualBox-Update ist jetzt eine Detailoption unter Linux-Systeme aktualisieren (benötigt Admin-Rechte). Gemeinsamer Exit-Code ist 13, EventID-Block 113xx; Teil-Exit-Code-Bits: VirtualBox-Update (1), Ubuntu-Update (WSL) (2), Remote Linux aktualisieren (4).
- **Benutzereigene Skripte (#18):** Der Hauptpunkt heißt korrekt „Benutzereigene Skripte“ (vorher „Benutzereigene Skripts“) und ist jetzt der letzte Wartungsschritt vor der Zusammenfassung. Exit-Code 18, EventID-Block 118xx.
- **Kanonische TUI-Zählung:** Die TUI hat jetzt 18 Hauptschritte; die Zusammenfassung ist Position 19 (Code 19 = nicht erreicht). Alle Exit-Codes, EventID-Blöcke, Test-Erwartungen und Dokumentationen wurden auf die neue Reihenfolge gezogen: Conda 9, CLI-Tools 10, Datenträgerbereinigung 11, DISM WinSxS-Bereinigung 12, Linux-Systeme 13, Defragmentierung 14, AV- und Spyware-Definitionen 15, Microsoft Store 16, Windows Update 17, Benutzereigene Skripte 18.
- **Konfigurationsschema:** 18 TUI-Hauptschritte, 59 Detailoptionen; neue Schlüssel `avSystemScan` (Unteroption Systemscan durchführen, Standard aus) und `virtualBoxUpdate` (Detailoption VirtualBox-Update unter Linux-Systeme, Standard an). Das Zeitlimit von AV- und Spyware-Definitionen beträgt standardmäßig 11 Minuten und steigt bei eingeschalteter Unteroption Systemscan um 35 auf 46 Minuten; Linux-Systeme hat ein gemeinsames Budget von 33 Minuten. Ältere Konfigurationsdateien werden wie bisher verworfen und durch Standardwerte ersetzt.
- **Version/Doku:** Manifest auf 0.71.0, ReleaseNotes, `VERSIONSHISTORIE.md`, `EVENTIDS.md`, `README.md` und Deploy-Bundle 0.71.0 aktualisiert.

## 0.70.9 - 2026-12-27

### Fehlerbehebungen und Optimierungen

- **Gespeichertes sudo-Passwort vor NOPASSWD:** `Confirm-RemoteLinuxSudoCredential` prüft nach der SSH-Verbindung zunächst ein vorhandenes DPAPI-gespeichertes sudo-Passwort und nutzt es bei Erfolg (`Source = Stored`). Erst wenn kein gespeichertes Passwort vorliegt oder es ungültig ist, testet die Funktion NOPASSWD über `sudo -n bash -s`, um zu klären, ob eine neue Passwortabfrage nötig ist. Zuvor lief der NOPASSWD-Test bei jedem Lauf zuerst und erzeugte auf den Remote-Geräten regelmäßig `sudo: ... a password is required`-Journalzeilen. Tests prüfen die Reihenfolge (gültiges gespeichertes Passwort: nur ein Aufruf mit Passwort) und den Rückfall auf NOPASSWD bei falschem gespeichertem Passwort.
- **Version/Doku:** Manifest auf 0.70.9, ReleaseNotes, `VERSIONSHISTORIE.md`, `README.md` und Deploy-Bundle 0.70.9 aktualisiert.

## 0.70.8 - 2026-12-27

### Fehlerbehebungen und Optimierungen

- **Benutzerskript-Ausgabe unabhängig von der Host-Codepage:** `Invoke-UserScript` setzt für die Dauer eines Kindprozesses die System-OEM-Codepage und übergibt sie über den neuen optionalen Parameter `StandardOutputEncoding` an `Invoke-ExternalCommandWithTimeout`. Umlaute in der Skriptausgabe bleiben dadurch auch bei abweichender `Console.OutputEncoding` des Hosts (z. B. UTF-8 oder 1252) erhalten. Der `UserScripts`-Test benötigt dadurch kein `#pester:no-parallel` mehr und läuft wieder im parallelen Stapel; der serielle Nachlauf der Suite entfällt. Test in `WinMaintenance.Watchdog.Tests.ps1` prüft die explizite Dekodierung.
- **Build-Deploy aus PowerShell 7 per Start-Process:** Unter Windows PowerShell 5.1 setzt `Build\Build-Deploy.ps1` den von PowerShell 7 geerbten `PSModulePath` auf die Vorgaben von Machine und Benutzer zurück. Zuvor fehlte `Import-PowerShellDataFile` beim Aufruf aus `Tools\Invoke-TestBenchmark.ps1` (Drift-Check fehlgeschlagen); `WinMaintenance.Deploy.Tests.ps1` prüft nun genau diesen Startweg.
- **Version/Doku:** Manifest auf 0.70.8, ReleaseNotes, `VERSIONSHISTORIE.md`, `README.md` und Deploy-Bundle 0.70.8 aktualisiert.

## 0.70.7 - 2026-12-27

### Fehlerbehebungen

- **Irreführende Papierkorb-Logzeile:** Im Lauf 14:36 meldete `Invoke-DiskCleanup` nach 0,7 Sekunden `Papierkorb: Versuch 1 von 2 nach 120 s`, obwohl 120 Sekunden nur das Zeitlimit je Versuch sind. Die Versuchszeile lautet jetzt `Papierkorb: Versuch 1 von 2 (Zeitlimit 120 s): ...`; die tatsächliche Dauer bleibt der Bilanzzeile vorbehalten. Tests in `WinMaintenance.DiskCleanup.Tests.ps1` prüfen die neue Formulierung für Erfolgs- und Timeout-Fall und schließen `nach 120 s` aus. `WinMaintenance.UserScripts.Tests.ps1` läuft wegen der Abhängigkeit von der prozessweiten Konsolen-Codepage als `#pester:no-parallel`-Datei und stellt für die Umlautprüfung die OEM-Codepage des Kindprozesses ein; die Ursache ist im Kopf von `Tools/Invoke-TestsParallel.ps1` erläutert. Deploy-Bundle 0.70.7 neu erzeugt.

## 0.70.6 - 2026-12-27

### Fehlerbehebungen

- **Fehlende Editor-Legende unter PS5:** Die Listeneditoren für `Benutzerdefinierte Verzeichnisse` und `Benutzereigene Skripts` berechneten ihre sichtbaren Tabellenzeilen mit einem zu kleinen reservierten Bereich (11/12 statt 12/13 feste Zeilen). Dadurch entstanden `Height + 1` bzw. `Height + 2` Zeilen; `Write-TuiScreen` schneidet am Fensterrand ab, sodass die Steuerungs- und Legendenzeilen (`F2 = übernehmen`, `Esc = verwerfen`, `Enter = neue Zeile`) fehlten. Das Zeilenbudget berücksichtigt jetzt die nutzbare Höhe `Height - 1` sowie die optionale Fehlerzeile.
- **PS5-Fortschrittsbalken überdecken Steuerungshinweise:** `Write-Progress` zeichnet unter Windows PowerShell 5.1 klassisch ab Zeile 3 etwa 8 Zeilen hoch und überschrieb die Hinweise zu `t`, `n`, `c`, `Esc` und `r`/`s`. `TUI.ps1` fügt unter PS5 acht Leerzeilen vor dem Hinweisblock ein; PowerShell 7 bleibt unverändert.
- **Umlaute in verschachtelter Skriptausgabe:** Im Lauf 27.12. 13:16 erschien die Ausgabe von `StartMenüCleaner` im Tageslog mit Ersatzzeichen anstelle der Umlaute (z. B. bei `StartMenüCleaner`, `Einträge`, `übersprungen`). Ursache war die globale UTF-8-Umstellung im Watchdog-Kindprozess aus 0.70.5: Sie brachte verschachtelte Kindprozesse dazu, ihre Ausgabe in einer anderen Codepage zu schreiben, als `Invoke-ExternalCommandWithTimeout` erwartete. Die Umstellung erfolgt jetzt erst im `catch` für die Fehler-Markerzeile; die normale Ausgabe benutzereigener Skripte bleibt mit Umlauten erhalten.
- **SFC (zweiter Durchlauf) geklärt:** Der Lauf 13:16 zeigt `SFC ScanNow: Repaired (Repariert: True, Exit-Code 0)` und `DISM: Clean`. Der zweite SFC-Durchlauf ist der beabsichtigte Verifikationslauf nach einer gemeldeten Reparatur und kein Fehler.

### Tests und Doku

- Tests erweitert: Editor-Legenden und Zeilenbudget in `WinMaintenance.CustomCleanupTui.Tests.ps1` und `WinMaintenance.UserScriptsTui.Tests.ps1` (Höhen 30/50, mit/ohne Fehler), PS5-Leerzeilen in `WinMaintenance.TuiRender.Tests.ps1`, UTF-8-Ausgabe benutzereigener Skripte mit Umlauten in `WinMaintenance.UserScripts.Tests.ps1` sowie Marker-/Codepage-Reihenfolge in `WinMaintenance.PartialFailure.Tests.ps1`. `README.md`, Manifest-ReleaseNotes und Deploy-Bundle 0.70.6 aktualisiert.

## 0.70.5 - 2026-12-27

### Fehlerbehebungen

- **Klassische Fortschrittsfarbe unter PowerShell 5.1:** Reboot (`{R}`) und Überspringen (`{n}`) nutzen in Windows PowerShell 5.1 jetzt **Cyan mit schwarzer Schrift** (`ProgressForegroundColor = Black`, `ProgressBackgroundColor = Cyan`). In PowerShell 7 bleibt die klassische Ansicht unverändert bei `White` auf `DarkMagenta`; die ANSI-Ansicht nutzt weiterhin `38;5;201`. Rot (`{S}`, `{c}`) behält in allen Ansichten Vorrang.
- **Benutzerdefinierte Verzeichnisse bei abgewähltem Hauptpunkt:** Beim Abwählen von #12 Datenträgerbereinigung wird die Detailoption weiterhin automatisch mit abgewählt. Auf der Detailseite lässt sie sich bei verfügbarem Hauptpunkt und nicht leerer Liste nun umgekehrt manuell wieder aktivieren; der Hauptpunkt zeigt dann auf dem Hauptbild und im Detailkopf `[·] teilweise`. Die Ausführung von `Benutzerdefinierte Verzeichnisse` ist von `Datenträgerbereinigung` entkoppelt und läuft ohne UAC-Freigabe nicht.
- **Legenden und Hinweise:** Die Detailseite #12 beschreibt die Bearbeitung der benutzerdefinierten Verzeichnisse durchgehend mit `EINFÜGEN = bearbeiten` (Listenhinweis, Detailblock, Legende `EINFÜGEN=Liste bearbeiten` und Schritt-Hinweis).
- **Umlaute in Kindprozess-Fehlermeldungen:** Der Watchdog-Kindprozess schreibt seine Standardausgabe und -fehlerausgabe jetzt ausdrücklich als UTF-8, und der Elternprozess liest beide Ströme als UTF-8. Dadurch erscheint eine Fehlermeldung wie `Benutzereigene Skripts fehlgeschlagen: StartMenüCleaner` im Tageslog und im Diagnose-ZIP nicht mehr mit Ersatzzeichen statt `ü` (Lauf 27.12. 12:27 nach einem gescheiterten `StartMenüCleaner`).

### Tests und Doku

- Neue und angepasste Tests: `WinMaintenance.CustomCleanupTui.Tests.ps1` (Aktivierung bei ausgeschaltetem Hauptpunkt, `[·]`, leere Liste, fehlende UAC, Entkopplung), `WinMaintenance.Progress.Tests.ps1` (Cyan/Black, Rot-Vorrang, klassische Farbfolge je Engine), `WinMaintenance.PartialFailure.Tests.ps1` (UTF-8-Fehlertexte und Umlaute) sowie `README.md`, Manifest-ReleaseNotes und Deploy-Bundle 0.70.5 aktualisiert.

## 0.70.4 - 2026-12-27

### Fehlerbehebungen

- **Deploy-Bundle löschte das Modul eines laufenden Laufs:** Der `finally`-Block des Deploy-Bundles entfernte `Deploy\.module` am Ende jeder Instanz. Startete während einer aktiven Wartung eine weitere Bundle-Instanz (z. B. im Konfigurationsmodus bei paralleler Erkennung), entfernte deren Ende den Modulordner des laufenden Prozesses; alle folgenden Schritte scheiterten mit `Import-Module ... WinMaintenance.psd1 wurde nicht geladen` (Lauf 27.12. 12:01 nach einem Skip bei „Spiele aktualisieren“). Jede Bundle-Sitzung schreibt jetzt einen Marker `.module\bundle-session-*.lock` mit ihrer Prozess-ID und entfernt ihn beim Ende; der Modulordner wird nur gelöscht, wenn keine andere aktive Sitzung (PID lebt) mehr existiert. Stale Marker werden bereinigt, bei Prüffehlern bleibt der Ordner konservativ erhalten.

### Tests und Doku

- Neuer Test in `WinMaintenance.Deploy.Tests.ps1`: aktive Fremdsitzung verhindert die Modul-Löschung, nach deren Ende wird das Modul entfernt; `README.md`, Manifest-ReleaseNotes und Deploy-Bundle 0.70.4 aktualisiert.

## 0.70.3 - 2026-12-27

### Fehlerbehebungen

- **Protokoll und Zusammenfassung bei manuell übersprungenen Schritten vereinheitlicht:** Ein während der Ausführung per `n` übersprungener Hauptschritt wurde im Tageslog als `uebersprungen` geführt, in der Zusammenfassung aber weiterhin als ausgeführt gezählt (z. B. Lauf 27.12. 10:31: SFC per `n` übersprungen, Bilanz `Ausgefuehrt: 21, uebersprungen: 0`). Jetzt führt das Skript einen separaten `executedSteps`-Zähler für die Bilanz, ergänzt den übersprungenen Hauptschritt in `skippedSteps` und zieht ihn von `executedSteps` ab; der Fortschritts-`stepCounter` bleibt für die Statusanzeige unverändert. Der Store-Schritt berücksichtigt dasselbe Verhalten. Ausgeführt und übersprungen ergeben wieder die Gesamtzahl der Hauptschritte.

### Tests und Doku

- Test in `WinMaintenance.Skip.Tests.ps1` für den Bilanzzähler und die Laufzeit-Skip-Behandlung ergänzt; `README.md`, Manifest-ReleaseNotes und Deploy-Bundle 0.70.3 aktualisiert.

## 0.70.2 - 2026-12-27

### Fehlerbehebungen

- **Reboot-/Überspringen-Farbe in der klassischen Fortschrittsanzeige:** „Orange“ wurde bisher über `DarkYellow` (Palettenindex 6) dargestellt und erschien unter PowerShell weiß; der temporäre Paletteneingriff auf RGB (255,135,0) via `WinMaintenanceConsolePalette` wirkte nicht zuverlässig. Reboot (`{R}`) und Überspringen (`{n}`) verwenden jetzt **Magenta (Dunkelviolett)** direkt aus der gültigen `ConsoleColor`-Palette: `ProgressForegroundColor = White`, `ProgressBackgroundColor = DarkMagenta`. Die ANSI-Ansicht (PowerShell 7 Minimal) nutzt passend `38;5;201`; Rot behält in der klassischen Ansicht weiterhin Vorrang vor Magenta. Der Paletteneingriff und seine Zustandsfelder wurden entfernt.

### Tests und Doku

- `Tests/WinMaintenance.Progress.Tests.ps1` auf Magenta, `DarkMagenta`/`White`, ANSI 201 und die Classic-Reihenfolge `None,Magenta,Red,None` angepasst; `README.md`, Manifest-ReleaseNotes und Deploy-Bundle 0.70.2 aktualisiert.

## 0.70.1 - 2026-12-27

### Fehlerbehebungen

- **Benutzereigene Skripts erreichen den Kindprozess wieder:** `Get-MaintenanceActionPrelude` kann jetzt Arrays aus einfachen Objekten (`PSCustomObject`/Dictionaries mit Wahrheitswerten, Zahlen, Zeichenketten, `$null` und verschachtelten Werten) als PowerShell-Literal serialisieren. Dafür wurde der private Helfer `ConvertTo-MaintenancePowerShellLiteral` eingeführt. `$script:userScripts` wird damit vollständig an den Watchdog-Kindprozess übergeben; `Invoke-UserScript` führt die konfigurierten Skripte wieder aus, statt mit „Keine benutzereigenen Skripte aktiviert“ zu enden. Die Warnung „Skriptvariable 'userScripts' (Typ Object[]) kann nicht in den Kindprozess übernommen werden“ entfällt. String-Arrays wie `additionalProgramsDisabled` bleiben unverändert unterstützt.

### Tests und Doku

- `Tests/WinMaintenance.ActionPrelude.Tests.ps1` um Objektarray mit Umlauten und Maskierung, Wiederherstellung im Kindprozess, verschachtelte Dictionaries und nicht übertragbare Typen erweitert; Manifest-ReleaseNotes, `README.md` und Deploy-Bundle 0.70.1 aktualisiert.

## 0.70.0 - 2026-12-27

### Neues Feature

- **Debug-Erreichbarkeit der Remote-Linux-Geräte am Laufende:** Neue öffentliche Funktion `Test-RemoteLinuxReachability`. Sie prüft die bekannten Geräte (`RPi3` = `pi3`, `RPi5` = `docker`) nach der Zusammenfassung und vor einer Shutdown-/Neustart-Anforderung noch einmal per SSH im `BatchMode` (ohne sudo und ohne Passwortabfrage). Je Gerät werden Boot-ID, Uptime, Kernel, Systemzustand, Temperatur, Throttling, fehlgeschlagene Einheiten und die letzten Journal-Fehlerzeilen bestmöglich gesammelt. Nicht-Erreichbarkeit ist kein Fehler, ändert den Exit-Code nicht und wird als gelbe Debug-Zeile im Tageslog sowie als generisches Info-Ereignis 2020 protokolliert. Die Prüfung entfällt bei `-SkipRemoteLinuxUpdate`, im Testkontext und ohne `ssh.exe`.

### Fehlerbehebungen

- **Meta Horizon Link sichtbar und nicht beendet:** `Client.exe` ist eine Electron-Anwendung und zeigt ihr Fenster trotz `-WindowStyle Hidden` später selbst. Zudem beendete das Aufräumen `OVRServer_x64`; der Dienst `OVRService` startete ihn sofort neu und startete dabei nach dem Aufräumen einen sichtbaren `Client.exe`. `Invoke-MetaHorizonUpdate` blendet die UI-Fenster während und nach der Wartezeit aus und beendet nur die selbst gestarteten UI-Prozesse (`Client`, `OVRLibrarian`, `OculusDash`, `OculusClient`, `RemoteDesktopCompanion`) in einem kurzen Nachlauf mehrfach; `OVRServer_x64` bleibt unangetastet.
- **Lokaler `/rekorder`-Befehl:** Rohargumente werden eindeutig ausgegeben und unabhängig von Groß-/Kleinschreibung ausgewertet; vor dem echten Start prüft `-DryRun` die gewählte Engine. Läufe starten immer mit `-NoWait`, damit sich die Shell nach dem Lauf selbst beendet.

### Tests und Doku

- Neue Tests für `Test-RemoteLinuxReachability` (erreichbar, nicht erreichbar, Zeitlimit, nicht startbarer SSH-Prozess, beide Geräte) und die Verdrahtung am Laufende; Meta-Horizon-Tests für den Nachlauf ohne `OVRServer_x64` angepasst; EventID-Test um 2020 erweitert und `EVENTIDS.md`, `README.md` sowie Manifest-ReleaseNotes aktualisiert. Deploy-Bundle 0.70.0 neu erzeugt.

## 0.69.0 - 2026-12-26

### Neues Feature

- **Zusatzprogramme einzeln wählen (Schritt 3):** Die Detailseite von #3 `Zusatzprogramme aktualisieren` listet alle 31 Einträge des gemeinsamen Katalogs (30 winget-Programme und LibreOffice) mit Anzeigename und Update-Weg. Jedes Programm ist einzeln per Leertaste abwählbar; standardmäßig sind alle ausgewählt, neue Katalogeinträge sind dadurch automatisch aktiv. Abgewählte Einträge stehen in `additionalProgramsDisabled` (`winget:<ID>` bzw. `libreoffice`). `Update-AdditionalProgram` erhält `-ExcludeId`, überspringt einzeln abgewählte Programme, nennt sie in der Bilanz als `abgewaehlt` und überspringt den ganzen Schritt mit Warnung 10302, wenn alle Programme abgewählt sind. Fehlt winget, läuft LibreOffice weiter; ist nur LibreOffice abgewählt, laufen die winget-Programme weiter. Die feste winget-Liste liegt jetzt in `Get-AdditionalProgramDefinition`; `Get-AdditionalProgramCatalog` ergänzt LibreOffice und stabile Ids, `Get-WingetUpdateDefinition` delegiert mit unverändertem Integrationstest-Schalter.
- **TUI-Bedienung:** `Enter` startet auf Detailseiten einheitlich die Wartung (bei gesperrtem Start erscheint die Blockiermeldung). `EINFÜGEN` öffnet die Listeneditoren für `Benutzerdefinierte Verzeichnisse` (#12) und `Benutzereigene Skripts` (#16); im geöffneten Editor bleibt `Enter` für eine neue Zeile zuständig. Hinweise, Detailblock und Legende wurden auf `EINFÜGEN` umgestellt; die Detailseitenzahl steigt auf 15. Die TUI lädt den Programmkatalog über den Modulkontext. `Get-MaintenanceActionPrelude` überträgt String-Arrays wie `$script:additionalProgramsDisabled` in den Kindprozess.

### Inkompatibel

- **Konfigurationsschema:** 21 Schritte, 58 Detailoptionen und die Listen `cleanupCustomDirectories`, `additionalProgramsDisabled` und `userScripts`; `additionalProgramsDisabled` ist eine Pflichtliste nicht leerer String-Ids. Ältere Konfigurationen werden wie bisher verworfen und durch Standardwerte ersetzt. `-AllSteps` setzt die Programmabwahl auf den Standard (alle Programme ausgewählt) zurück.

### Tests und Doku

- Neue Tests `WinMaintenance.AdditionalProgramsTui.Tests.ps1` für Einzelauswahl, Schalten nur bei aktivem Hauptpunkt, JSON-Roundtrip, Schema-Prüfung und Darstellung ohne Listeneditor; Winget-, ActionPrelude-, CustomCleanup-, UserScripts-, TUI- und TuiRender-Tests angepasst. `README.md`, Manifest-ReleaseNotes und Deploy-Bundle 0.69.0 aktualisiert.

## 0.68.0 - 2026-12-26

### Neues Feature

- **Benutzereigene Skripts (Schritt 16):** Neuer TUI-Hauptpunkt direkt vor der Defragmentierung, standardmäßig aus. Detailseite mit einem Eintrag je konfiguriertem Skript (Name, Pfad, `Admin`/`Benutzer`), Einzelschaltung per Leertaste und mehrzeiligem Listeneditor (`Name | Pfad | Admin | Parameter`, `F2` übernehmen, `Esc` verwerfen). Das optionale Parameterfeld nimmt Kommandozeilenargumente inklusive Anführungszeichen auf und wird nach Windows-Regeln zerlegt. Initial ist `StartMenüCleaner` mit `%USERPROFILE%\Documents\QuellCode\OpenCode_default\StartMenüCleaner\Skripte\startmenu.ps1`, Admin-Rechten und den Parametern `-Repair -Backup` eingetragen.
- **Ausführung:** Neue öffentliche Funktion `Invoke-UserScript` samt `Test-UserScriptPath` und `Get-UserScriptCommand`. Unterstützt `.ps1`, `.cmd`, `.bat`, `.vbs`, `.vbe`, `.js`, `.jse`, `.wsf` und `.wsh`; jedes Skript läuft im eigenen Verzeichnis als eigener Prozess mit 10-Minuten-Zeitlimit. Admin-Skripte laufen erhöht, Benutzer-Skripte werden bei erhöhtem Lauf de-eleviert; Ausgabe, Exit-Code, Laufzeit und Timeout stehen im Tageslog. Fehler/Timeouts stoppen die übrigen Skripte nicht, lassen den Schritt am Ende aber scheitern.
- **Nummerierung:** TUI und Ablauf haben jetzt 21 Hauptschritte; Defragmentierung ist 17, Defender 18, Spybot 19, Store 20, Windows Update 21, Zusammenfassung 22 (Code 22 = nicht erreicht). EventID-Blöcke 116xx bis 121xx sind entsprechend verschoben.

### Inkompatibel

- **Konfigurationsschema:** 21 Schritte, 58 Detailoptionen sowie die Listen `cleanupCustomDirectories` und `userScripts`; neue Skripteinträge mit `name`, `path`, `admin`, `enabled` und `parameters`. Veraltete Konfigurationsdateien werden wie bisher verworfen und durch Standardwerte ersetzt. `-AllSteps` führt benutzereigene Skripte nur mit `-IncludeAllOptions` aus.

### Tests und Doku

- Neue Tests für Pfad-/Endungsprüfung, PowerShell- und Batch-Ausführung, Admin-Skip, De-Elevation, Timeout, Fehlerfortsetzung, TUI-Editor, Einzelschaltung und JSON-Roundtrip; bestehende Tests, `EVENTIDS.md`, `README.md`, `Reports/IDEAS.md` und Manifest-ReleaseNotes auf 21 Schritte angepasst. Deploy-Bundle 0.68.0 neu erzeugt.

## 0.67.0 - 2026-12-26

### Neues Feature

- **Benutzerdefinierte Verzeichnisse in der Datenträgerbereinigung:** Neue Detailzeile `Benutzerdefinierte Verzeichnisse` mit mehrzeiligem Editor in der TUI (ein Verzeichnis pro Zeile, `Enter` neue Zeile, `Strg+V` einfügen, `F2` übernehmen, `Esc` verwerfen). Initial ist `%USERPROFILE%\Documents\temp\` eingetragen; bei nicht leerer Liste ist die Option standardmäßig an, bei leerer Liste aus. Manuelles Abwählen bleibt erhalten. Neue öffentliche Funktion `Clear-CustomCleanupDirectory` samt privaten Helfern `Test-CustomCleanupPath` und `Remove-CustomCleanupTree`.
- **Schutzregeln:** Verzeichnisse werden samt Inhalt und Verzeichnis selbst entfernt, leer oder nicht leer. Einträge, die in den letzten zehn Minuten geändert wurden, bleiben erhalten; gesperrte Dateien und Verzeichnisse werden übersprungen, Verknüpfungen nicht betreten. Pfade werden vor Speichern und Ausführung geprüft (absolute lokale Laufwerkspfade, keine Platzhalter, keine geschützten System-, Programm-, Benutzer- oder WinMaintenance-Bereiche).
- **Einbindung:** Verborgener Unterpunkt von Schritt 12 mit Watchdog 5 Minuten; teilt Exit-Code 12 und EventID-Block 112xx. Bei `-AllSteps` läuft er nur mit `-IncludeAllOptions`.

### Inkompatibel

- **Konfigurationsschema:** 20 Schritte, 58 Detailoptionen und die Liste `cleanupCustomDirectories`; neue Schlüssel `cleanupCustomDirectories` und `cleanupCustomDirectoriesEnabled`. Veraltete Konfigurationsdateien werden wie bisher verworfen und durch die Standardwerte ersetzt.

### Tests und Doku

- Neue Tests für Pfadprüfung, Schutzregeln, Editor, leere Liste, JSON-Roundtrip und Unterpunktsteuerung; Integrationstests, `EVENTIDS.md`, `README.md` und Manifest-ReleaseNotes angepasst. Deploy-Bundle 0.67.0 neu erzeugt.

## 0.66.0 - 2026-12-26

### Neues Feature

- **Zusatzprogramme aktualisieren (Schritt 3):** Der bisherige Schritt 5 `Weitere Programme (winget)` heißt jetzt `Zusatzprogramme aktualisieren` (Watchdog 30 Minuten) und wird von der neuen öffentlichen Funktion `Update-AdditionalProgram` ausgeführt; die alte Funktion `Update-WingetApplication` entfällt. Die winget-Auswahl umfasst jetzt 30 Programme: die bisherigen 23 aus `sinnvoll automatisierbar` sowie 7 per `Entscheidung = WAHR` freigegebene Programme der übrigen Rubriken des Programm-Inventars (MusicBrainz Picard, SDRangel, Gpg4win, Synology Image Assistant, Virtual Desktop Streamer, cyberJack Driver Package, Epson Printer Driver Security Support Tool). Bewusst ausgelassen sind `aMule`, `EliteG19s`, `Pothos SDR environment`, `Sqirlz Morph`, `DVDFab 13`, `reWASD` und `TrackIR`; `Virtual Desktop Service` wird über den Streamer aktualisiert, `Total Commander 64+32-bit` ist der zweite Registry-Eintrag derselben Installation.
- **LibreOffice und Help Packs:** Neue öffentliche Funktion `Update-LibreOffice` aktualisiert LibreOffice ausschließlich innerhalb der vorhandenen Release-Linie (Major.Minor; LTS bleibt LTS, Fresh bleibt Fresh) über die offiziellen MSI-Dateien (`/qn /norestart`, SHA-256 im Log, Exit-Code 3010/1641 als Erfolg mit Neustarthinweis). Help Packs werden nur für bereits installierte Sprachen geladen und aktualisiert (erkannt über Verzeichnisse unter `help\`, ersatzweise über Registry-Einträge); neue Sprachen werden nicht ergänzt. Fehler, laufendes LibreOffice und fehlende Zielversionen werden als Warnung 10305 protokolliert, der Schritt läuft weiter. Fehlt winget, wird nur die winget-Liste übersprungen.
- **SideQuest in Spiele aktualisieren:** Neue öffentliche Funktion `Update-SideQuest` und Detailoption `gameSideQuest` (`-SkipSideQuest`). SideQuest wird über das offizielle GitHub-Release `SideQuestVR/SideQuest` aktualisiert; der Setup-Installer wird gegen die Base64-SHA-512 aus `latest.yml` geprüft und still mit `/S` installiert. Laufendes SideQuest, fehlende Assets, Prüfsummen- oder Setupfehler werden als Warnung 10805 protokolliert. `Update-GameLauncher` führt sieben Anbieter aus (Steam, Ubisoft Connect, Epic, Knossos.NET, Meta Horizon Link, SideQuest, Rai Pal); der Seitenanbieter-Fehlerbit ist 64. Der Zeitplan teilt bei 29 Minuten 9 Minuten für Steam und je 3 Minuten für die sechs übrigen Anbieter zu (2 Minuten Reserve).
- **rea-agents in CLI-Tools aktualisieren:** Neue öffentliche Funktion `Update-ReaAgents` und Detailoption `cliReaAgents` (`-SkipReaAgents`). Ist das globale npm-Paket `rea-agents` installiert, läuft `rea update`. Nur bei einer Versionsänderung gleicht `Sync-ReaAgentsOpenCode` vorhandene OpenCode-Installationen ab: den Skill unter `%USERPROFILE%\.agents\skills\reverse-engineer-anything` über `rea setup --yes --skill-client shared --skill` und eine vorhandene REA-MCP-Konfiguration über `rea setup --yes --client opencode`. Die Konfigurationsdatei wird gesichert; `disabled: true` bleibt erhalten, andernfalls wird die ursprüngliche Datei wiederhergestellt und eine Warnung 11105 gemeldet.

### Inkompatibel

- **Kanonische TUI-Nummerierung (20 Hauptschritte):** Interne Zählung, Exit-Codes, EventIDs, Tabellen und Logtexte folgen jetzt vollständig der TUI-Reihenfolge: 1 SFC ScanNow (mit DISM RestoreHealth und SFC zweiter Durchlauf als verborgene Unterpunkte), 2 Chocolatey Upgrade, 3 Zusatzprogramme aktualisieren, 4 Bloatware deinstallieren, 5 Java-Updates, 6 MiKTeX/LaTeX Update, 7 ArtCraft-Apps aktualisieren, 8 Spiele aktualisieren, 9 VirtualBox-Update, 10 Conda Update (Python), 11 CLI-Tools aktualisieren, 12 Datenträgerbereinigung (mit Entwickler-Caches als verborgenem Unterpunkt), 13 DISM WinSxS-Bereinigung, 14 Ubuntu-Update (WSL), 15 Remote Linux aktualisieren, 16 Defragmentierung, 17 Defender Update + Schnellscan, 18 Spybot-Update, 19 Microsoft Store Updates, 20 Windows Update; die Zusammenfassung ist Position 21 (Code 21 = nicht erreicht). Die verborgenen Unterpunkte teilen Schrittnummer, Exit-Code und EventID-Block ihres Hauptpunkts und zählen nicht als eigene Schritte. Die TUI-Schritt-ID `WingetApps` heißt jetzt `AdditionalPrograms`; alte EventID-Blöcke und Exit-Codes sind nicht mehr gültig.
- **Konfigurationsschema:** Die JSON enthält genau die 20 TUI-Schritte und 57 Detailoptionen; `Dism`, `Sfc2` und `DevCache` sind keine eigenen Schritte mehr. `dismRestoreHealth` ist ein Top-Level-Boolean, `sfcSecondPass` und `devCache` bleiben abgeleitete Modi (`auto`/`on`/`off`). Veraltete Konfigurationsdateien werden wie bisher verworfen und mit Hinweis auf die Standardwerte zurückgesetzt. Neue Detailoptionen: `gameSideQuest`, `cliReaAgents`.

### Projektpflege

- **Tests:** Neue Pester-Dateien `WinMaintenance.LibreOffice.Tests.ps1`, `WinMaintenance.SideQuest.Tests.ps1` und `WinMaintenance.ReaAgents.Tests.ps1`; `WinMaintenance.WingetApps.Tests.ps1` auf 30 Definitionen, `Update-AdditionalProgram` und LibreOffice-Fehlerpfad erweitert; GameLauncher-, CliTool-, TUI-, EventID-, LastRunSummary-, StoreFailure-, ActionPrelude-, Diagnostics- und Integrationstests auf die 20 Schritte, die neuen Anbieter/Unterpunkte und die korrigierten Store-Fehlercodes angepasst. Integrationstest-Schalter `WINMAINTENANCE_TEST_NO_LIBREOFFICE_UPDATE=1` und `WINMAINTENANCE_TEST_NO_REA_UPDATE=1` ergänzt; `Get-SideQuestInstallation` liefert im Integrationstest (`WINMAINTENANCE_TEST_GAME_LAUNCHERS=1`) nichts.
- **Doku:** EVENTIDS, README, VERSIONSHISTORIE, Reports/IDEAS und Manifest-ReleaseNotes aktualisiert; Deploy-Bundle 0.66.0 neu erzeugt.

## 0.65.0 – 2026-12-26

### Neues Feature

- **Weitere Programme (winget)** als neuer Schritt 5 direkt nach Chocolatey Upgrade (TUI-Position #3, Gruppe `Updates`, standardmäßig aktiv, Watchdog 20 Minuten): `Update-WingetApplication` aktualisiert die 23 Programme, die im Programm-Inventar vom 22.12.2026 `Entscheidung = WAHR` und `Rubrik = sinnvoll automatisierbar` tragen. Die feste Liste steht in `Private/Get-WingetUpdateDefinition.ps1`; je Programm werden der laufende Prozess geprüft (laufende Programme werden übersprungen, nicht beendet), Installation und Version über `winget list` geprüft und das Update mit `winget upgrade --id <ID> --exact --source winget --silent --disable-interactivity --accept-package-agreements --accept-source-agreements` ausgeführt. Fehler, fehlende Versionsänderung und nicht ermittelbarer Status werden je Programm als Warnung protokolliert; der Schritt läuft weiter und schließt als `erledigt` mit Bilanzzeile ab. Fehlt winget oder fehlt die Erhöhung, wird der Schritt mit Warnung 10502 übersprungen. Private Helfer: `Get-WingetInstalledVersion`.
- **Schrittnummern und EventIDs verschoben:** Durch den neuen Schritt 5 werden die bisherigen Schritte 5 bis 22 zu 6 bis 23; die Zusammenfassung ist jetzt Position 24 (Code 24 = Zusammenfassung nicht erreicht). Die EventID-Blöcke ab Schritt 6 verschieben sich entsprechend um +100 (z. B. Bloatware 106xx, CLI-Tools 114xx, Store 123xx); `EVENTIDS.md`, Warnungs-/Fehlertexte, Tests und Doku sind angepasst.

### Projektpflege

- **Tests:** Neue Pester-Tests `WinMaintenance.WingetApps.Tests.ps1` für Definition, Installationsstatus, Erfolg, „kein Update“, Fehler-Warnung mit Fortsetzung, laufende und nicht installierte Programme, fehlendes winget, fehlende Erhöhung, Neustart-Code und ausbleibende Versionsänderung; EventID-, TUI-, Integrations- und bestehende Schritt-Tests auf die neuen Positionen angepasst. Integrationstest-Schalter `WINMAINTENANCE_TEST_WINGET_APPS=1` hält den Sandkasten frei von echten Updates.
- **Doku:** README, EVENTIDS, Versionshistorie und Manifest-ReleaseNotes aktualisiert; Deploy-Bundle 0.65.0 neu erzeugt.


## 0.64.3 – 2026-12-26

### Bugfix

- Benutzerabbruch/Überspringen: Schritte, die `Invoke-MaintenanceStep` wegen eines laufenden Benutzerabbruchs oder einer Überspringstufe vorab auslässt, werden jetzt in `$script:skippedSteps` aufgenommen. Die Zusammenfassung zählt damit vollständig (Reallauf 26.12.2026: statt `Ausgefuehrt: 5, uebersprungen: 15` nun 5 + 17 = 22 Schritte).
- Microsoft Store Updates: Ist der Schritt vorab deaktiviert oder durch `n` bzw. Benutzerabbruch ausgelassen, wird genau ein Ergebnis `uebersprungen` mit EventID 12202 (Warnung) geschrieben und der Schritt in der Bilanz gezählt. Der bisherige zweite, widersprüchliche Marker `erledigt` (aus dem leeren Kindprozess mit Exit-Code 0) entfällt; das gilt auch für den Fehler-/Skip-Pfad.
- ConPTY-Timeline: `Tools\ConPTY-Recorder.py` entfernt die Leerzeichen-Löschzeilen der PowerShell-7-Fortschrittsanzeige vor `ESC[<Zeile>;1H` auch über Ausgabeblockgrenzen hinweg. Die Timeline enthält dadurch keine Meldungen mit führenden Füll-Leerzeichen mehr; RawANSI bleibt vollständig.
- PS5-Fortschrittsanzeige: Bei `r`/`s`/`n`/`c` wird der Fortschritt jetzt unmittelbar nach der Tastenprüfung vor den Abbruch-/Skip-Prüfungen gezeichnet und in den Karenzschleifen fortlaufend aktualisiert; dadurch erscheint `{n}` mit orangefarbenem Balken, statt unsichtbar zu bleiben. Für Orange setzt `Set-MaintenanceProgressHostColor` in der klassischen Konsole den Paletteneintrag `DarkYellow` (Index 6) vorübergehend auf RGB (255,135,0) und stellt ihn bei Rot/None aus dem gespeicherten Original wieder her; die Windows-PowerShell-Farbtabelle dieses Rechners hatte Index 6 nahezu weiß (238,237,240). Andere Hosts/Test-Doubles nutzen weiterhin nur `ProgressForegroundColor`/`ProgressBackgroundColor`.

### Projektpflege

- **Tests:** Integrationstest für Benutzerabbruch prüft zusätzlich den einzigen Store-Skip-Marker, EventID 12202 und die vollständige Bilanz (0 ausgeführt, 22 übersprungen); Recorder-Test prüft die Leerzeichen-Löschzeile der PowerShell-7-Anzeige; Fortschrittstest prüft die Aktualisierungsreihenfolge und die Karenzschleifen.
- **Doku:** EVENTIDS, README, Versionshistorie und Manifest-ReleaseNotes aktualisiert; Deploy-Bundle 0.64.3 neu erzeugt.


## 0.64.2 – 2026-12-26

### Verbesserung

- Fortschrittsbalken: Die Statusmarker für Shutdown/Reboot (`{S}`/`{R}`) und Überspringen/Abbruch (`{n}`/`{c}`) verwenden geschweifte Klammern statt eckiger Klammern und stehen rechtsbündig im Balken mit je einem Leerzeichen links und rechts vom Marker (`Windows-Wartung [ca. 41%  |  Schritt 1/1: … Spiele aktualisieren {R} ]`) statt links in der Aktivitätszeile. Die Markierungslogik bleibt in `Get-MaintenanceProgressVisualStyle`; `Write-MaintenanceProgress` integriert den Marker über die bestehende Statusformatierung ohne neuen Parameter. In Windows PowerShell 5.1 und PowerShell 7 Classic steht der Marker als Fallback rechtsbündig am Ende der Statuszeile. Balkenbreiten und Farben bleiben erhalten; Tests, README, Manifest-ReleaseNotes und Deploy-Bundle 0.64.2 aktualisiert.

### Projektpflege

- **Tests:** Markerwerte, Positionierung und Markererhalt bei gekürzter Beschreibung im `WinMaintenance.Progress.Tests.ps1` angepasst und ergänzt.


## 0.64.1 – 2026-12-26

### Bugfix

- Ubisoft Connect: Ein erreichtes Zeitlimit protokolliert `Invoke-UbisoftConnectUpdate` jetzt zusaetzlich als Warnung (EventID 11005) im EventLog, analog zu Meta Horizon Link. Anlass war der Reallauf vom 25.12.2026, in dem das Zeitlimit nur im Tageslog stand.
- Windows Update: `Install-PendingWindowsUpdate` vermerkt eine fehlende PSWindowsUpdate-Installation als Teilueberspringung des Unterpunkts Windows-Updates (`Windows-Updates uebersprungen: PSWindowsUpdate fehlt`) in der Markerdatei des Schritts. Der neue private Helfer `Get-MaintenanceStepPartialSkip` liest den Grund; `Invoke-MaintenanceStep` nennt ihn in der Abschlusszeile (gelb statt gruen). Die reine Tageslog-Ausgabe lautet `Windows-Updates uebersprungen` (vorher `Windows Update uebersprungen`); EventID 12105 bleibt Warnung des Schritts 21. `Add-MaintenanceStepCompletionMarker` unterstuetzt dafuer `-Partial` und `-Reason`.
- ConPTY-Timeline: `Tools\ConPTY-Recorder.py` blendet reine TUI-Fortschrittsframes ueber `TimelineFilter` aus (Cursor speichern/wiederherstellen `ESC 7`/`ESC 8` und Vollbild mit ausgeblendetem Cursor `CSI ?25l`/`?25h`); regulaere Konsolenmeldungen bleiben erhalten, RawANSI bleibt der vollstaendige exakte Strom. Die OSC-Bereinigung ist nicht mehr gierig ueber mehrere Titel hinweg.

### Werkzeuge

- Aufzeichnung: `Start-RecordedRun.ps1` und `ConPTY-Recorder.py` unterstuetzen eine optionale Startgroesse (`-Columns`/`-Rows` oder `-RandomSize` mit 100–140 Spalten und 25–39 Zeilen je Aufruf; im `/rekorder`-Befehl `auto`, `SpaltenxZeilen` oder `Zufall`). Die Startgroesse bleibt aktiv, bis sich die Fenstergroesse tatsaechlich aendert; danach folgt die Pseudo-Konsole wieder dem Fenster. Der Recorder protokolliert Startgroesse und spaetere Resizes in der Timeline.

### Projektpflege

- **Tests:** Pester-Faelle fuer Ubisoft-Zeitlimit-Warnung 11005, Teilueberspringungs-Marker samt Rueckgabe, Windows-Updates-Logbezeichnung sowie einen synthetischen ConPTY-Lauf mit ausgeblendeten TUI-Frames und vollstaendigem RawANSI ergaenzt.
- **Doku:** EVENTIDS, README, AGENTS, Manifest-ReleaseNotes und Deploy-Bundle 0.64.1 aktualisiert.


## 0.64.0 – 2026-12-25

### Neues Feature

- Gemeinsame DPAPI-Secrets-Datei: Statt eines `.secrets`-Ordners mit getrennten Passwortdateien nutzt WinMaintenance künftig **eine** Textdatei `WinMaintenance.secrets` parallel zum aufrufenden Skript (Repo: `Scripts\WinMaintenance.secrets`, Bundle: `Deploy\WinMaintenance.secrets`). Format ohne JSON: eine Kopfzeile `# WinMaintenance.secrets | Erstellt: <Version>, <yyyy-MM-dd HH:mm:ss> | Geaendert: <Version>, <yyyy-MM-dd HH:mm:ss>` sowie je Geheimnis eine Zeile `schluessel=<DPAPI-Hex>` (z. B. `wsl`, `remote-linux-rpi3`, `remote-linux-rpi5`). Beim ersten Anlegen sind Erstellt und Geaendert identisch; spätere Schreibvorgänge behalten Erstellt bei, aktualisieren Geaendert und erhalten alle anderen Einträge. Der Parser toleriert eine fehlende oder defekte Kopfzeile und liest die Einträge weiter. Die Version stammt aus dem geladenen Modul bzw. Manifest (`ModuleVersion`, ohne `sf`).
- Neue private Helfer `Get-MaintenanceSecret`, `Set-MaintenanceSecret`, `ConvertFrom-MaintenanceSecretsText`, `ConvertTo-MaintenanceSecretsText` und `Get-MaintenanceModuleVersion`; die alten `Get-WslSudoPassword`/`Set-WslSudoPassword` entfallen. Das atomare Schreiben über einen gesperrten Staging-Ordner `WinMaintenance.secrets.staging` mit auf den aktuellen Benutzer beschränkter ACL bleibt erhalten.
- Umbenennungen: `Confirm-WslSudoCredential` und `Update-WslDistribution` nutzen `-SecretsFile` statt `-PasswordFile`; `Confirm-RemoteLinuxSudoCredential` und `Update-RemoteLinuxSystem` nutzen `-SecretsFile` statt `-CredentialDirectory`; die Gerätedefinition liefert `SecretName` (`remote-linux-rpi3`, `remote-linux-rpi5`) statt `CredentialFileName`. Das Einstiegsskript setzt `WINMAINTENANCE_SECRETS_FILE` statt `WINMAINTENANCE_SECRETS_DIR`; die Wrapper reichen die Variable an erhöhte und de-elevierte Kindprozesse weiter.

### Inkompatibel

- Keine Migration und kein Rückfall auf Altbestände unter `.secrets/`: bestehende Passwörter werden beim ersten Lauf einmalig neu abgefragt. Eine fehlende Secrets-Datei ist unkritisch (Komfort-Cache).
- `.gitignore` und `Build\Build-Deploy.ps1` schließen `WinMaintenance.secrets`, `WinMaintenance.secrets.staging` und Altbestände unter `.secrets/` aus Quell-Hash, Drift-Check, eingebettetem Modul und ZIP aus.

### Projektpflege

- **Tests:** neue Tests für Format/Parser, Kopfzeilenmetadaten, Erhalt anderer Einträge, ACL/Staging, fehlende Datei/Schlüssel, kein `.secrets`-Rückfall, Weitergabe an Kindprozesse, `.gitignore` und Deploy-Ausschluss; WSL- und Remote-Linux-Tests auf `WinMaintenance.secrets` umgestellt.
- **Doku:** README, AGENTS, EVENTIDS, Manifest-ReleaseNotes, Versionshistorie und Deploy-Bundle aktualisiert.

## 0.63.0 – 2026-12-25

### Neues Feature

- Farbige Fortschrittsbalken: Der globale Balken (`Windows-Wartung`) zeigt die Aktion nach Wartungsende (Shutdown Rot mit `[S]`, Reboot Orange mit `[R]`), der Einzelschrittbalken (`Hauptschritt #n`) das Überspringen/Auslassen des Schritts (`n` Orange `[n]`, `c` Rot `[c]`). In PowerShell 7 (Ansicht Minimal) wird jeder Balken per ANSI-Farbsequenz vor der Aktivität eingefärbt; in Windows PowerShell 5.1 und PowerShell 7 Classic färbt `Write-Progress` die gemeinsame Fläche über `$Host.PrivateData.ProgressForegroundColor`/`ProgressBackgroundColor` (Rot vor Orange), die Marker zeigen den Zustand an beiden Balken; Originalfarben werden wiederhergestellt. Neue private Helfer `Get-MaintenanceProgressVisualStyle`, `Format-MaintenanceProgressActivity` und `Set-MaintenanceProgressHostColor`; der gemeinsame Zustand (`powerActionState`, `skipState`, `abortState`) wird per Referenz an den Fortschrittszustand übergeben.

### Bugfix

- n/c gegenseitig exklusiv: `Update-TuiControlState` als gemeinsame Zustandsmaschine; ein `c` im Überspringmodus (Stufe 1) wechselt zum Abbruch, ein `n` im Abbruchmodus (Stufen 1 bis 3) zum Überspringen, jeweils frisch bei Stufe 1; `n` bei Abbruch Stufe 4 und `c` bei Überspringen Stufe 2 werden mit EventID 2015 abgelehnt. Schreibreihenfolge (alte Signaldatei 0, dann neue), Synchronisation und Vorrang des Abbruchs in `Test-MaintenanceAbortRequested` sowie Kindprozessbehandlung angepasst.
- Defender: `Invoke-DefenderMaintenance` erkennt eine bereits laufende Schnell- oder Vollprüfung über Start-/Endzeit aus `Get-MpComputerStatus` (`Get-DefenderRunningScanKind`) und wartet auf eine laufende Schnellprüfung (`Wait-DefenderScanCompletion`, Standard 4 Minuten, `-ExistingScanWaitMinutes`); eine laufende Vollprüfung oder abgelaufene Wartefrist überspringt den Schnellscan mit Warnung des Schritts 19 statt mit „Auf dem Gerät wird bereits eine Überprüfung ausgeführt“ (Exit-Code 19) zu scheitern. Anlass: Reallauf 25.12.2026, geplanter Defender-Scan startete 10:08:16, WinMaintenance um 10:10:30.
- Steam: `Stop-SteamClient` beendet die von WinMaintenance gestarteten Prozesse `steam` und `steamwebhelper` nach erfolglosem `-shutdown` zwangsweise und protokolliert dies; Anlass: Reallauf 25.12.2026 ließ Steam nach fehlgeschlagener Anmeldung ausgeblendet weiterlaufen.

### Projektpflege

- **Tests:** Farb-/Markerzuordnung, ANSI-/Classic-Farben, n/c-Wechsel und -Blockierung, Defender-Überlappung und Steam-Beenden.
- **Doku:** README, EVENTIDS, Versionshistorie und Deploy-Bundle aktualisiert.

## 0.62.1 – 2026-12-23

### Verbesserung

- Meta Horizon Link: `Invoke-MetaHorizonUpdate` uebergibt `-IoNoiseThresholdBytes 65536` an `Wait-GameLauncherIdle`, meldet ein erreichtes Zeitlimit als Warnung (EventID 11005) und beendet nur die von diesem Lauf gestarteten Prozesse einschliesslich `OVRServer_x64`. Anlass war das wiederholte 3-Minuten-Zeitlimit ohne Synchronisierung im Reallauf.

### Bugfix

- JackettService: Die Autostart-Definition erkennt zusaetzlich zum Run-Eintrag den Windows-Dienst `Jackett` (`C:\ProgramData\Jackett\JackettService.exe`). `Get-BloatwareDefinition` nennt dafuer `ServiceName` und `ServiceImageMatch`; `Get-BloatwareInstallation` liefert einen passenden, nicht bereits gestoppten und deaktivierten Dienst als Installation vom Typ `Service`. `Uninstall-BloatwareInstallation` stoppt ihn und setzt den Starttyp auf `Disabled`; ein bereits gestoppter Dienst wird nicht erneut gestoppt. `Remove-Bloatware` zaehlt deaktivierte Dienste nach der bearbeiteten Installationsart, auch wenn die Definition vom Typ `Autostart` ist; `Disable-BloatwareAutostart` bearbeitet den Dienst ebenfalls. Anlass war der Reallauf vom 23.12.2026, in dem JackettService trotz laufendem Dienst als nicht installiert uebersprungen wurde.
- Aktion-Abgeschlossen-Nachfrist: `Invoke-MaintenanceStep` protokolliert eine abgeschlossene Aktion, deren Schrittprozess noch aufraeumt, zunaechst nur im Tageslog. EventID 2002 (Warnung) und das Beenden des Prozessbaums erfolgen erst, wenn der Prozess nach Ablauf der 30-Sekunden-Nachfrist noch laeuft; normales Aufraeumen innerhalb der Nachfrist erzeugt keine EventLog-Warnung mehr. Tests fuer Dienst-Erkennung und -Deaktivierung, Meta-Horizon-Rauschen/Timeout/Aufraeumen und Nachfrist-Verhalten; README, EVENTIDS und Deploy-Bundle 0.62.1 aktualisiert.

## 0.62.0 – 2026-12-23

### Neues Feature

- Bloatware-Autostarts: `JackettService` (`C:\ProgramData\Jackett\JackettService.exe`) ist als `Autostart`-Eintrag in `Get-BloatwareDefinition` aufgenommen. `Disable-BloatwareAutostart` und `Remove-Bloatware` erhalten `-ExcludeName`, sodass nur die ausgewählten Autostart-Definitionen bearbeitet werden.
- TUI-Detaileinstellungen: In #3 ersetzen die beiden Autostart-Unterpunkte Java Auto Updater (jusched) und JackettService die bisherige Einzeloption `bloatAutostart`; Hinweis `Autostart · Autostart aus`, Standard jeweils an. Die summierende Unteroption „Bloatware-Autostarts deaktivieren“ auf dem Hauptbild zeigt bei Teilbelegung `[·]` hell/aktiv und schaltet mit der Leertaste `[·]` → `[ ]` → `[x]` → `[ ]` (bei Teilbelegung zuerst alle aus).

### Verbesserung

- **Inkompatibel:** Konfiguration und Skript: Schema mit 22 Schritten und 55 Detailoptionen (54 JSON-Felder); `bloatwareAutostartDisable` entfällt, `bloatwareJackettService` kommt hinzu, `bloatwareJavaAutoUpdater` ist nun Autostart-Unterpunkt. `-AllSteps` lässt die Autostart-Standardwerte unverändert; die optionalen Zusatz-Unteroptionen bleiben ohne `-IncludeAllOptions` aus. Tests für Erkennung, Summierung/Darstellung, Konfig-Roundtrip und Skriptverdrahtung; README, EVENTIDS und Deploy-Bundle aktualisiert.

## 0.61.0 – 2026-12-23

### Neues Feature

- PSScriptAnalyzer in Schritt 13 (`Update-CliTool`): Wird zusätzlich zu Pester je Engine (Windows PowerShell 5.1 und PowerShell 7, sofern die Engine vorhanden ist) im Benutzerkontext über die PowerShell Gallery aktualisiert, aber nur, wenn PSScriptAnalyzer in der jeweiligen Engine bereits installiert ist. Fehlt er, wird nichts installiert und das Log meldet `nicht installiert` mit Installationshinweis. Nur bei einer neueren stabilen Gallery-Fassung läuft `Install-Module -Name PSScriptAnalyzer -RequiredVersion <Version> -Scope CurrentUser -Force -AllowClobber`; anschließend prüft `Test-PSScriptAnalyzerModuleLoad` die neue Version in einem eigenen Prozess, bei Fehlschlag wird sie wieder entfernt. Ergebniszeilen je Engine z. B. `PSScriptAnalyzer (PowerShell 7): bereits aktuell (1.25.0)` oder `PSScriptAnalyzer (Windows PowerShell 5.1): 1.24.0 -> 1.25.0 aktualisiert`.
- Umsetzung: Neue private Helfer `Update-PSScriptAnalyzerModule`, `Test-PSScriptAnalyzerModuleLoad` und `Invoke-PSScriptAnalyzerUpdateInOtherEngine`; `Update-CliTool` erhält `-SkipPSScriptAnalyzer` und aktualisiert nur ohne `-Name`. Neue Detaileinstellung `cliPSScriptAnalyzer` (Label `PSScriptAnalyzer`, Standard an), im Wartungsskript verdrahtet und in den TUI-Hinweisen ergänzt. Konfigurationsschema jetzt 22 Schritte und 55 Detailoptionen (54 JSON-Felder).

### Projektpflege

- **Tests:** neue PSScriptAnalyzer-Update-Tests (fehlt, aktuell, älter/neuer, Gallery-/Installationsfehler, Rollback, WhatIf, Integrationstest-Schalter); CLI-Tool-, Detailoptions-, TUI- und ActionPrelude-Tests sowie Integrationshelfer (`WINMAINTENANCE_TEST_NO_SCRIPTANALYZER_UPDATE=1`) angepasst.
- **Doku:** README, EVENTIDS, AGENTS, AUTHORS und Manifest-ReleaseNotes aktualisiert.

## 0.60.0 – 2026-12-21

### Neues Feature

- Neue Unteroption **„Neustart Remote-Geräte“** (`remoteLinuxRebootForce`, Standard aus) beim Punkt `Remote Linux aktualisieren`: in den Detaileinstellungen und zugleich als frei auswählbare Unteroption auf dem Hauptbild (rechte Spalte) schaltbar. `Update-RemoteLinuxSystem` erhält `-ForceReboot` und startet jedes in den Detaileinstellungen ausgewählte Gerät nach erfolgreicher Aktualisierung unabhängig vom Neustartbedarf neu; sind beide Neustartoptionen aktiv, erfolgt nur ein Neustart je Gerät. Gekoppelt an den aktiven Hauptpunkt; Deaktivieren setzt die Option zurück. Konfigurationsschema jetzt 22 Schritte und 54 Detailoptionen (53 JSON-Felder); Tests für Hauptbild, Detailseite, Konfig-Roundtrip und erzwungenen Neustart ergänzt. Realtest auf einem Remote-Linux-Gerät: Update mit `Neustart erforderlich: nein`, danach erzwungener Neustart und bestätigte neue Boot-ID.

## 0.59.1 – 2026-12-21

### Verbesserung

- TUI-Bezeichnung: Der Schritt 17 heißt in TUI, Konsole, Log und Dokumentation jetzt kurz `Remote Linux aktualisieren` (vorher `Remote Linux Systeme aktualisieren`). Position, Exit-Code und EventIDs bleiben unverändert.
- Remote-Linux-Log bereinigt: Gerätenamen werden in sudo-Meldungen und der Vorabprüfung nicht mehr doppelt genannt; der nicht ausgewertete Marker `HEADERS_ALREADY_INSTALLED` entfällt, Boot-ID und Neustartbedarf stehen als `Boot-ID: …` und `Neustart erforderlich: ja/nein` im Log, die Abschlusszeile lautet `Remote Linux: …`. Anlass war die Auswertung des Reallaufs 0.59.0 vom 21.12.2026.
- **Inkompatibel:** Konfigurations-JSON ohne Rückwärtskompatibilität: TUI und Wartungsskript prüfen beim Laden das vollständige aktuelle Schema (alle 22 Schritte und alle 52 Detailoptionen). Ungültige, unvollständige oder veraltete JSON-Dateien werden verworfen; die TUI zeigt einen kurzen Hinweis in der Hinweiszeile, das Skript schreibt den Hinweis in Konsole und Vorabprotokoll und verwendet die Standardwerte. Entfernt wurden die Legacy-Umdeutung der Schritt-Id `Steam`, das Ignorieren des alten DevCache-Schalters, das Ergänzen fehlender Schlüssel und doppelte Basisblöcke im Export. Tests decken ungültige, unvollständige und alte Konfigurationen ab.

## 0.59.0 – 2026-12-21

### Neues Feature

- Remote Linux Systeme aktualisieren: Neuer Wartungsschritt 17 unmittelbar nach Ubuntu-Update (WSL) und in der TUI an derselben Position. Die öffentliche Funktion `Update-RemoteLinuxSystem` aktualisiert die konfigurierten Geräte über ihre SSH-Aliase per `apt-get update`, Header-Pflege, `apt-get full-upgrade` (noninteractive, bestehende Konfigurationen bleiben), `apt-get autoremove` und `apt-get autoclean`. Ein nicht erreichbares Gerät oder eine belegte Paketverwaltung wird mit Warnung übersprungen; die übrigen Geräte laufen weiter; Fehler führen zu Exit-Code 17.
- Header-Pflege analog `update_linux_headers.sh`: `linux-headers-$(uname -r)` und passendes Metapaket (aus der Kernel-Kennung abgeleitet, z. B. `linux-headers-rpi-v8`, `linux-headers-rpi-2712` bzw. `+rpt-<flavour>`; generisches Debian: `linux-headers-<Architektur>`). Sind die Header des laufenden Kernels bereits installiert und ist `/lib/modules/<Kernel>/build/Makefile` vorhanden, werden sie nicht erneut installiert; nur ein fehlendes Metapaket wird ergänzt. Nach erfolgreicher Prüfung werden installierte `linux-headers-*`/`linux-kbuild-*`-Pakete mit älterer Paketversion als der laufende Kernel entfernt; Metapakete bleiben unangetastet, danach erneute Prüfung des build-Symlinks.
- Zugang und Geheimnisse: `Confirm-RemoteLinuxSudoCredential` prüft SSH-Verbindung und NOPASSWD oder ein DPAPI-verschlüsseltes sudo-Passwort in `.secrets/`. Passwort und Skript gehen ausschließlich über die Standardeingabe an `ssh.exe` und werden nie protokolliert. Detailoptionen für die Geräteauswahl, `remoteLinuxReboot` (aus; Neustart bei neuerem Kernel oder `/var/run/reboot-required`, Bestätigung über Boot-ID) und neuer Schalter `-SkipRemoteLinuxUpdate`.

### Verbesserung

- **Inkompatibel:** Reihenfolge und Nummern: Da der Schritt im Ablauf exakt an seiner TUI-Position nach WSL eingefügt ist, rücken Defragmentierung (18), Defender (19), Spybot (20), Windows Update (21) und Microsoft Store (22) samt Exit-Codes und EventID-Blöcken nach; die Zusammenfassung ist Position 23. `EVENTIDS.md`, README, Manifest (0.59.0) und Tests entsprechend aktualisiert.

## 0.58.1 – 2026-12-20

### Bugfix

- Epic Games Launcher (EGLv2) beenden: Der neue Rust/Tauri-Launcher bleibt nach der Update-Prüfung als Tray-Anwendung aktiv und erzeugt im Hintergrund alle 10–60 s wenige Bytes E/A. `Wait-GameLauncherIdle` ignoriert diese Hintergrund-E/A für Epic über `-IoNoiseThresholdBytes 65536` (64 KiB je 10-s-Abtastintervall), sodass die Wartezeit nach der Mindestlaufzeit und ruhiger Phase endet statt ins 3-Minuten-Zeitlimit zu laufen. `Stop-StartedProcess` beendet die selbst gestarteten Prozesse auch nach einem Zeitlimit zwangsweise per `taskkill /PID <id> /T /F` samt Kindprozessen (WebView2); die Karenzzeit wird nur noch abgewartet, wenn `CloseMainWindow` Erfolg meldete, und nach dem Beenden wird bis zu 6 s auf das Entfernen aus der Prozessliste gewartet. Tests für Hintergrund-E/A und Erzwingung nach Zeitlimit; README, Manifest und Deploy-Bundle aktualisiert.
- Anlass: Der neue Epic Launcher lief nach dem Reallauf vom 20.12.2026 weiter; er blieb im Timeout-Zweig mit `GracefulOnly` stehen, weil das ausgeblendete Fenster kein `CloseMainWindow` zuließ.

## 0.58.0 – 2026-12-20

### Neues Feature

- TUI-Detaileinstellungen (Design D): Das Hauptbild erhält eine Spalte `Details` mit `›` für 12 feinkonfigurierbare Punkte (#1, #3, #4, #5, #7, #9, #10, #11, #15, #16, #17, #18); #2, #6, #8, #12, #13 und #14 haben weder Link noch Detailseite. Der Linkmarker ist nur in der ausgewählten Zeile unterstrichen. `Bild↓` öffnet die **Detaileinstellungen** des markierten Punktes (sonst Statusmeldung), `Bild↑` kehrt zurück; `Bild↓` springt dort zum nächsten feinkonfigurierbaren Punkt. `Ende` (gedrückt halten) blendet rechts einen Detailblock eine Zeile unter der Überschrift `Hinweis / Kontext` ein; die Hinweise unter der Liste nutzen die volle Bildschirmbreite.
- Aufgefächerte Einstellungen (50 Optionen): #3 listet 17 Bloatware-Programme einzeln plus Autostarts; #5 MiKTeX-Paketdatenbank, Pakete, FNDB und LyX-Update; #7 Steam, Ubisoft Connect, Epic Games Launcher, Knossos.NET, Meta Horizon Link und Rai Pal; #10 opencode, opencode-Plugins, OpenSpec, llmfit, pi, pi-Erweiterungen, Pester, JDownloader 2, BleachBit (winapp2.ini) und OCCT; #15 Definitions-Update und Defender-Schnellscan getrennt; #16 Definitionen-/Programmupdate und System-Scan entkoppelt – der System-Scan aktiviert das Update als Vorschlag, danach bleibt es frei abwählbar. SFC 2 und Entwickler-Caches sind als `sfcSecondPass`/`devCache` mit `auto`/`on`/`off` gespeichert. Punkt 18 (Update-Cache) ist isoliert schaltbar, wird beim Abwählen von Windows Update aber mit abgewählt.
- Schrittfunktionen und Konfiguration: `Remove-Bloatware -ExcludeName`, `Update-MikTexPackage` (`-SkipPackageDatabase/-SkipPackages/-SkipFndb/-SkipLyX`), `Update-GameLauncher` (Skip-Schalter je Anbieter), `Update-CliTool` (Skip-Schalter je Werkzeug/Pester/Zusatzwerkzeug) und `Invoke-DefenderMaintenance` (`-SkipSignatureUpdate/-SkipQuickScan`); das Wartungsskript liest die neuen JSON-Felder und führt z. B. den Update-Cache auch isoliert bei abgewähltem Windows Update aus. Neue Pester-Tests für Detaileinstellungen, Navigation, Detailblock, Konfig-Roundtrip und alle Skip-Schalter; `-AllSteps` behält die Standardwerte der Detaileinstellungen, nur die bisherigen optionalen Zusatz-Unteroptionen bleiben ohne `-IncludeAllOptions` aus (mit Integrationstest abgesichert).

## 0.57.1 – 2026-12-19

### Verbesserung

- Konfigurationsaktionen ohne Modulimport: `-ConfigAction` (und die Prüfung von `-IncludeAllOptions`) werden vor dem Laden des Moduls behandelt. Erfolgreiche Aktionen `Reset`/`Backup`/`Swap` beenden das Skript ohne die 232 Moduldateien zu importieren; nur `Write-CommandLineError` importiert das Modul für die EventID-2012-Protokollierung bei Fehlern nach. Die Funktion und die Exit-Codes bleiben unverändert; auch manuelle `-ConfigAction`-Aufrufe starten schneller.
- ArtCraft-Nachprüfung nur bei Erfolg: `Update-ArtCraftApplication` fragt die installierte Version nach dem Installationslauf nur noch für Ergebnisse mit Erfolgs-Exit-Code 0/1641/3010 ab und wartet nur für diese bis zu fünfmal im 3-Sekunden-Abstand. Übersprungene (1618) und fehlgeschlagene Ergebnisse erhalten wie bisher ihre Logzeile und Zählung, sparen aber die wirkungslose 12-Sekunden-Warteschleife. Der 1618-Test sinkt von rund 12 s auf unter 1 s.

### Projektpflege

- **Tests:** Aufteilung und Sandbox-Wiederverwendung in Tests: `WinMaintenance.Integration.RepairSequence.Tests.ps1` enthält nur noch das SFC-Szenario; das DISM-Szenario liegt in `WinMaintenance.Integration.DismRepairSequence.Tests.ps1` und kann parallel laufen. `WinMaintenance.CommandLine.Tests.ps1` legt den Modul-Sandkasten einmalig an, setzt die Konfigurationsdateien je Test zurück und räumt ihn im `AfterAll` auf, statt ihn 15-mal zu kopieren.
- **Tests:** Messung: `CommandLine.Tests.ps1` 71,4/82,7 s → 44,5/53,1 s, `ArtCraft.Tests.ps1` 28,8/29,8 s → 17,6/19,2 s (PowerShell 5.1/7, Prototyp); die beiden RepairSequence-Szenarien brauchen einzeln 16 s und laufen parallel. Tests: 1063/1063 in beiden Engines, PSScriptAnalyzer 0 Befunde, Deploy-Bundle 0.57.1 und Drift-Check aktuell.

## 0.57.0 – 2026-12-19

### Verbesserung

- Lauf-Sperre: `WinMaintenance_active.json` wird jetzt atomar nach der UAC-Erhöhung und vor den Vorabprüfungen sowie dem Öffnen des TUI erworben (der frühe Vorab-Check vor UAC bleibt). Eine zweite Instanz erkennt den aktiven Lauf damit schon vor dem TUI; im reinen Konfigurationsmodus bleibt das TUI wie bisher ohne Startmöglichkeit offen. Das temporäre Arbeitsverzeichnis und die Signale entstehen weiterhin erst nach den Vorabprüfungen unmittelbar vor dem eigentlichen Lauf.
- TUI-Verfügbarkeit: Nicht verfügbare Auswahlpunkte werden wieder ausgegraut, als abgewählt dargestellt und nicht umgeschaltet (u. a. SFC/DISM/WinSxS bei aktivem Windows-Servicing, erhöhte Schritte und Unteroptionen ohne UAC-Freigabe, WSL ohne apt-Distribution oder gültiges Passwort). Unteroptionen sind nur bedienbar, wenn Hauptpunkt und Rechtebedarf es zulassen; im reinen Konfigurationsmodus eines parallelen Laufs bleiben alle Punkte wie beabsichtigt änderbar.
- TUI-Reihenfolge und Entwickler-Caches: „Entwickler-Caches leeren“ hat keinen eigenen TUI-Eintrag mehr, sondern ist als Unteroption an die Datenträgerbereinigung gekoppelt und läuft automatisch mit, sobald diese aktiv ist (als eigener Ausführungsschritt 15 in der Konfiguration erhalten; ohne UAC-Freigabe bleibt er wie die Datenträgerbereinigung aus). Java-Updates steht vor MiKTeX/LaTeX, die DISM WinSxS-Bereinigung vor Ubuntu-Update (WSL), Microsoft Store Updates vor Windows Update.

### Projektpflege

- **Tests:** frühe Lauf-Sperre vor Vorabprüfungen/TUI, gesperrte Auswahl und Unteroptionen, WSL-Sperre bei F5, Kopplung der Entwickler-Caches an die Datenträgerbereinigung samt Konfigurations-Roundtrip sowie die neue TUI-Reihenfolge ohne Entwickler-Caches-Eintrag.
- **Doku:** README, Manifest-ReleaseNotes und Deploy-Bundle aktualisiert.

## 0.56.0 – 2026-12-17

### Verbesserung

- Diagnose: `Get-MaintenanceProcessSnapshot` nennt zusätzlich CPU-Gesamtzeit und Threadanzahl; das Diagnose-Paket enthält `setupcln-log.txt` mit den letzten 200 Zeilen aus `setupact.log` zur Auswertung des cleanmgr-Fortschritts je Laufwerk.

### Bugfix

- Epic-Games-Launcher EGLv2: `Get-EpicGamesLauncherInstallation` prüft zusätzlich `EpicGamesLauncher.exe` direkt im Installationsordner und fällt ohne Registry-Eintrag auf `%LOCALAPPDATA%\Epic Games\Launcher` zurück; die alten `Portal\Binaries\Win64`-Pfade bleiben unterstützt. `Get-EpicStagedLauncherVersion` liest sowohl den neuen direkten Staged-Pfad als auch den alten Portal-Pfad und wählt die höhere Version. Anlass: Der auf 0.136.1 aktualisierte Per-User-Launcher wurde am 16./17.12. als „nicht installiert“ übersprungen.
- cleanmgr-Fensterhänger: Während `cleanmgr /sagerun:1` sendet ein Hintergrund-Timer alle 2 Sekunden `WM_MOUSEMOVE` und ein `RedrawWindow` an die Top-Level-Fenster von `cleanmgr`, um dem bekannten Hänger am Fortschrittsfenster vorzubeugen. Das Log nennt Impulse und Fensteraufrufe (`cleanmgr-Fenster: …`); der Watchdog bleibt unverändert.

### Projektpflege

- **Tests:** neue Fälle für das EGLv2-Layout, den benutzerlokalen Fallback, beide Staged-Pfade, den Fenster-Impulsgeber samt Logzeile und die zusätzliche Diagnosedatei.

## 0.55.0 – 2026-12-16

### Bugfix

- OCCT-Zählung: `Update-Occt` liefert ein Ergebnisobjekt (`aktualisiert`, `bereits aktuell`, `uebersprungen`, `abgebrochen`), das `Update-CliTool` wie ein reguläres CLI-Werkzeug in der Abschlusszeile `CLI-Tools: X aktualisiert, Y bereits aktuell, Z übersprungen, W fehlgeschlagen` mitzählt. Im erhöhten Vollauf übergibt der de-elevierte Kindprozess seine Zähler per JSON-Datei an den Elternprozess; die Zeile erscheint erst nach OCCT. Der Startabschnitt des Schritts wird im Elternprozess zusammen mit dem Schrittmarker geschrieben, sodass Log-Zeitstempel und Dauer zum EventLog passen.
- winget-Codepage: `Write-NativeCommandOutput` erhält einen optionalen `-OutputEncoding`-Schalter; alle winget-Aufrufe in VirtualBox, Java und den Store-fremden Anwendungen dekodieren die UTF-8-Ausgabe damit auch unter Windows PowerShell 5.1 ohne Mojibake (`verfügbar` statt `verf├╝gbar`).
- Lauf-Sperre: `Exit-MaintenanceRunLock` entfernt `WinMaintenance_active.json` nach dem Schließen des exklusiven Dateihandles; der Lock bleibt weiterhin ausschließlich das offene Handle, ein nicht erworbenes Lock-Objekt löscht keine aktive Datei.

### Projektpflege

- **Werkzeuge:** Recorder und Rechtekontext: `Tools\Start-RecordedRun.ps1` prüft die Erhöhung der Start-Shell und startet WinMaintenance in einer nicht erhöhten Shell zwingend mit `-SkipElevation` (ohne doppelten Schalter, falls bereits übergeben). Damit löst WinMaintenance keinen UAC-Selbstneustart in einer eigenen Shell aus; der gesamte Lauf bleibt im ConPTY-Mitschnitt sichtbar.
- **Tests:** neue und angepasste Fälle für Recorder-DryRun/Schalter, OCCT-Ergebnis und Zählung inklusive Kindprozess-Zählerdatei, UTF-8-Dekodierung und winget-Aufrufer sowie Aufräumen der Sperrdatei.

## 0.54.0 – 2026-12-16

### Neues Feature

- OCCT in Schritt 13: Neue öffentliche Funktion `Update-Occt` läuft als Unterpunkt von „CLI-Tools aktualisieren“ (mit `Update-CliTool -IncludeCompanionTools`, nach JDownloader und BleachBit). `Get-OcctInstallation` erkennt `OCCT.exe` samt `OCCT.config.json` (Standard `Program Files\Zubehoer`); `Get-OcctRelease` liest die neueste Version, Download-URL, SHA-256 und das Release-Datum aus dem winget-Manifest `OCBase.OCCT.Personal`.
- Vergleich und Austausch: Die Portable-EXE trägt keine auswertbare Dateiversion, daher wird der SHA-256 der vorhandenen `OCCT.exe` mit der Prüfsumme der neuesten Fassung verglichen. Bei Bedarf wird die offizielle Portable-EXE geladen, SHA-256 und Authenticode-Signatur von OCBASE geprüft und nur `OCCT.exe` ersetzt; `OCCT.config.json` bleibt unverändert. Die bisherige EXE wird gesichert und bei einem Fehler zurückgeschrieben.
- Kontexte und Fehler: Laufendes OCCT (`OCCT`/`OCCTGUI`) führt zum Überspringen; fehlende Installation, Release- oder Downloadfehler warnen als übersprungen (EventID 11305), Prüfsummen- und Signaturfehler sind Fehler (EventID 11306). Im erhöhten Vollauf liegen Start/Abschluss des Schritts und OCCT beim Elternprozess, während der de-elevierte Kindprozess CLI-Werkzeuge, Pester, JDownloader und BleachBit erledigt. Direkte nicht erhöhte Aufrufe nutzen einmalig `Invoke-ElevatedCommand`; `-RestrictedMode` überspringt Updates unter Program Files ohne UAC und Download.

### Projektpflege

- **Tests:** neue Fälle für Installation, Release-Auswahl (inkl. numerischer Sortierung), laufendes OCCT, bereits aktuell per SHA-256, Download/Austausch mit erhaltener Konfiguration, falsche Prüfsumme, ungültige Signatur, eingeschränkten Modus, Selbst-Erhöhung, Release-Fehler sowie die geänderte Schrittfolge in `Update-CliTool` und im Integrationstest.

## 0.53.0 – 2026-12-16

### Neues Feature

- Adaptives Budget: `Get-SteamRemainingDownloadSize`, `Get-SteamAdaptiveTimeout` und `Get-GameLauncherAdaptiveTimeout` bilden die Restmenge aus `BytesToDownload − BytesDownloaded` und erhöhen Steam auf `max(9, 4 + 5 × angefangene GB Restdownload)` sowie das Gesamtbudget auf `max(29, Steam-Minuten + 20)` – ohne Sicherheitsobergrenze. Das Hauptskript setzt das erhöhte Budget vor dem Schritt für den äußeren Watchdog und die innere Wartezeit und protokolliert Restmenge und Budget. Beispiel: 1,80 GB Restdownload ergeben 14 Steam- und 34 Gesamtminuten, 5,39 GB ergeben 34 Steam- und 54 Gesamtminuten.
- Steam-Aktivierung: `Enable-SteamPendingDownload` entfernt bei ausstehenden Updates vor dem Steam-Start das Pause-Bit 512 aus `StateFlags` und setzt eine in der Zukunft liegende `ScheduledAutoUpdate`-Planung auf 0; danach stößt `Update-SteamClient` wie bisher `steam://validate/<AppID>` an. Pausierte und zurückgestellte Downloads gelten nicht mehr vorab als übersprungen; bleibt ein Update nach dem Anstoß erneut zurückgestellt, greift weiterhin die Warnung als Rückfall.

### Verbesserung

- Steam-Zeitbudget: Der Standardanteil sinkt von 20 auf 9 Minuten, der Standard-Watchdog von „Spiele aktualisieren“ von 40 auf 29 Minuten (Ubisoft, Epic, Knossos.NET, Meta Horizon Link und Rai Pal je 3 Minuten, 5 Minuten Reserve). Die gespeicherten Konfigurationen `Scripts\WinMaintenance.json` und `Deploy\WinMaintenance.json` stehen ebenfalls auf 29 Minuten.

### Projektpflege

- **Tests:** neue Fälle für Restmengenberechnung, adaptive Formel ohne Obergrenze, Budgeterhöhung 29→34/54, laufendes Spiel/Steam, Manifest-Aktivierung für Pause/Zukunft sowie geänderte Standardwerte.
- **Doku:** README, Manifest-ReleaseNotes und Deploy-Bundle aktualisiert.

## 0.52.0 – 2026-12-16

### Neues Feature

- Paralleler Lauf: Lauf-Sperre `%USERPROFILE%\WinMaintenance_active.json` mit exklusivem Dateihandle, Startzeit, Prozess-ID und Modus. Eine zweite Instanz meldet `Die vor x Minuten gestartete Vollwartung ist noch aktiv.`, öffnet interaktiv das TUI im reinen Konfigurationsmodus (kein Countdown, keine UAC-/WSL-Passwortabfrage, F2 speichert, Enter gesperrt) und endet nicht-interaktiv mit Exit-Code 95. Die Sperre wird atomar vor Temp-Verzeichnis und Signalen erworben und am Laufende freigegeben.

### Verbesserung

- TUI: Auswahlpunkte und Unteroptionen bleiben auch bei aktivem Windows-Servicing, fehlender UAC-Freigabe und fehlendem WSL-Passwort vollständig bearbeitbar; Einschränkungen setzt das Hauptskript erst beim Start durch. Der Servicing-Hinweis ist auf zwei Zeilen gekürzt (`Windows-Servicing ist aktiv: SFC ScanNow und DISM sind deaktiviert, ebenso die WinSxS-Bereinigung.` plus Grund/Neustarthinweis).
- **Inkompatibel:** Schrittfolge neu geordnet: 1 SFC, 2 DISM, 3 SFC 2, 4 Chocolatey, 5 Bloatware, 6 WinSxS, 7 MiKTeX/LaTeX, 8 Java, 9 ArtCraft, 10 Spiele, 11 VirtualBox, 12 Conda, 13 CLI-Tools/JDownloader/BleachBit, 14 Datenträgerbereinigung, 15 Entwickler-Caches, 16 WSL, 17 Defragmentierung, 18 Defender, 19 Spybot, 20 Windows Update, 21 Microsoft Store. Exit-Codes, EventID-Bereiche, Teil-Exit-Codes und Dokumentation wurden mitgezogen.
- Epic Games Launcher: `Invoke-EpicGamesLauncherUpdate` liest die Launcher-Version nach der Wartezeit erneut, meldet Launcher-Selbstupdates und erkennt ein bereitgestelltes, noch nicht aktives Update über `Get-EpicStagedLauncherVersion` (`Update auf <Version> bereitgestellt; wird beim naechsten Start aktiv.`).

### Projektpflege

- **Tests:** Lauf-Sperre und parallele Erkennung, TUI-Konfigurationsmodus mit gesperrtem Enter/F2, Freigabe der Auswahlpunkte, zweizeilige Servicing-Warnung, neue Schrittfolge sowie Epic-Launcher-Selbstupdate und bereitgestelltes Update.

## 0.51.1 – 2026-12-15

### Bugfix

- Eingeschränkter Modus ohne UAC: `Update-GameLauncher` und `Update-MikTexPackage` erhalten den internen Schalter `-RestrictedMode`; das Hauptskript reicht `$script:restrictedMode` in den Aktionen weiter.
- Rai Pal: Benötigt ein verfügbares Programm-Update unter `Program Files` Administratorrechte, wird es im eingeschränkten Modus nicht mehr heruntergeladen und ohne UAC-Abfrage mit Warnung (EventID 11205) übersprungen. Rai Pal startet trotzdem mit der installierten Version für Datenbasis und Spielescan.
- LyX: Liegt die Installation außerhalb des Benutzerprofils und wäre eine Erhöhung nötig, wird das Update im eingeschränkten Modus vor dem Download mit Warnung (EventID 10905) übersprungen; ein MiKTeX-Benutzer-Setup bleibt ohne UAC nutzbar.

### Projektpflege

- **Tests:** neue Fälle für RestrictedMode in Rai Pal (kein Download, Warnung, Scan läuft weiter) und LyX (kein Download/UAC, Warnung in Schritt 9) sowie Verdrahtung im Hauptskript.

## 0.51.0 – 2026-12-14

### Neues Feature

- LyX in Schritt 9: `Update-MikTexPackage` behandelt LyX als letzten Unterpunkt (Teil-Bit 8). `Get-LyXInstallation` liest Registry-Eintrag und `bin\LyX.exe` (Rückfall `C:\LaTeX\LyX`), `Get-LyXRelease` die aktuelle Version und den 64-Bit-Installer von `lyx.org/Download`. `Invoke-LyXUpdate` vergleicht die Versionen, lädt bei Bedarf ins temporäre Arbeitsverzeichnis, protokolliert Größe, SHA-256 und Signaturstatus und installiert still mit `/S /D=<Installationsordner>` (außerhalb des Benutzerprofils erhöht). Laufendes LyX, fehlendes Netz und fehlende Installation gelten als übersprungen; Setupfehler scheitern mit Bit 8. Watchdog von Schritt 9 steigt von 5 auf 15 Minuten.
- Meta Horizon Link in Schritt 12: Neuer Anbieter zwischen Knossos.NET und Rai Pal. `Get-MetaHorizonInstallation` erkennt die Installation über Registry oder `Program Files\Meta Horizon`; `Get-MetaHorizonCoreState` liest `Manifests\oculus-client.json` (Rückfall `version`), `Get-MetaHorizonLibraryApplication` die Anwendungsmanifeste unter `Software\Manifests\*.json`, `Get-MetaHorizonRunningProcess` auch Spiele unter `Software\Software`. `Invoke-MetaHorizonUpdate` startet `Client.exe` versteckt, wartet mit `Wait-GameLauncherIdle -HideWindows` auf die Synchronisierung und vergleicht Kern- und App-Versionen vor/nach dem Lauf; nur selbst gestartete Prozesse werden beendet.

### Verbesserung

- Zeitplan und Teil-Codes: `Get-GameLauncherTimeoutPlan` verteilt auf fünf Neben-Anbieter (bei 40 Minuten je 3 Minuten und 5 Minuten Reserve). Teil-Bits: Steam 1, Ubisoft 2, Epic 4, Knossos.NET 8, Meta Horizon Link 16, Rai Pal 32. EVENTIDS.md, README, Manifest-ReleaseNotes und Tests entsprechend angepasst.

## 0.50.0 – 2026-12-14

### Neues Feature

- Temporäres Arbeitsverzeichnis: Das Hauptskript legt parallel zu `WinMaintenance.json` und `.secrets` das Verzeichnis `temp_WinMaintenance` an und legt alle temporären Dateien des Laufs darin ab (Signale, Staging- und Diagnoseordner, Kontext-Wrapper, Hilfsskripte, Downloads und Ausgabedateien). Am Laufende entfernt es das Verzeichnis vollständig, auch bei Abbruch oder Fehler. Lässt es sich am Skriptort nicht anlegen, wird `temp_WinMaintenance` im systemeigenen Temp-Verzeichnis verwendet. Kindprozesse erhalten den Pfad über `WINMAINTENANCE_TEMP_ROOT`; die Temp-Bereinigung nimmt das Verzeichnis aus.

### Verbesserung

- Bloatware/PowerShell 2.0: `Get-BloatwareOptionalFeatureState` liest den tatsächlichen Feature-Zustand über `Win32_OptionalFeature` (CIM) und cached ihn. Das Restpaket `Microsoft-Windows-PowerShell-V2-Client-Package` täuscht die CBS-Vorprüfung nicht mehr; DISM bleibt nur als Rückfall, wenn CIM nicht antwortet. Die Prüfung sinkt von rund 4:24 Minuten auf wenige Sekunden.

### Bugfix

- Ereignisabgleich: `Invoke-MaintenanceStep` schreibt bei einem Kindprozess-Exit ungleich 0 das Gescheitert-Ereignis des Schritts (z. B. `11203` für Spiele aktualisieren) ins EventLog. Bisher fehlte dieses Ereignis, weil nur der Watchdog-Zweig es erzeugte.

### Projektpflege

- **Tests:** Arbeitsverzeichnis (Anlage, Fallback, vollständiges Löschen, Staging/Wrapper darin), CIM-Feature-Zustand mit Cache und Rückfall, Failed-Ereignis im Elternzweig sowie Integrationstest auf entferntes `temp_WinMaintenance`.

## 0.49.1 – 2026-12-14

### Verbesserung

- Optionale Log-Bereinigung: `Remove-MaintenanceLogArchive` erfasst die Aufzeichnungen der beiden Pfade. Eine Aufzeichnung, die noch geschrieben wird (geöffnet oder in den letzten zehn Minuten geändert), zählt als übersprungen statt als Fehler und bleibt erhalten; das Ergebnis nennt `RemovedRecording` und `Skipped`. Anlass: Mit der neuen Ablage hätte die Bereinigung sonst die eigene Aufzeichnung zu löschen versucht und eine Warnung (EventID 2011) erzeugt.

### Projektpflege

- **Werkzeuge:** Aufzeichnungen neben dem Tageslog: `Tools\Start-RecordedRun.ps1` und `Tools\ConPTY-Recorder.py` schreiben ihre Dateien in das Benutzerprofil statt nach `Reports\` und nennen sie `WinMaintenance-ConPTY_<Stempel>.log`, `WinMaintenance-ConPTY-RawANSI_<Stempel>.log` bzw. `WinMaintenance-Mitschnitt-{Console,StdOut,StdErr,Metadaten}_<Stempel>.log`. Der Stempel folgt dem Tageslog (Minute), bei Kollision mit Sekunden und Zähler.
- **Doku:** README und Hilfe von `Invoke-DiskCleanup` beschreiben die erweiterten Muster und den Umgang mit geöffneten Aufzeichnungen.

## 0.49.0 – 2026-12-14

### Neues Feature

- Neuer Schalter `-TestServicing` (eigenes ParameterSet, optional `-Json`, `-ActivityWindowMinutes`): führt nur die Erkennung aus, ohne TUI, Konfiguration, UAC, Logdatei oder EventLog. Exit 0 = frei, 91 = Sperre aktiv, 90 = Prüfung nicht möglich; in `EVENTIDS.md` dokumentiert.

### Verbesserung

- Engine: Keine bevorzugte PowerShell-Version mehr. Die beim Aufruf verwendete Engine bleibt für den gesamten Lauf erhalten, auch für den UAC-Neustart, die De-Elevierung und alle Kindprozesse. Der Engine-Neustart-Block und `Get-PreferredPowerShellExecutable` entfallen; `Get-CurrentPowerShellExecutable` beschreibt die laufende Engine.
- Secrets: `.secrets` liegt neben der `WinMaintenance.json` (`Scripts\.secrets` im Repo, `Deploy\.secrets` im Bundle). Das Einstiegsskript setzt `WINMAINTENANCE_SECRETS_DIR`; die Wrapper geben sie an erhöhte und de-elevierte Kindprozesse weiter.
- Protokollierung: Defender und Store schreiben äußere Start- und Abschlussmarker im Tageslog. Übersprungene Schritte erzeugen ein Ereignis im Schrittblock; die Zusammenfassung nennt zusätzlich „Ausgeführt“ und „übersprungen“.
- Diagnose: `schritt-ausgabe.txt` wird ohne Standardausgabe mit dem Schrittabschnitt aus dem Tageslog gefüllt. Neu sind `servicing.txt` sowie Auszüge aus `dism.log` und `CBS.log`.

### Bugfix

- Servicing-Erkennung: `Get-ServicingState` verlangt für eine Sperre einen Aktivitätsbeleg. `DismHost` zählt nur bei frischem `dism.log`, `TiWorker`/`TrustedInstaller` nur bei frischem `CBS.log` (Parameter `-ActivityWindowMinutes`, Standard 15). Verwaiste Hosts ohne frische Logzeile und die Update-Orchestrierung sind Warnungen (EventID 2019). Das Prozessalter kommt aus `Win32_Process.CreationDate` und funktioniert auch ohne Adminrechte. Anlass: Ein seit 06:34 von `CCleaner_service.exe` gehaltener DismHost ließ die DISM-Sitzung des Bloatware-Schritts zweimal mit `hr:0x80040154` scheitern und blockierte SFC/DISM in den Läufen 06:38 und 08:19.
- PSModulePath: Beim Start wird der Modulpfad auf den Standard der laufenden Engine zurückgesetzt (`Get-MaintenanceEngineModulePath`). Wird etwa 5.1 aus einer 7er-Shell gestartet, scheiterte sonst der Import von `Microsoft.PowerShell.Security` an doppelten Typdaten; das WSL-Passwort wurde nicht gespeichert und der Schritt stillschweigend deaktiviert.

### Projektpflege

- **Tests:** neue Servicing-Fälle (Logschwellen, Prozessalter, verwaister Host, Orchestrierung), `-TestServicing`, Engine-/Modulpfad, Wrapper-Umgebung; Erwartungen der Integrationstests um die neuen Überspring-Ereignisse erweitert.

## 0.48.2 – 2026-12-13

### Verbesserung

- Bloatware/OptionalFeature: Bei höchstens zwei Feature-Namen fragt `Get-BloatwareInstallation` gezielt mit `Get-WindowsOptionalFeature -FeatureName` ab, statt das komplette Inventar zu lesen. Im Realbetrieb kostete das Inventar unter Servicing-Last mehrere Minuten; die gezielte Abfrage ist im Normalfall unter einer Sekunde. Das CBS-Paket für PowerShell 2.0 bleibt vorhanden, daher ist die Abfrage weiterhin nötig.
- Store: Der innere Ablauf protokolliert als `Store-Aktualisierung` (Unterpunkte `Store-Suche`, `Store-Installation`, `Store-Nachkontrolle`); der TUI-/Hauptschritt bleibt `Microsoft Store Updates`. Damit sind äußere Konsolendauer und innerer Store-Schritt eindeutig.

### Bugfix

- SFC: `Get-SfcScanResult` entfernt UTF-16-NUL-Bytes aus der nativen `sfc`-Ausgabe. Im Lauf 13.12.2026 stand die saubere Meldung im Log, die an die Auswertung übergebene Zeichenkette enthielt aber NUL-Bytes zwischen allen Zeichen; das Ergebnis war fälschlich `Unknown`. Ein Test mit NUL-interleaved Text sichert den Fall ab.
- Defragmentierung: `Optimize-Drive` schreibt nach `Start-MaintenanceStep` wieder eine Startsektion `Defragmentierung` ins Tageslog; Konsole und EventLog hatten den Start bereits.

### Projektpflege

- **Doku:** EVENTIDS.md: Die Teil-Exit-Code-Tabelle auf die aktuellen Schrittnummern (9–16, 18–21) korrigiert.
- **Tests:** gezielte OptionalFeature-Abfrage, SFC-NUL-Bytes, Defrag-Startsektion, Store-Namenswechsel.

## 0.48.1 – 2026-12-13

### Verbesserung

- Bloatware: `Test-BloatwareCbsPackagePresent` liest die CBS-Paketliste aus der Registry und überspringt `Get-WindowsCapability -Online` bzw. `Get-WindowsOptionalFeature -Online`, wenn kein passendes Paket vorhanden ist. Im Lauf 13.12.2026 kostete die vergebliche WordPad-Prüfung 4:24 Minuten, die PowerShell-2.0-Prüfung 6:39 Minuten; beide antworten jetzt in unter zwei Sekunden. Fehlt die Registry oder ist sie nicht lesbar, bleibt der bisherige DISM-Weg aktiv.

### Bugfix

- Diagnose: Die Prozessaufnahme **vor** einem Watchdog-Kill fehlte bei der Datenträgerbereinigung, weil der Aufnahmeordner unter `%TEMP%` lag und die Temp-Bereinigung als erster Unterpunkt desselben Schritts ihn löschte. Aufnahmeordner, Schritt-Skript und Aktionsmarker liegen jetzt unter `%LOCALAPPDATA%\WinMaintenance\staging`; `Get-MaintenanceStagingRoot` legt den Ordner an. Vor dem Schreiben der Aufnahme wird der Ordner bei Bedarf neu erstellt, und die Aufnahme gilt erst nach erfolgreichem Schreiben als erledigt.

### Projektpflege

- **Tests:** Staging-Pfad unter `LOCALAPPDATA` statt `%TEMP%`, Wiederherstellung des Aufnahmeordners vor dem Schreiben, CBS-Suchwortableitung und Überspringen der DISM-Abfrage bei fehlendem Paket.
- **Doku:** README (Diagnose-Paket, Bloatware-Erkennung) und ReleaseNotes nachgezogen.

## 0.48.0 – 2026-12-12

### Neues Feature

- Fortschrittsanzeige: Jeder Hauptschritt übergibt jetzt explizite `-SubStepNames`. Dadurch zeigt der zweite Balken `Unterpunkt i/n` auch beim ersten Lauf. Dynamische Listen werden vor dem Schritt günstig ermittelt: Laufwerke (`Get-Volume`), Conda-Environments (`Get-CondaEnvironmentPath`), CLI-Werkzeuge und Entwickler-Caches über ihre Definitionsfunktionen. ArtCraft, Java und VirtualBox zeigen ihre Phasen; SFC, DISM, MiKTeX, Defender, Windows Update und Store ihre festen Teilschritte.

### Verbesserung

- Schrittgrenzen: Die Temp-Bereinigung läuft mit `-SkipStepLog` innerhalb von Schritt 1 und schreibt weiterhin ihren Unterpunkt-Marker. Schritt 14 („CLI-Tools aktualisieren“) ruft JDownloader und BleachBit über `Update-CliTool -IncludeCompanionTools` auf und wird erst danach abgeschlossen. Erfolgreiche Defragmentierungs- und Retrim-Laufwerke schreiben wieder einen Abschlussmarker (`-SkipLogOutcome` entfällt).

### Bugfix

- Beide Parser (`Update-MaintenanceProgressSubStep`, `Get-MaintenanceProgressTiming`) erkennen `erledigt`, `uebersprungen`, `gescheitert` und `abgebrochen`, jeweils optional mit `nach <Dauer>`. Bisher blieben `uebersprungen nach` und `gescheitert nach` unerkannt; der Bloatware-Balken hing deshalb auf dem ersten Eintrag.
- Endet ein Hauptschritt, gelten noch offene Unterpunkte als beendet. Der Balken bleibt damit auch bei einem frühen Abbruch oder fehlenden Einzelmarkern nicht stehen.
- Vorgaben vereinheitlicht: Der Skript-Fallback für Defragmentierung (15 Minuten) und Defender (6 Minuten) entspricht der TUI. `Scripts\WinMaintenance.json` wurde für SFC 1 und Defender nachgezogen; ein Pester-Test hält TUI- und Skript-Vorgaben deckungsgleich.

### Projektpflege

- **Tests:** Unterpunkte mit `uebersprungen nach`/`gescheitert nach`, Hauptschritt-Ende schließt offene Unterpunkte, Zeitstatistik mit übersprungenen/gescheiterten Abschnitten, Timeout-Abgleich TUI/Skript.

## 0.47.10 – 2026-12-12

### Bugfix

- SFC-Auswertung toleranter: `Get-SfcScanResult` entfernt geschützte Leerzeichen (U+00A0), weiche Trennzeichen (U+00AD) und unsichtbare Trenner (U+200B–U+200D, U+FEFF) vor der Auswertung. Das Muster für „keine Integritätsverletzungen“ ist jetzt `(?is)` mit `.*?` und erkennt die Meldung auch dann, wenn ein Zeilenumbruch mitten im Wort liegt. Hintergrund: Der Lauf 12.12.2026 15:49 meldete trotz sauberem Scan `Unknown`; die 0.47.8-Bundle-Funktion war identisch mit der Quelle, sodass eine Sonderform der Ausgabe die Ursache war.
- Windows Update: Neuer Helfer `Format-MaintenanceUpdateOutput` protokolliert PSWindowsUpdate-Objekte als kompakte Zeile `ComputerName=…; Status=…; KB=…; Size=…; Title=…; Result=…; RebootRequired=…`. Bisher schrieb `[string]` nur `System.__ComObject` (Läufe 09:53 und 15:49). Andere Objekte werden über `Out-String` formatiert.

### Projektpflege

- **Tests:** SFC mit geschütztem Leerzeichen, Zeilenumbruch im Wort und weichem Trennzeichen; Windows Update mit einem COM-ähnlichen Objekt (`ToString()` = `System.__ComObject`) und dem Helfer.

## 0.47.9 – 2026-12-12

### Verbesserung

- Logkopf: Direkt unter der Startzeile steht jetzt `Ausfuehrung: <Engine> (<Edition>); Aufruf: <Kontext>.` Die Zeile nennt die tatsächlich laufende PowerShell-Engine mit Version und Edition sowie den ursprünglichen Aufrufkontext.
- Aufrufkontext über den UAC-/Engine-Neustart: Das Skript gibt einen internen Parameter `-InvocationContext` weiter. Damit bleibt nach einem Selbst-Neustart per UAC sichtbar, dass der Lauf ohne Administratorrechte begonnen hat (`Aufruf: ohne Administratorrechte gestartet, per UAC neu gestartet`). Weitere Fälle: bereits erhöht, eingeschränkt (`-SkipElevation`), UAC abgebrochen, UAC-Erhöhung fehlgeschlagen.
- Der interne Parameter zählt nicht als Kommandozeilenmodus; ein UAC-Neustart überspringt damit weiterhin nicht das TUI.
- Vorabprüfung: Die Zeile `Rechtekontext: …` nennt zusätzlich den Aufrufkontext.
- Neuer Helfer `Format-MaintenanceInvocationContext` mit Tests für alle Kontexte und den Rückfall auf den effektiven Rechtekontext.

## 0.47.8 – 2026-12-11

### Verbesserung

- Meldung zum weiterlaufenden Schrittprozess entschärft: `… ist abgeschlossen; der Schrittprozess raeumt noch auf.` (Nachfrist und Prozessbaum-Ende unverändert).

### Bugfix

- Pester-Zeile: Die gepinnte Version wird auch für die jeweils andere Engine als reine Versionsnummer ausgegeben. Bisher stand dort nach dem JSON-Rundlauf `V@{Major=6; Minor=3; Build=0; …}` statt `V6.3.0` (Regression aus 0.47.6). Neuer Helfer `Format-MaintenanceVersionText` normalisiert `[version]`, Zeichenketten und JSON-Reste.
- BleachBit: Die umgeleitete Werkzeugausgabe wird byteweise gelesen (BOM, gültiges UTF-8, sonst ANSI-Codepage) statt per `Get-Content`. Damit erscheinen Umlaute in PowerShell 5.1 und PowerShell 7 gleich; bisher stand in einer Engine `f?r` statt `für`.
- Microsoft Store Updates: Ohne verfügbare Updates endet der Schritt wie Windows Update als `erledigt` (mit Grundzeile) statt als `uebersprungen`.
- Bloatware: Die Bewertungszeile lautet `Bloatware: <n> von <gesamt> unerwuenschten Programmen installiert, <n> deinstalliert.` (zuvor grammatisch schief: `n/gesamt … war installiert, n wurde deinstalliert`).

### Projektpflege

- **Tests:** neue Prüfungen für die Versionsformatierung (JSON-Rundlauf), die Werkzeugausgabe-Dekodierung und den Store-Abschluss ohne Updates.

## 0.47.7 – 2026-12-11

### Verbesserung

- Bloatware: `Get-BloatwareInstallation` liest das Capability- und OptionalFeature-Inventar mit einem Zwischenspeicher einmal pro Lauf statt je Definition; `Remove-Bloatware` schreibt je Eintrag Start-/Abschlussmarker. Der zweite Fortschrittsbalken zeigt dadurch `Unterpunkt i/17` mit Beschreibung.

### Bugfix

- Abbruch/Schließen des Fensters: Der Wrapper im Benutzerkontext erhält die Abbruchsignale ausdrücklich, schreibt seine PID und beendet den Prozessbaum, sobald der aufrufende Wartungsprozess nicht mehr existiert. Die Kontextbereinigung beendet zusätzlich den in der PID-Datei genannten Prozessbaum mit `taskkill /T /F`. Damit laufen Spiele-Launcher und andere Kindprozesse nach einem Abbruch nicht mehr verwaist weiter (Lauf 10.12.2026).
- Windows Update: Eine `NullReferenceException` von PSWindowsUpdate nach erfolgreicher Installation wird durch eine erneute Abfrage geprüft. Sind keine Updates mehr offen, gilt der Schritt mit Warnung 11805 als erledigt; `IgnoreReboot` unterdrückt die Neustart-Rückfrage, sofern verfügbar.

### Projektpflege

- **Tests:** neue Prüfungen für Abbruchsignal/PID-Bereinigung, Wrapper-Signale, Bloatware-Inventar und Windows-Update-Nachprüfung.

## 0.47.6 – 2026-12-11

### Neues Feature

- Fortschrittsbalken überarbeitet: Balken 1 heißt `Windows-Wartung` und zeigt im Balken `ca. <Prozent>%  |  Schritt <n>/<gesamt>: <Schritt>`; der Schrittname steht rechtsbündig, der Rest linksbündig.
- Balken 2 heißt `Hauptschritt #<n>` und zeigt `ca. <Prozent>%  |  Unterpunkt <i>/<gesamt>: <Unterpunkt>`; ohne Unterabschnitte bleibt der rechte Teil leer. Beide Balken sind gleich lang und beginnen an derselben Spalte; die Füllung über `PercentComplete` bleibt unverändert.

### Verbesserung

- Unterpunkte werden in der Reihenfolge des jüngsten Tageslogs geführt; der aktuelle Unterpunkt ist der erste noch nicht abgeschlossene Eintrag.
- Die CLI-Tools-Zeile nennt bei Pester die gepinnte Version, z. B. `Pester (PowerShell 7): bereits aktuell auf V6.3.0 (Projekt-Pin)`.

## 0.47.5 – 2026-12-10

### Projektpflege

- **Werkzeuge:** Der Deploy-Build prueft, dass alle Dateinamen im eingebetteten Modul-/TUI-Payload ASCII sind. Damit kann das Bundle unabhaengig von der Systemcodepage keine falschen Namen aus einem UTF-Private-Use-Bereich erzeugen.
- **Tests:** Neuer Diagnose-Test: Ein Abschnittsname mit Umlaut (`Datenträgerbereinigung`) bleibt beim ZIP-Roundtrip unveraendert; `CreateFromDirectory`/`ExtractToDirectory` erhalten das UTF-8-Flag.
- **Allgemein:** Keine Aenderung am Wartungsablauf.

## 0.47.4 – 2026-12-10

### Verbesserung

- Die Diagnose-Prozessaufnahme ist auf 3 s begrenzt; die Unit-Tests verwenden einen Stub. Der Diagnostics-Test sank unter Last von 145 s auf 12 s, die beiden Integrationstests von 79-99 s auf 28-30 s.

### Projektpflege

- **Werkzeuge:** Lint-Cache je Datei (Dateiinhalt, relativer Pfad, Einstellungen, PSScriptAnalyzer-Version und Engine): wiederholte Laeufe sinken von rund 55-65 s auf 1-3 s; `-NoCache` erzwingt den kalten Lauf.
- **Werkzeuge:** `Reports\` und `Deploy\` werden nicht mehr gelintet; der Lint fand dadurch zwei fehlende Suppression-Attribute an den PowerShell-7-Shims (`Write-EventLog`, `New-EventLog`), die ergaenzt wurden.
- **Werkzeuge:** Das Deploy-Bundle entpackt mit `ZipFile.ExtractToDirectory` statt `Expand-Archive` (PS 5.1: 3,4 s -> 0,2 s).
- **Tests:** Neuer Test `WinMaintenance.LintCache.Tests.ps1`; Suite 893/893 in beiden Engines, 6 Runspaces je Engine bleiben das Optimum.

## 0.47.3 – 2026-12-10

### Neues Feature

- Der Schritt „Bloatware deinstallieren“ entfernt zusaetzlich die abgekuendigten Microsoft-Komponenten Microsoft 365 Companions, Cortana, Teams (classic), Teams Machine-Wide Installer, Windows Subsystem for Android, Amazon Appstore, Skype, Xbox Console Companion, WordPad und Windows PowerShell 2.0.
- Neue Bloatware-Typen `Capability` (Remove-WindowsCapability, z. B. WordPad) und `OptionalFeature` (Disable-WindowsOptionalFeature, z. B. PowerShell 2.0).
- Appx-Eintraege koennen mit `AllUsers` fuer alle Benutzer entfernt werden; ein optionaler `InventoryKey` raeumt den XPD-Inventareintrag auf. Nicht installierte Eintraege werden weiterhin ohne Fehler uebersprungen.

## 0.47.2 – 2026-12-10

### Verbesserung

- MiKTeX-Sonderfall im eingeschraenkten Modus: Das Skript ermittelt vor TUI und Rechtepruefung, ob ein Shared- oder Benutzer-Setup vorliegt.
- Ein Benutzer-Setup bleibt ohne UAC waehlbar und laeuft im Benutzerkontext; gesperrt wird nur ein Shared-Setup oder ein nicht ermittelbares Setup.
- `Get-MaintenanceStepElevation` kennt dafuer `-MikTexSetup`; der TUI erhaelt `-MikTexNoElevation`, das Vorab-Log nennt das erkannte Setup.

## 0.47.1 – 2026-12-10

### Verbesserung

- SFC ScanNow hat standardmaessig 6 Minuten Timeout; der zweite SFC-Durchlauf uebernimmt immer den Timeout des ersten Laufs.
- DISM RestoreHealth ist unabhaengig waehlbar. Das Aktivieren schaltet SFC automatisch mit ein; ein spaeteres Abwaehlen von SFC laesst DISM aktiv.
- Die Komponentenspeicherbereinigung heisst im TUI und Log jetzt DISM WinSxS-Bereinigung und hat einen Standard-Watchdog von 41 Minuten.

### Projektpflege

- **Allgemein:** Lokale WinMaintenance.json-Dateien bleiben ausserhalb des Repositories.

## 0.47.0 – 2026-12-10

### Neues Feature

- SFC und DISM werten ihre Ausgabe aus (Clean/Repaired/Failed/Unknown). DISM prueft zuerst mit ScanHealth und ruft RestoreHealth nur bei einem reparierbaren Store auf; die Ergebnisse stehen im Log.
- Neuer TUI-Schritt DISM Komponentenspeicherbereinigung (StartComponentCleanup) nach Bloatware, standardmaessig aus, 60 Minuten Watchdog und dieselbe Servicing-Sperre wie SFC/DISM.

### Verbesserung

- SFC ScanNow und DISM RestoreHealth sind im TUI eine Zeile mit Unteroption; DISM ist standardmaessig aus und setzt SFC davor voraus.
- Der zweite SFC-Durchlauf hat keine eigene TUI-Option mehr und laeuft nur, wenn SFC und DISM aktiv sind und mindestens einer tatsaechlich repariert hat.
- **Inkompatibel:** Die Schritte ab MiKTeX ruecken um eins nach hinten (MiKTeX 9 bis Store 21, Zusammenfassung 22); EventIDs, EVENTIDS.md, README und Tests sind angepasst.

## 0.46.3 – 2026-12-10

### Neues Feature

- Neuer Vorab-Test `Get-ServicingState` erkennt einen aktiv arbeitenden Windows-Servicing-Stack: laufende Prozesse TiWorker/TrustedInstaller/DismHost, offene CBS-Pakete oder -Sitzungen, HangDetect, haengenden `wuauserv` und die Update-Orchestrierung.

### Verbesserung

- Bei aktivem Servicing werden SFC, DISM und der zweite SFC-Durchlauf fuer diesen Lauf hart deaktiviert. TUI-Hinweis, Tageslog und EventID 2018 dokumentieren Grund und Umfang; die gespeicherte Auswahl bleibt erhalten. Ein reiner Neustart-Marker loest die Sperre nicht aus.
- Alle Vorabpruefungen (Engine, Rechtekontext, letzter Lauf, WSL-Passwort, Neustart- und Servicing-Status) werden zu Beginn des Laufs unter `--- Vorabpruefungen ---` ins Log nachgetragen.

## 0.46.2 – 2026-12-09

### Projektpflege

- **Werkzeuge:** Pester wird von 6.2.0 auf 6.3.0 angehoben – die höchste Version, die sowohl Windows PowerShell 5.1 als auch PowerShell 7 unterstützt. 6.3.0 behebt die Probleme des experimentellen Parallel-Runners (eigener Session-State je Worker, keine doppelten Warnungen, übernommene Preference-Variablen) und verschärft Assertions- und Konfigurationsprüfungen.
- **Werkzeuge:** Pester 3.4.0 wird erneut aus dem Systempfad entfernt; auch 6.2.0 wird deinstalliert, sodass pro Engine nur noch 6.3.0 vorhanden ist. Die Pin-Tests bilden jetzt 6.3.0 und die höhere Testversion 6.4.0 ab.

## 0.46.1 – 2026-12-09

### Neues Feature

- Ein MiKTeX-Benutzer-Setup läuft vollständig im Benutzerkontext ohne Adminrechte und ohne UAC; nur ein Shared-Setup wird erhöht und verwendet `--admin`.

### Bugfix

- Entwickler-Caches führen den tatsächlich gefundenen Befehl aus; fehlt `python`, aber `py` ist vorhanden, läuft nicht mehr der nicht vorhandene Name.
- ArtCraft lädt Pakete mit einem harten Fünf-Minuten-Timeout. Ein hängender Download endet als Netzwerkwarnung (EventID 11005) statt den Schritt bis zum 25-Minuten-Watchdog zu blockieren.
- MiKTeX wertet einen Repository-Timeout („Sorry, but: Timeout was reached“) als Warnung (EventID 10805) statt als Schrittfehler.

## 0.46.0 – 2026-12-08

### Verbesserung

- MiKTeX erkennt Shared- und Benutzerinstallationen über `initexmf --report` (Rückfall: Installationspfad). `--admin` wird nur noch bei einem Shared-Setup verwendet.
- Entwickler-Caches prüfen pip-Kandidaten und das .NET SDK; der pip-Cache lässt sich ohne Python direkt über `%LOCALAPPDATA%\pip\Cache` leeren. Fehlende optionale Werkzeuge werden übersprungen statt als Fehler gezählt.
- Wiederholte Conda-Ausgabezeilen werden direkt zusammengefasst; lange Solver-Meldungen bleiben lesbar.
- ArtCraft behandelt vorübergehende Netzwerkfehler bei Release-Abfrage und Download als Warnung (EventID 11005) statt als Schrittfehler; HTTP-Status 4xx bleibt ein echter Fehler.

### Bugfix

- Der Papierkorb wird bei einem Timeout nach 120 Sekunden genau einmal wiederholt. Bleiben danach Einträge übrig, nennt das Log die Anzahl und der Schritt scheitert sichtbar in der Zusammenfassung; cleanmgr läuft vorher noch.

### Projektpflege

- **Werkzeuge:** Pester wird projektweit auf die im Manifest hinterlegte Version gepinnt (`PrivateData.WinMaintenance.PesterVersion`, derzeit 6.2.0). CLI-Aktualisierung, Test-Runner, Performance-Messung und Doku lesen denselben Wert.
- **Werkzeuge:** `Update-PesterModule` entfernt nach erfolgreicher Prüfung höhere 6.x-Versionen, damit ein einfaches `Import-Module Pester` nicht die vom Projekt nicht getestete Version lädt. Ältere 6.x-Versionen bleiben als Rückfallebene.

## 0.45.3 – 2026-12-06

### Verbesserung

- Der Neustart-Status wird vor dem TUI ermittelt und als dauerhafte Hinweiszeile im Auswahlbild angezeigt; im laufenden Skript erscheint die Meldung nur noch im Log und EventLog (EventID 2017) sowie in der Zusammenfassung, die zusätzlich die auslösenden Einträge nennt.

### Bugfix

- Neustart-Erkennung prüft `PendingFileRenameOperations` paarweise: Nur echte Umbenennungen (Quelle und Ziel) gelten als Neustart-Signal.
- Reine Löschvormerkungen ohne Ziel werden ignoriert. Sie blockieren keinen Installer, und Dienste wie Gaming Services legen sie bei jedem Start neu an (`gamingservicesproxy_*.dll.0`); die Warnung erschien dadurch nach jedem Neustart erneut.

## 0.45.2 – 2026-12-06

### Bugfix

- Temp-Bereinigung prüft den Windows Installer (`Global\_MSIExecute` und `msiexec.exe`), wartet kurz und überspringt den Schritt, statt die Payload eines laufenden Setups zu löschen.
- Chocolatey behandelt Exit-Code 1618 als externen Installationsvorgang: einmaliges Warten und Wiederholen, danach `übersprungen` statt Schrittfehler.
- 1618 wird nicht mehr als Neustart-Signal missverstanden; ein ausstehender Neustart wird separat über Registry-Marker erkannt und mit EventID 2017 empfohlen.
- Store-Nachkontrolle pollt auf asynchrone Appx-Installationen; 0xC000013A wird auch bei der Store-fremden Suche wiederholt.
- Die Zusammenfassung listet den Store-Schritt als gescheitert; übersprungene Schritte erscheinen im Tageslog.

## 0.45.1 – 2026-12-02

### Bugfix

- Abbruch aus de-elevierten Kindprozessen wird über die Signaldatei an den Hauptprozess zurückgegeben; ein einzelnes `c` geht nicht mehr verloren.
- Ausgabe-Drain nach Schrittende auf 10 Sekunden begrenzt (Warnung EventID 2016), damit ein Enkelprozess mit offener Pipe den Lauf nicht mehr blockiert.
- Meldet ein Schritt das Ende seiner Aktion, wird ein danach hängender Prozess nach 30 Sekunden beendet und der Schritt als erledigt gewertet.
- De-elevierte Kindskripte übernehmen den Logpfad des Laufs; keine verwaisten 81-Byte-Logs mehr.

## 0.45.0 – 2026-12-01

### Neues Feature

- Fortschrittsanzeige: dynamischer Zeitfortschritt aus Tageslogs.

## 0.44.8 – 2026-11-30

### Verbesserung

- Release der für 0.44.7 vorgesehenen Härtung: VolumeCaches-Allowlist und feste Systemtool-Pfade.

## 0.44.7 – 2026-11-30

### Verbesserung

- Security-Audit 21.11.2026: VolumeCaches-Allowlist und Systemtool-Pfade.

## 0.44.6 – 2026-11-29

### Verbesserung

- Security-Audit 21.11.2026: Downloads nur mit Pruefsumme.

## 0.44.5 – 2026-11-29

### Verbesserung

- Security-Audit 21.11.2026: WSL-Quoting, Passwortdatei und Bundle-Extraktion.

## 0.44.4 – 2026-11-29

### Verbesserung

- Security-Audit 21.11.2026: Inhaltsbindung und strukturierte Kindskript-Aufrufe.

## 0.44.3 – 2026-11-29

### Projektpflege

- **Werkzeuge:** Drift-Check: Payload-Hash direkt aus der ZIP.

## 0.44.2 – 2026-11-29

### Verbesserung

- Security-Audit 21.11.2026: Reparse-Points, Bloatware-Allowlist und Drift-Check.

## 0.44.1 – 2026-11-29

### Verbesserung

- Security-Audit 21.11.2026: Rai-Pal-Pruefsumme, Marker und Lauf-Kennung.

## 0.44.0 – 2026-11-29

### Neues Feature

- Logschema mit Startminute, Prozessaufnahme vor dem Kill und Logauswertung 28./29.11.2026.

## 0.43.3 – 2026-11-27

### Neues Feature

- Spiele-Schritt: Knossos.NET ergaenzt, E/A-Zaehler ueber CIM.

## 0.43.2 – 2026-11-27

### Bugfix

- Logauswertung 26./27.11.2026: Retrim-Fehler, Logtext und Spiele-Diagnose.

## 0.43.1 – 2026-11-26

### Bugfix

- Logauswertung: Versionserkennung, Fehlerliste und Encoding korrigiert.

## 0.43.0 – 2026-11-26

### Neues Feature

- Wartungsschritt mit Taste n ueberspringen.

## 0.42.0 – 2026-11-26

### Neues Feature

- Watchdog per -DisableWatchdog und Taste t abschaltbar.

## 0.41.4 – 2026-11-25

### Verbesserung

- Datentraegerbereinigung: Watchdog auf 11 Minuten, openspec mit Versionspruefung.

## 0.41.3 – 2026-11-25

### Bugfix

- PowerShell-7-Kompatibilitaetsproxys in WinMaintenance vermeiden.

## 0.41.2 – 2026-11-25

### Bugfix

- Kontext-Wrapper gegen blockierende Enkelprozesse absichern.

## 0.41.1 – 2026-11-23

### Verbesserung

- TUI-Legende um Tab erweitern und Rahmen rechtsbuendig ausrichten.

## 0.41.0 – 2026-11-22

### Neues Feature

- Hilfe-Parameter und Aliase fuer die Kommandozeile ergaenzen.

## 0.40.0 – 2026-11-22

### Verbesserung

- **Inkompatibel:** Kommandozeilenparameter auf PowerShell-Konventionen umstellen.

## 0.39.0 – 2026-11-22

### Neues Feature

- Kommandozeilenoptionen fuer die Wartung einfuehren.

## 0.38.6 – 2026-11-22

### Neues Feature

- WSL-Ablauf, eingeschraenkter Modus und entkoppelte Optionen.

## 0.38.5 – 2026-11-22

### Bugfix

- Nachbesserung des eingeschränkten Modus: Defender und Spybot laufen ohne UAC; die Log-Bereinigung ist von der Datenträgerbereinigung entkoppelt.

## 0.38.4 – 2026-11-22

### Neues Feature

- Start ohne UAC: Bei abgebrochener oder abgelehnter Erhöhung läuft das Skript im eingeschränkten Benutzermodus weiter; erhöhte Schritte werden deaktiviert.

## 0.38.3 – 2026-11-22

### Neues Feature

- Alte WinMaintenance-Logs aufraeumen, Startfehler im Tageslog.

## 0.38.2 – 2026-11-22

### Bugfix

- Unvollstaendige letzte Logdatei auswerten, Exit-Code 21 dokumentieren.

## 0.38.1 – 2026-11-22

### Verbesserung

- Startzeile mit Version, TUI-Fokus, Ollama nach Chocolatey beenden.

## 0.38.0 – 2026-11-21

### Neues Feature

- Conda-Environments optional, Esc nimmt Abbruch zurueck.

## 0.37.0 – 2026-11-21

### Neues Feature

- Esc bricht waehrend des Laufs sanft auf Stufe 2 ab.

## 0.36.9 – 2026-11-21

### Projektpflege

- **Werkzeuge:** Deploy-Drift im Release-Workflow beseitigt.

## 0.36.8 – 2026-11-21

### Bugfix

- Shutdown und Neustart nach der Wartung korrigiert.

## 0.36.7 – 2026-11-21

### Projektpflege

- **Tests:** Parallele Tests über Pester Run.Parallel und Engine All.

## 0.36.6 – 2026-11-21

### Verbesserung

- Single-File-Kennung sf und Logpflege nach Realdurchlaeufen.

## 0.36.5 – 2026-11-20

### Neues Feature

- TUI-Version im Bundle und Neustart mit r.

## 0.36.4 – 2026-11-20

### Verbesserung

- TUI-Legende einzeilig, Abbruchmeldung nach F2, IDEAS sortiert.

## 0.36.3 – 2026-11-20

### Neues Feature

- Starthinweis, Abbruch-Exit 97 und Integrationstest.

## 0.36.2 – 2026-11-20

### Neues Feature

- Gestufter Abbruch (c/Strg+C), Shutdown-Taste und TUI-Fokus.

## 0.36.1 – 2026-11-20

### Projektpflege

- **Tests:** TUI-Version aus Manifest, Lint und StoreCliCommand-Test stabilisieren.

## 0.36.0 – 2026-11-19

### Neues Feature

- Pester-Aktualisierung in Schritt 13 (6.x je Engine)

## 0.35.5 – 2026-11-19

### Bugfix

- Datentraegerbereinigung: Papierkorb-Bilanz ohne Int32-Ueberlauf.

## 0.35.4 – 2026-11-19

### Projektpflege

- **Doku:** Doppellizenz MIT OR Apache-2.0 aufgenommen.

## 0.35.3 – 2026-11-19

### Bugfix

- Native Werkzeuge: stderr beendet den Aufruf auch unter PowerShell 5.1 nicht mehr.

## 0.35.2 – 2026-11-19

### Bugfix

- Conda: stderr-Zeilen beenden das Update nicht mehr, Temp-Proxy-Ordner erhalten.

## 0.35.1 – 2026-11-18

### Bugfix

- Java-Architekturen beim Update erhalten, Papierkorb-Fehlalarm, Store-Status und Spinner-Frames korrigiert.

## 0.35.0 – 2026-11-17

### Neues Feature

- Zentrale EventID- und Exit-Code-Uebersicht, EventIDs an Schritt-IDs ausgerichtet.

## 0.34.6 – 2026-11-17

### Neues Feature

- Diagnose-Pakete zu einer ZIP neben dem Tageslog zusammenfassen.

## 0.34.5 – 2026-11-17

### Bugfix

- Launcher-Fenster ausblenden, pip-stderr und Store-Nachkontrolle korrigiert.

## 0.34.4 – 2026-11-17

### Neues Feature

- Diagnose-Paket bei Fehlern und Timeouts, Leertaste in der TUI-Legende.

## 0.34.3 – 2026-11-16

### Verbesserung

- VolumeCaches-Handler im Log nennen.

## 0.34.2 – 2026-11-16

### Neues Feature

- Teil-Exit-Codes in allen Schritten, Steam-Zurueckstellung, Papierkorb und UAC-Abbruch.

## 0.34.1 – 2026-11-16

### Verbesserung

- TUI zusammengefasst, Conda umbenannt, UAC-Abbruch mit Exit 99.

## 0.34.0 – 2026-11-16

### Neues Feature

- Recycle Bin aus cleanmgr geloest, JDownloader und BleachBit als Schritte 20/21.

## 0.33.1 – 2026-11-16

### Bugfix

- Erhoehte Kindprozesse ohne Fenster ueber conhost --headless.

## 0.33.0 – 2026-11-16

### Neues Feature

- Steam: von Steam zurueckgestellte Updates per steam://validate ausloesen.

## 0.32.3 – 2026-11-16

### Bugfix

- Store-CLI: irrefuehrende Rueckfragezeilen aus dem Log entfernt.

## 0.32.2 – 2026-11-16

### Bugfix

- Datentraegerbereinigung 9 Minuten, harter Watchdog-Abbruch, doppelte Logzeilen entfernt.

## 0.32.1 – 2026-11-15

### Bugfix

- Rai Pal ohne UAC-Abfrage, Ubisoft-Fenster ausgeblendet, Conda-Watchdog 7 Minuten.

## 0.32.0 – 2026-11-15

### Neues Feature

- Spiele aktualisieren um Steam, Ubisoft, Epic und Rai Pal erweitert.

## 0.31.0 – 2026-11-15

### Verbesserung

- TUI: Spybot-Timeout dynamisch, Legende und Fensterfokus.

## 0.30.0 – 2026-11-15

### Neues Feature

- ArtCraft-Suite inkl. ArtCraft selbst, Schrittfolge und Spiele-Schritt.

## 0.29.0 – 2026-11-15

### Neues Feature

- Steam-Client und Spiel-Downloads aktualisieren, Launcher-Ideen ergaenzt.

## 0.28.0 – 2026-11-15

### Neues Feature

- ArtCraft-Launcher und Apps headless aktualisieren.

## 0.27.10 – 2026-11-15

### Verbesserung

- CLI-Tools unterscheiden aktualisiert/bereits aktuell, Schrittnamen vereinheitlicht.

## 0.27.9 – 2026-11-14

### Bugfix

- Store-Angebote mit lokalisiertem Anzeigenamen zuordnen.

## 0.27.8 – 2026-11-14

### Bugfix

- Benutzerkontext ohne Fenster, Spybot-Liste vollstaendig.

## 0.27.7 – 2026-11-14

### Bugfix

- Spybot bereinigt ueber SDScan.exe /autoclean.

## 0.27.6 – 2026-11-13

### Bugfix

- Fortschritt nach aktiven Schritten, Store-Guard, Spybot-Quoting.

## 0.27.5 – 2026-11-13

### Bugfix

- TUI-Countdown und Bildschirmreste, VirtualBox als Schritt 10, Spybot-Auftrag.

## 0.27.4 – 2026-11-13

### Bugfix

- Spybot-Bereinigung mit Auftragsdatei, VirtualBox-Leerarray, TUI-Zeilen.

## 0.27.3 – 2026-11-13

### Bugfix

- Private Modulfunktion ueber Modulkontext, TUI-Ausrichtung.

## 0.27.2 – 2026-11-13

### Bugfix

- TUI-Unteroptionen im Watchdog-Kindprozess, Bloatware-Option, VBoxManage-Diagnose.

## 0.27.1 – 2026-11-13

### Bugfix

- TUI-Anzeige repariert: Zeichenfunktionen nach TUI.Render.ps1 zurueckgeholt.

## 0.27.0 – 2026-11-13

### Neues Feature

- Spybot-Scan ueber SDScan.exe, ExtPack-Fallback, TUI-Tests, Funde im Log.

## 0.26.0 – 2026-11-13

### Neues Feature

- Spybot als Update-Schritt mit optionalem System-Scan (Unteroption), VirtualBox aktiviert VBoxSDS nur fuer die Dauer des Schritts.

## 0.25.0 – 2026-11-13

### Neues Feature

- VirtualBox-Update inkl. Extension Pack und Spybot-Scan als Schritte 16/17 (Store ist 18)

## 0.25.1 – 2026-11-13

### Verbesserung

- VirtualBox: Ein deaktivierter Dienst VBoxSDS wird für die Dauer des Schritts auf Manuell gestellt und gestartet; am Ende wird er gestoppt und wieder deaktiviert.

## 0.24.4 – 2026-11-12

### Bugfix

- Gesamtzeit enthaelt den Store-Schritt.

### Projektpflege

- **Tests:** Regressionstest fuer die Zeitmessung.

## 0.24.3 – 2026-11-12

### Verbesserung

- Store-Scan-Wartezeit gekapselt.

### Projektpflege

- **Tests:** Testsuite von ~500 s auf ~76 s beschleunigt.

## 0.24.2 – 2026-11-12

### Neues Feature

- Windows-Update-Cache sicher leeren als TUI-Unteroption (Standard aus)

## 0.24.1 – 2026-11-11

### Verbesserung

- Disk-Cleanup-Timeout 7min, Store-Scan-Task vor Store-Updates, TUI-Cursor-Fixes, F5-Standardwerte, README-Luecken-Doku.

## 0.24.0 – 2026-11-11

### Neues Feature

- Store-Nachkontrolle gegen veraltete Angebote (Stale-Cache), Exit-Code-System 1-89 Schritte/90-99 skripteigene Codes, StrictMode-Fix Regressionstests.

## 0.23.0 – 2026-11-10

### Neues Feature

- Store-Unteroption fuer Store-fremde Apps (Plan im Benutzerkontext, winget im erhoehten Lauf, keine UAC-Abfrage, Ortspruefung), PS5/PS7-Tests.

## 0.22.7 – 2026-11-10

### Bugfix

- Store-Updates auf installierbaren Store-Anteil umstellen (Parser-Fix, Nachkontrolle, Tests, Version)

## 0.22.6 – 2026-11-09

### Verbesserung

- TUI umbenannt (TUI-Mockups -> TUI) und Mockup-Hinweis entfernt.

## 0.22.5 – 2026-11-09

### Verbesserung

- Abgewaehlte Unteroptionen im TUI abgedunkelt darstellen.

## 0.22.4 – 2026-11-09

### Verbesserung

- Java-Unteroption 'forciert beenden' logisch an Java-Updates-Hauptpunkt koppeln.

## 0.22.3 – 2026-11-09

### Neues Feature

- Microsoft Store: `store.exe` statt eingeschränkter `winget`-msstore-Suche; dynamischer Installations-Watchdog.

### Verbesserung

- Versionsnummer in Manifest, Skriptkopf, TUI und ReleaseNotes vereinheitlicht.

### Projektpflege

- **Allgemein:** Der am 09.11.2026 kurzzeitig gesetzte Stand 0.23.0 wurde auf 0.22.3 zurücknummeriert.

## 0.22.2 – 2026-11-09

### Verbesserung

- Bereinigungsablauf und Abschlussmeldung verbessern.

## 0.22.1 – 2026-11-07

### Bugfix

- Bloatware: NVIDIA-NVI2-Deinstallation korrigieren.

## 0.22.0 – 2026-11-07

### Neues Feature

- Java-Updates: Oracle JRE 8 x64/x86 ueber winget aktualisieren.

## 0.21.0 – 2026-11-07

### Neues Feature

- Bloatware: Autostart-Eintraege deaktivieren (jusched, EnableJavaUpdate)

## 0.20.0 – 2026-11-06

### Neues Feature

- MiKTeX: Update-MikTexPackage mit 5-Minuten-Watchdog als Schritt 8.

## 0.19.0 – 2026-11-06

### Neues Feature

- Bloatware: Remove-Bloatware mit Existenzpruefung und Bewertungszeile.

## 0.18.0 – 2026-11-06

### Neues Feature

- PowerShell 7: Engine-Erkennung zu Skriptbeginn, PS7 bevorzugen.

## 0.17.0 – 2026-11-06

### Verbesserung

- Defragmentierung: Watchdog je Laufwerk (HDD 15, SSD 4 Minuten)

## 0.16.0 – 2026-11-06

### Neues Feature

- Watchdog: Zeitlimit je Wartungsschritt mit sanftem Abbruch und Prozessbaum-Kill.

## 0.15.1 – 2026-11-06

### Verbesserung

- Logdatei: kosmetische Leerzeilen nach Kopfzeile und vor Zusammenfassung.

## 0.15.0 – 2026-11-06

### Neues Feature

- Logging: Schritt-Abschlusszeilen, Skip-/Fehler-Gruende und granularere EventLog-Events.

## 0.14.1 – 2026-11-06

### Verbesserung

- Log-Kopfzeile: Skriptversion ergaenzen, Modulversion 0.14.1.

## 0.14.0 – 2026-11-02

### Verbesserung

- Update-CliTool: llama entfernt, pi update und pi update --extensions ergaenzt.

## 0.13.0 – 2026-11-02

### Verbesserung

- Log-Ausgabe: ANSI/OSC-Sequenzen entfernen, Choco-Fortschritt kompaktieren, Codepage fuer SFC/CLI/Store korrigieren.

## 0.12.0 – 2026-11-02

### Neues Feature

- Fortschrittsanzeige: zwei Balken fuer Gesamt und aktuellen Schritt.

## 0.11.0 – 2026-10-26

### Neues Feature

- Clear-TempDirectory: temporaere Verzeichnisse leeren.

## 0.10.2 – 2026-10-26

### Neues Feature

- Update-CliTool: llmfit-Modelldatenbank aktualisieren.

## 0.10.1 – 2026-10-26

### Neues Feature

- Update-CliTool: openspec-Aktualisierung ueber npm ergaenzt.

## 0.10.0 – 2026-10-26

### Neues Feature

- Ubuntu-Update ueber WSL: apt-Schritt, DPAPI-Passwortdatei mit Prompt-Fallback.

## 0.9.0 – 2026-10-26

### Verbesserung

- **Inkompatibel:** Schrittfolge neu ordnen, Exit-Code = Schrittposition (Store und Zusammenfassung getrennt)

## 0.8.0 – 2026-10-26

### Neues Feature

- Update-CliTool: llama und opencode aktualisieren (erweiterbare Definition, Benutzerkontext)

## 0.7.0 – 2026-10-26

### Neues Feature

- Clear-DevCache: pip- und NuGet-Caches leeren (erweiterbare Definition, Benutzerkontext)

## 0.6.3 – 2026-10-26

### Neues Feature

- Bestehende Tageslogdatei beim Start als a/b/c archivieren (UTF-16 vorher nach UTF-8)

## 0.6.2 – 2026-10-26

### Neues Feature

- Sichtbare Statuszeile je Schritt mit Dauer und Exit-Code.

## 0.6.1 – 2026-10-26

### Bugfix

- Logausgabe bereinigen: NULs, Fortschrittsbalken, Defender-Ergebnisse, Store-UTF-8, Zusammenfassung.

## 0.6.0 – 2026-10-25

### Neues Feature

- Erweitertes Conda-Update: alle Environments ausser base aktualisieren.

## 0.5.1 – 2026-10-25

### Bugfix

- Logdatei als UTF-8 (mit BOM) schreiben.

## 0.5.0 – 2026-10-25

### Neues Feature

- Logausgabe in Tagesdatei WinMaintenance_YYYY-MM-DD.log zusammenfassen.

## 0.4.1 – 2026-10-25

### Verbesserung

- Store-Update und Abschluss im Benutzerkontext ausfuehren.

## 0.4.0 – 2026-10-25

### Neues Feature

- WinMaintenance.ps1: Start in jedem UAC-Level (Selbst-Erhoehung per UAC)

## 0.3.1 – 2026-10-25

### Verbesserung

- Conda-Installation automatisch ermitteln (CONDA_EXE, _CONDA_ROOT, Standardorte)

## 0.3.0 – 2026-10-25

### Neues Feature

- Choco erhoehen und Conda im Benutzerkontext ausfuehren (Task Scheduler)

## 0.2.2 – 2026-10-25

### Neues Feature

- Optimize-Drive: HDDs defragmentieren, SSDs trimmen, Dateisysteme einschraenken.

## 0.2.1 – 2026-10-25

### Verbesserung

- Install-PendingWindowsUpdate: PSWindowsUpdate-Verfuegbarkeit pruefen, Schritt sonst mit Warnung ueberspringen.

## 0.2.0 – 2026-10-12

### Projektpflege

- **Werkzeuge:** Wartungsschritte als Modulfunktionen auslagern.
- **Tests:** Skript auf Orchestrierung reduzieren, Tests und Version 0.2.0 anpassen.

## 0.1.0 – 2026-09-06

### Neues Feature

- Initiale Projektstruktur mit Modul, Skripten, Tests und OpenCode-Konfiguration.

### Projektpflege

- **Tests:** Helferfunktionen und das Gesamtskript; Version 0.1.0 im Skript gesetzt.

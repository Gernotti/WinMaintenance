# AGENTS.md – WinMaintenance

Anweisungen für KI-Agenten in diesem Repository.

## Projekt

PowerShell-Modul und Skripte zur Windows-Wartung (SFC/DISM, Bereinigung, Defragmentierung, Chocolatey/winget/Windows Update, Defender, EventLog-Logging). Zielplattform Windows 10/11, Windows PowerShell 5.1 (PowerShell 7 kompatibel). Sprache: Kommentare, Meldungen, Doku **Deutsch**; Bezeichner englisch nach PowerShell-Konvention.

`Scripts/WinMaintenance.ps1` startet sich bei fehlender Erhöhung selbst per UAC neu; Modulfunktionen setzen den passenden Rechtekontext (Choco erhöht; Conda inkl. aller Environments außer `base`, Store und Abschluss im Benutzerkontext). Das Projekt besteht nur aus `WinMaintenance/`; benachbarte Ordner sind unabhängige Projekte (keine Bezüge/Kopien/Abhängigkeiten).

## Layout

- `WinMaintenance/` – Modul: `Public/` exportierte Funktionen, `Private/` interne Helfer; eine Funktion pro Datei, Dateiname == Funktionsname (`Verb-Noun.ps1`).
- `Scripts/` – eigenständig ausführbare Wartungsskripte.
- `Tests/` – Pester-Tests (`*.Tests.ps1`).
- `Reports/` – **lokal, nicht im Repo** (`.gitignore`): dauerhafte Berichte mit Maschinendaten (Markdown/CSV als Quelle, ODT/ODS als Lesefassung via UNO, `Tools/build-report.py`/`Tools/build-performance-report.py`) sowie `Reports/IDEAS.md` (Backlog, ungeklärter Status).
- `Tools/` – Hilfsskripte außerhalb des Moduls: `Invoke-Lint.ps1` (Lint); `Invoke-TestsParallel.ps1` (Pester `Run.Parallel`); `measure-performance.ps1` (Zeitanalyse beider Engines); `build-report.py`, `build-performance-report.py` (LibreOffice-Pendants, mit LibreOffice-Python ausführen); `ConPTY-Recorder.py` (Pseudo-Konsole für TUI-Läufe, benötigt pywinpty; Timeline ohne reine TUI-Fortschrittsframes, RawANSI vollständig); `Start-RecordedRun.ps1` (Starter für ConPTY und einfachen Prozessmitschnitt; Engine, Rechtekontext, Quelle `Repo`/`Deploy` per Schalter; optionale Startgröße `-Columns`/`-Rows` oder `-RandomSize` (100–140 Spalten, 25–39 Zeilen), folgt nach echtem Fenster-Resize wieder dem Fenster; automatischer Rückfall auf Plain ohne TUI; in nicht erhöhter Shell erzwungenes `-SkipElevation`, damit kein UAC-Selbstneustart den Mitschnitt verlässt). Aufzeichnungen neben dem Tageslog im Benutzerprofil: `WinMaintenance-ConPTY_<Stempel>.log`, `WinMaintenance-ConPTY-RawANSI_<Stempel>.log` (ConPTY) bzw. `WinMaintenance-Mitschnitt-{Console,StdOut,StdErr,Metadaten}_<Stempel>.log` (Plain); Stempel wie Tageslog, bei Kollision mit Sekunden.
- `temp_WinMaintenance/` – temporäres Arbeitsverzeichnis eines Laufs neben `WinMaintenance.json` und `WinMaintenance.secrets` (im Repo unter `Scripts/`, im Bundle unter `Deploy/`, `.gitignore`); wird am Laufende vollständig entfernt, Fallback systemeigenes Temp.
- `EVENTIDS.md` – zentrale, verbindliche Übersicht über EventIDs, reguläre Exit-Codes und Teil-Exit-Codes; bei jeder Schritt-/Ereignisänderung mitpflegen.

## Befehle

Execution Policy dieses Rechners ist `AllSigned`. Jede Bash-Tool-Ausführung ist ein neuer Prozess; Skript-Aufrufe so einleiten: `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force; <Befehl>`.

```powershell
Invoke-Pester -Path .\Tests                                               # Tests
.\Tools\Invoke-TestsParallel.ps1                                          # Tests parallel (Pester Run.Parallel)
.\Tools\Invoke-TestsParallel.ps1 -Engine All                              # PS 5.1 und 7 gleichzeitig (6 Runspaces je Engine)
.\Tools\Invoke-Lint.ps1                                                   # Lint (kalt ~55-65 s, mit Cache ~1-3 s; -NoCache erzwingt kalt)
Test-ModuleManifest .\WinMaintenance\WinMaintenance.psd1                   # Manifest prüfen
.\Tools\measure-performance.ps1                                           # Zeitanalyse beider Engines
```

- Testversion ist Pester 6.3.0 (Assertion `Should -Be`); verbindlicher Pin steht in `PrivateData.WinMaintenance.PesterVersion` im Modulmanifest. CLI-Aktualisierung, `Tools/Invoke-TestsParallel.ps1`, `Tools/measure-performance.ps1` und Doku lesen den Wert. Installation Benutzerkontext: `Install-Module Pester -RequiredVersion 6.3.0 -Scope CurrentUser`. Bei Versionswechsel nur Manifestwert ändern; Pester 3.4 ist entfernt; höhere 6.x-Versionen als der Pin entfernt `Update-PesterModule` nach erfolgreicher Prüfung, damit `Import-Module Pester` nicht die ungetestete Version lädt.
- PSScriptAnalyzer wird in Schritt 13 (`Update-CliTool`) je Engine (PS 5.1 und 7) über PowerShell Gallery aktualisiert, nur wenn dort installiert; fehlt er, nichts installieren, Status `nicht installiert` mit Hinweis. Nach Installation prüft `Test-PSScriptAnalyzerModuleLoad` die neue Version in eigenem Prozess; bei Scheitern wird sie entfernt. Integrationstests setzen `WINMAINTENANCE_TEST_NO_SCRIPTANALYZER_UPDATE=1` (analog `WINMAINTENANCE_TEST_NO_PESTER_UPDATE=1`).
- Integrationstest-Environment: `WINMAINTENANCE_TEST_CONTEXT=Current` (Rechtekontextwechsel im Kindprozess überspringen), `WINMAINTENANCE_TEST_NO_ELEVATION=1` (kein UAC-Selbstneustart), `WINMAINTENANCE_TEST_NO_WSL=1` (WSL-Schritt gilt als übersprungen), `WINMAINTENANCE_TEST_NO_STORE_SCAN_WAIT=1` (kein echter Scan-Task, keine 15-s-Cache-Wartezeit im Store-Kindprozess), `WINMAINTENANCE_TEST_NO_STORE_WAIT=1` (Wartezeiten Store-Nachkontrolle), `WINMAINTENANCE_TEST_NO_MSI_WAIT=1` (MSI-Guard der Temp-Bereinigung überspringen, damit echte Installer den Lauf nicht beeinflussen).

**Erhöhte Tests bündeln:** UAC-Dialoge haben ca. 2 Minuten Zeitlimit und brechen dann ab. Mehrere erhöhte Tests nicht einzeln bestätigen, sondern **eine** Bestätigung für die ganze Reihe: entweder ein erhöhter Host mit Job-Warteschlange (Dateien unter `%TEMP%\opencode`, Ergebnis-JSON je Job) und sauberem Ende nach dem letzten Auftrag, oder – robuster bei Konsolen-schließenden Werkzeugen (z. B. `SDScan.exe /autoclose`) – eine geplante Aufgabe mit höchsten Rechten, die die Aktion in eigener Sitzung startet und am Ende entfernt wird. Beides überlebt einen Abbruch des aufrufenden Agenten-Prozesses und ist über eine Ergebnisdatei auswertbar.

## Regeln

1. **Wartungs-/Reparaturwerkzeuge sind Projektkern:** `sfc`, `DISM`, `cleanmgr`, `defrag`, `Start-MpScan`, `Update-MpSignature`, `winget upgrade`, `Install-WindowsUpdate` sind im Rahmen der automatisierten Wartung erlaubt. **Chocolatey nur als Administrator** (`Update-ChocolateyPackage` erhöht bei Bedarf via `Start-Process -Verb RunAs`; UAC bestätigen). **Conda nur im Benutzerkontext** (`Update-CondaPackage` de-eleviert bei Bedarf über temporäre Task-Scheduler-Aufgabe). **Registry-Schreibzugriffe** (`Set-ItemProperty`/`New-ItemProperty`, z. B. `StateFlags` für `cleanmgr`) nur nach Rückfrage/Bestätigung (Permission = ASK).
2. Neue Public-Funktion: Datei in `Public/` anlegen **und** in `FunctionsToExport` im Manifest eintragen, sonst schlägt der Test fehl.
3. Bei funktionalen Änderungen `ModuleVersion` im Manifest anheben (SemVer).
4. Approved Verbs (`Get-Verb`); `[CmdletBinding()]`, kommentarbasierte Hilfe (`.SYNOPSIS`, `.DESCRIPTION`, `.EXAMPLE`) für jede Public-Funktion.
5. Für systemändernde Aktionen `SupportsShouldProcess` + `$PSCmdlet.ShouldProcess()`.
6. Fehlerbehandlung wie `Scripts/WinMaintenance.ps1`: `try/catch` pro Schritt, EventLog-Eintrag, eigener Exit-Code je Schritt (Tabelle in README.md). **Exit-Code = Position des Schritts** (Schritt 1 = Code 1, Schritt 16 = Code 16); Schritt-Codes 1–89. Bei Einfügen/Entfernen/Umsortieren Codes bewusst mitziehen (Übersichtlichkeit vor Historie). Skripteigene übergeordnete Codes 90–99 (99 = UAC-Erhöhung abgebrochen/fehlgeschlagen, 98 = Fehler beim Finalisieren der Logdateien); weitere ab 97 abwärts ergänzen.
7. Adminrechte vor erhöhten Operationen prüfen (`Test-IsElevated`/`Test-IsUnelevated`, darunter `WindowsPrincipal.IsInRole(Administrator)`).
8. `*.ps1/*.psm1/*.psd1` immer als **UTF-8 mit BOM**, CRLF (`.gitattributes`). PS 5.1 liest BOM-lose Dateien als ANSI; Zeichen wie `→`/`–` zerfallen in Bytes, die als Anführungszeichen gelten → Parse-Fehler. Write-Tool schreibt BOM-los: danach BOM nachrüsten, z. B. `[IO.File]::WriteAllText($p, [IO.File]::ReadAllText($p), (New-Object Text.UTF8Encoding $true))`. Kein `New-ModuleManifest` direkt ins Repo (erzeugt UTF-16).
9. Kein `Write-Host` in Modulfunktionen (dort `Write-Verbose`/`Write-Information` und Objekte zurückgeben); in `Scripts/` ist `Write-Host` für Statusausgabe erlaubt.
10. Externe Werkzeuge (`choco`, `winget`, `conda`, `PSWindowsUpdate`) sind optional; Verfügbarkeit mit `Get-Command -ErrorAction SilentlyContinue` prüfen.
11. `PSWindowsUpdate` darf bei Bedarf nachinstalliert werden (`Install-Module PSWindowsUpdate -Scope CurrentUser`), aber erst **nach Rückfrage/Bestätigung** (Permission = ASK). Ohne Modul überspringt `Install-PendingWindowsUpdate` den Schritt mit Warnung (Warnung Schritts 17, siehe `EVENTIDS.md`).
12. **Commits nur nach ausdrücklicher Freigabe, danach automatisch pushen:** Änderungen umsetzen, verifizieren (Tests, Lint, Diff), auf Bestätigung für den Commit warten – kein automatisches `git commit`. Erfolgreicher Commit wird ohne weitere Nachfrage gepusht.
13. **Geheimnisse** (Passwörter, Tokens) nie in Logs, Fehlermeldungen, Kommandozeilen oder Commits. Lokal DPAPI-verschlüsselt (z. B. `ConvertFrom-SecureString`) in gemeinsamer `WinMaintenance.secrets` parallel zum aufrufenden Skript: Kopfzeile mit Erstellungs-/Änderungsversion und -datum, je Geheimnis `schlüssel=<DPAPI-Hex>`, kein JSON. Datei und Staging-Ordner per `.gitignore` ausgeschlossen, nicht im Deploy-Bundle/ZIP. Altbestände unter `.secrets/` nicht lesen/migrieren; Verlust unkritisch. Klartext nur im Speicher, so lange wie nötig.
14. **Doppelte Engine-Unterstützung:** Alle Funktionen/Tests laufen unter Windows PowerShell 5.1 und PowerShell 7. Pester-6 `Should -Throw` ist nicht geprüft; Ausnahmeprüfungen als `try/catch` mit `Should -Match` bzw. `Should -Not -BeNullOrEmpty` formulieren.
15. **EventIDs/Exit-Codes zentral pflegen:** `EVENTIDS.md` ist verbindliche Quelle für EventIDs, reguläre und Teil-Exit-Codes. Neue/umsortierte Schritte, neue Warnungen/Fehler/generische Ereignisse erfordern im selben Commit: passende `-StepId` an `Start-MaintenanceStep`/`Complete-MaintenanceStep`; `-EventID (Get-MaintenanceStepEventId -StepId <n> -Kind <art>)` an allen Schrittmeldungen statt hartkodierter EventIDs; Aktualisierung von `EVENTIDS.md`, `README.md`, `Tests\WinMaintenance.EventIds.Tests.ps1`. Tests prüfen, dass jede verwendete EventID dokumentiert ist und Schrittbereiche passen. Keine historischen 9xxx-Nummern fortführen; bis Version 1.0 gilt Konsistenz vor Historie.
16. **KI-Hilfsmittel ausweisen, nicht als Co-Autor:** OpenCode (Open-Source-Coding-Agent von Anomaly, opencode.ai) in Commits mit `Assisted-by: OpenCode`; menschlicher Autor bleibt Urheber und verantwortlich (DCO). Details in `AUTHORS.md`. Keine `Co-authored-by`-Zeile für Werkzeuge.
17. **Release nach Versionsbump automatisch auslösen:** Ändert ein Push `ModuleVersion` im Manifest (`WinMaintenance\WinMaintenance.psd1`), unmittelbar nach dem Push den Tag `v<ModuleVersion>` setzen und pushen. Tag startet `.github/workflows/release.yml`, der Deploy-Bundle prüft und `Deploy\WinMaintenance-<Version>.zip` als Release-Asset veröffentlicht. Reine Ergänzungen von Hilfsdokumenten (README, AGENTS.md, AUTHORS.md, Kommentare, Tests ohne Versionsbump) lösen keinen Release aus. Tag setzen/pushen gehört ohne erneute Rückfrage zum selben Arbeitsschritt wie der Commit-Push.

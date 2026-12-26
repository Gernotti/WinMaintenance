# AGENTS.md – WinMaintenance

Anweisungen für KI-Agenten, die in diesem Repository arbeiten.

## Projekt

PowerShell-Modul und Skripte zur Windows-Wartung (SFC/DISM, Bereinigung,
Defragmentierung, Chocolatey/winget/Windows Update, Defender, EventLog-Logging).
Zielplattform: Windows 10/11, Windows PowerShell 5.1 (PowerShell 7 kompatibel).
Sprache in Kommentaren, Meldungen und Doku: Deutsch. Bezeichner (Funktionen,
Variablen, Parameter): Englisch nach PowerShell-Konvention.
Das Vollwartungsskript `Scripts/WinMaintenance.ps1` startet sich bei fehlender
Erhöhung selbst per UAC neu; die Modulfunktionen setzen den passenden
Rechtekontext (Choco erhöht; Conda inkl. aller Environments außer `base`,
Store und Abschluss im Benutzerkontext).

Das Projekt besteht ausschließlich aus diesem Verzeichnis (`WinMaintenance/`).
Die benachbarten Ordner auf derselben Ebene gehören zu unabhängigen
Projekten: keine Bezüge, Kopien oder Abhängigkeiten zwischen ihnen
herstellen.

## Layout

- `WinMaintenance/` – Modul. `Public/` = exportierte Funktionen, `Private/` = interne Helfer.
  Eine Funktion pro Datei, Dateiname == Funktionsname (`Verb-Noun.ps1`).
- `Scripts/` – eigenständige, direkt ausführbare Wartungsskripte.
- `Tests/` – Pester-Tests (`*.Tests.ps1`).
- `Reports/` – **lokaler Ordner, nicht im Repository** (per `.gitignore`
  ausgeschlossen): dauerhafte Berichte mit Maschinendaten, Markdown/CSV als
  Quelle, ODT/ODS als lesbare Fassung (Erzeugung über die UNO-API, siehe
  `Tools/build-report.py` und `Tools/build-performance-report.py`) sowie die
  Ideen-/Backlog-Sammlung `Reports/IDEAS.md` mit noch ungeklärtem Status.
- `Tools/` - Hilfsskripte außerhalb des Moduls: `Invoke-Lint.ps1` (Lint),
  `Invoke-TestsParallel.ps1` (Tests parallel über Pester `Run.Parallel`),
  `measure-performance.ps1` (Zeitanalyse beider Engines),
  `build-report.py` und `build-performance-report.py` (LibreOffice-Pendants,
  mit dem Python von LibreOffice ausführen), `ConPTY-Recorder.py`
  (Pseudo-Konsole für TUI-Läufe, benötigt pywinpty; Timeline ohne reine
  TUI-Fortschrittsframes, RawANSI vollständig) und
  `Start-RecordedRun.ps1` (Starter für ConPTY und den einfachen
  Prozessmitschnitt; Engine, Rechtekontext und Quelle `Repo`/`Deploy` über
  Schalter, optionale Startgröße `-Columns`/`-Rows` oder `-RandomSize`
  (100–140 Spalten, 25–39 Zeilen), die nach echtem Fenster-Resize wieder dem
  Fenster folgt; automatischer Rückfall auf Plain ohne TUI; in nicht erhöhter
  Shell erzwingt er `-SkipElevation`, damit kein UAC-Selbstneustart den
  Mitschnitt verlässt).
  Die Aufzeichnungen landen im Benutzerprofil
  neben dem Tageslog: `WinMaintenance-ConPTY_<Stempel>.log` und
  `WinMaintenance-ConPTY-RawANSI_<Stempel>.log` (ConPTY) bzw.
  `WinMaintenance-Mitschnitt-{Console,StdOut,StdErr,Metadaten}_<Stempel>.log`
  (Plain); Stempel wie beim Tageslog, bei Kollision mit Sekunden.
- `temp_WinMaintenance/` – temporäres Arbeitsverzeichnis eines Laufs neben
  `WinMaintenance.json` und `WinMaintenance.secrets` (im Repo unter `Scripts/`,
  im Bundle unter `Deploy/`, per `.gitignore` ausgeschlossen). Wird am Laufende
  vollständig entfernt; Fallback ist das systemeigene Temp-Verzeichnis.
- `EVENTIDS.md` – zentrale, verbindliche Übersicht über EventIDs, reguläre
  Exit-Codes und Teil-Exit-Codes. Wird bei jeder Schritt-/Ereignisänderung
  mitgepflegt.

## Befehle

Die Execution Policy dieses Rechners ist `AllSigned`. Jede Bash-Tool-Ausführung ist ein
neuer Prozess, daher Skript-Aufrufe immer so einleiten:
`Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force; <Befehl>`

```powershell
Invoke-Pester -Path .\Tests                                               # Tests
.\Tools\Invoke-TestsParallel.ps1                                          # Tests parallel (Pester Run.Parallel)
.\Tools\Invoke-TestsParallel.ps1 -Engine All                              # PS 5.1 und 7 gleichzeitig (6 Runspaces je Engine)
.\Tools\Invoke-Lint.ps1                                                   # Lint (kalt ~55-65 s, mit Cache ~1-3 s; -NoCache erzwingt kalt)
Test-ModuleManifest .\WinMaintenance\WinMaintenance.psd1                   # Manifest prüfen
.\Tools\measure-performance.ps1                                           # Zeitanalyse beider Engines
```

Testversion ist Pester 6.3.0 (Assertion-Syntax `Should -Be`). Die verbindliche Version steht zentral im Modulmanifest unter `PrivateData.WinMaintenance.PesterVersion`; CLI-Aktualisierung, `Tools/Invoke-TestsParallel.ps1`, `Tools/measure-performance.ps1` und die Dokumentation lesen diesen Wert. Installation im Benutzerkontext: `Install-Module Pester -RequiredVersion 6.3.0 -Scope CurrentUser`. Bei einem Versionswechsel muss nur der Manifestwert angepasst werden; die genannten Stellen ziehen automatisch mit. Pester 3.4 wurde von diesem Rechner entfernt. Höhere 6.x-Versionen als der Pin entfernt `Update-PesterModule` nach erfolgreicher Prüfung, damit ein einfaches `Import-Module Pester` nicht die ungetestete Version lädt.
PSScriptAnalyzer wird in Schritt 13 (`Update-CliTool`) je Engine (Windows PowerShell 5.1 und PowerShell 7) über die PowerShell Gallery aktualisiert, aber nur, wenn er dort bereits installiert ist. Fehlt er in einer Engine, wird nichts installiert; der Status lautet `nicht installiert` mit Installationshinweis. Nach der Installation prüft `Test-PSScriptAnalyzerModuleLoad` die neue Version in einem eigenen Prozess; scheitert das, wird sie wieder entfernt. Integrationstests setzen `WINMAINTENANCE_TEST_NO_SCRIPTANALYZER_UPDATE=1` (analog `WINMAINTENANCE_TEST_NO_PESTER_UPDATE=1`).
Der Integrationstest setzt `WINMAINTENANCE_TEST_CONTEXT=Current`, um den
Rechtekontextwechsel im Kindprozess zu überspringen, sowie
`WINMAINTENANCE_TEST_NO_ELEVATION=1`, damit sich das Skript im Kindprozess nicht
per UAC neu startet, und `WINMAINTENANCE_TEST_NO_WSL=1`, damit der WSL-Schritt
ohne echtes WSL als übersprungen gilt. `WINMAINTENANCE_TEST_NO_STORE_SCAN_WAIT=1`
verhindert im Kindprozess des Store-Schritts den Start des echten Scan-Tasks und
die 15-sekündige Cache-Wartezeit. `WINMAINTENANCE_TEST_NO_STORE_WAIT=1`
überspringt die Wartezeiten der Store-Nachkontrolle;
`WINMAINTENANCE_TEST_NO_MSI_WAIT=1` überspringt den MSI-Guard der
Temp-Bereinigung, damit ein echter Installer auf dem Testrechner den Lauf
nicht beeinflusst.

**Erhöhte Tests bündeln:** UAC-Dialoge haben ein Zeitlimit von rund zwei Minuten
und brechen dann ab. Wenn mehrere Tests Erhöhung brauchen, nicht pro Test einen
Dialog erzeugen, sondern **eine** Bestätigung für die ganze Reihe:

- entweder ein erhöhter Host, der eine Job-Warteschlange abarbeitet (Dateien
  unter `%TEMP%\opencode`, Ergebnis-JSON je Job) und nach dem letzten Auftrag
  sauber beendet wird,
- oder – robuster bei Werkzeugen, die ihre Konsole schließen (z. B.
  `SDScan.exe /autoclose`) – eine geplante Aufgabe mit höchsten Rechten, die die
  erhöhte Aktion in einer eigenen Sitzung startet und am Ende wieder entfernt
  wird.

Beides überlebt einen Abbruch des aufrufenden Agenten-Prozesses und lässt sich
über eine Ergebnisdatei auswerten.

## Regeln

1. **Wartungs-/Reparaturwerkzeuge sind Kern des Projekts**: `sfc`, `DISM`,
   `cleanmgr`, `defrag`, `Start-MpScan`, `Update-MpSignature`, `winget upgrade`
   und `Install-WindowsUpdate` sind erlaubt – die Ausführung geschieht im Rahmen
   der automatisierten Wartung (Skript `Scripts/WinMaintenance.ps1` oder
   Einzelschritte). **Chocolatey (choco) ausschließlich mit Administrator-Rechten
   ausführen** – `Update-ChocolateyPackage` erhöht bei Bedarf automatisch
   (`Start-Process -Verb RunAs`; UAC bestätigen). **Conda ausschließlich im
   Benutzerkontext ausführen** – `Update-CondaPackage` de-eleviert bei Bedarf
   über eine temporäre Aufgabe im Task Scheduler. **Registry-Schreibzugriffe**
   (`Set-ItemProperty`/`New-ItemProperty`, z. B. `StateFlags` für `cleanmgr`)
   nur nach Rückfrage/Bestätigung ausführen (Permission = ASK).
2. Neue Public-Funktion: Datei in `Public/` anlegen **und** in
   `FunctionsToExport` im Manifest eintragen, sonst schlägt der Test fehl.
3. Bei funktionalen Änderungen `ModuleVersion` im Manifest anheben (SemVer).
4. Approved Verbs verwenden (`Get-Verb`). `[CmdletBinding()]`, kommentarbasierte
   Hilfe (`.SYNOPSIS`, `.DESCRIPTION`, `.EXAMPLE`) für jede Public-Funktion.
5. Für Aktionen mit Systemänderung `SupportsShouldProcess` + `$PSCmdlet.ShouldProcess()`.
6. Fehlerbehandlung wie in `Scripts/WinMaintenance.ps1`: `try/catch` pro Schritt,
   EventLog-Eintrag, eigener Exit-Code je Schritt (Tabelle in README.md).
   **Der Exit-Code entspricht der Position des Schritts** im Ablauf
   (Schritt 1 = Code 1, Schritt 16 = Code 16). Schritt-Codes belegen den
   Bereich 1 bis 89. Wird ein Schritt eingefügt, entfernt oder umsortiert,
   werden die Codes bewusst mitgezogen – Übersichtlichkeit hat Vorrang vor
   der historischen Bedeutung einzelner Codes. Skripteigene übergeordnete
   Codes belegen den Bereich 90 bis 99 (99 = UAC-Erhöhung
   abgebrochen/fehlgeschlagen, 98 = Fehler beim Finalisieren der
   Logdateien); weitere übergeordnete Codes ab 97 abwärts ergänzen.
7. Adminrechte prüfen, bevor erhöhte Operationen gestartet werden
   (`Test-IsElevated`/`Test-IsUnelevated`; darunter
   `WindowsPrincipal.IsInRole(Administrator)`).
8. `*.ps1/*.psm1/*.psd1` **immer als UTF-8 mit BOM** speichern, CRLF (siehe `.gitattributes`).
   Windows PowerShell 5.1 liest BOM-lose Dateien als ANSI; Zeichen wie `→` oder `–`
   zerfallen dann in Bytes, die als Anführungszeichen interpretiert werden -> Parse-Fehler.
   Der Write-Tool-Standard ist BOM-los: nach dem Schreiben BOM nachrüsten, z. B.
   `[IO.File]::WriteAllText($p, [IO.File]::ReadAllText($p), (New-Object Text.UTF8Encoding $true))`.
   Kein `New-ModuleManifest` direkt ins Repo schreiben – es erzeugt UTF-16.
9. Kein `Write-Host` in Modulfunktionen (dort `Write-Verbose`/`Write-Information`
   und Objekte zurückgeben); in `Scripts/` ist `Write-Host` für Statusausgabe erlaubt.
10. Externe Werkzeuge (`choco`, `winget`, `conda`, `PSWindowsUpdate`) sind optional –
    Verfügbarkeit mit `Get-Command -ErrorAction SilentlyContinue` prüfen.
11. `PSWindowsUpdate` darf bei Bedarf nachinstalliert werden
    (`Install-Module PSWindowsUpdate -Scope CurrentUser`), jedoch erst **nach
    Rückfrage/Bestätigung** (Permission = ASK). Ohne das Modul überspringt
    `Install-PendingWindowsUpdate` den Schritt mit einer Warnung (Warnung des
    Schritts 17, siehe `EVENTIDS.md`).
12. **Commits nur nach ausdrücklicher Freigabe, danach automatisch pushen.**
    Änderungen umsetzen, verifizieren (Tests, Lint, Diff) und dann auf
    Bestätigung für den Commit warten – kein automatisches `git commit`.
    Ein erfolgreicher Commit wird anschließend automatisch gepusht, ohne
    weitere Nachfrage.
13. **Geheimnisse** (Passwörter, Tokens) nie in Logs, Fehlermeldungen,
    Kommandozeilenargumente oder Commits schreiben. Lokale Geheimnisse
    DPAPI-verschlüsselt (z. B. `ConvertFrom-SecureString`) in der gemeinsamen
    Secrets-Datei `WinMaintenance.secrets` parallel zum aufrufenden Skript
    ablegen: eine Kopfzeile mit Erstellungs-/Änderungsversion und -datum, je
    Geheimnis eine Zeile `schlüssel=<DPAPI-Hex>`; kein JSON. Datei und
    Staging-Ordner sind per `.gitignore` ausgeschlossen und gehören nicht ins
    Deploy-Bundle oder die ZIP. Altbestände unter `.secrets/` werden nicht
    gelesen oder migriert; ein Verlust der Datei ist unkritisch. Klartext nur im
    Speicher und nur so lange wie nötig.
14. **Doppelte Engine-Unterstützung**: Alle Funktionen und Tests müssen sowohl unter
    Windows PowerShell 5.1 als auch unter PowerShell 7 laufen. Pester 6 `Should -Throw` ist nicht geprueft; Ausnahmepruefungen daher als `try/catch` mit
    `Should -Match` bzw. `Should -Not -BeNullOrEmpty` formulieren.
15. **EventIDs und Exit-Codes zentral pflegen**: `EVENTIDS.md` ist die verbindliche
    Quelle für EventIDs, reguläre Exit-Codes und Teil-Exit-Codes. Neue oder
    umsortierte Schritte, neue Warnungen/Fehler und neue generische Ereignisse
    erfordern im selben Commit:
    - die passende `-StepId` an `Start-MaintenanceStep` und
      `Complete-MaintenanceStep`,
    - `-EventID (Get-MaintenanceStepEventId -StepId <n> -Kind <art>)` an
      allen Schrittmeldungen statt hartkodierter EventIDs,
    - die Aktualisierung von `EVENTIDS.md`, `README.md` und
      `Tests\WinMaintenance.EventIds.Tests.ps1`.
    Die Tests prüfen, dass jede im Code verwendete EventID dokumentiert ist und
    die Schrittbereiche zusammenpassen. Keine historischen 9xxx-Nummern
    fortführen; bis Version 1.0 gilt Konsistenz vor Historie.

16. **KI-Hilfsmittel als Hilfsmittel ausweisen, nicht als Co-Autor**: OpenCode
    (Open-Source-Coding-Agent von Anomaly, opencode.ai) wird in Commits mit
    `Assisted-by: OpenCode` geführt; der menschliche Autor bleibt
    Urheber und verantwortlich (DCO). Details in `AUTHORS.md`. Keine
    `Co-authored-by`-Zeile für Werkzeuge.

17. **Release nach Versionsbump automatisch auslösen**: Ändert ein Push die
    `ModuleVersion` im Manifest (`WinMaintenance\WinMaintenance.psd1`), wird
    unmittelbar nach dem Push des Commits der Tag `v<ModuleVersion>` gesetzt
    und gepusht. Der Tag startet den Release-Workflow
    (`.github/workflows/release.yml`), der das Deploy-Bundle prüft und
    `Deploy\WinMaintenance-<Version>.zip` als Release-Asset veröffentlicht.
    Reine Ergänzungen von Hilfsdokumenten (README, AGENTS.md, AUTHORS.md,
    Kommentare, Tests ohne Versionsbump) lösen keinen Release aus. Das Setzen
    und Pushen des Tags gehört zum selben Arbeitsschritt wie der Push des
    Commits; eine erneute Rückfrage ist dafür nicht nötig.

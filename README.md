# WinMaintenance

PowerShell-Werkzeuge zur automatisierten Windows-Wartung: Systemdateireparatur
(SFC/DISM), Datenträgerbereinigung, Defragmentierung, Paket-Updates
(Chocolatey, Conda, winget, Windows Update), Defender-Scan und EventLog-Logging.

## Struktur

```
.
├── WinMaintenance/            Modul
│   ├── WinMaintenance.psd1    Manifest (Version, Exporte)
│   ├── WinMaintenance.psm1    Root-Modul (lädt Public/ und Private/)
│   ├── Public/                exportierte Funktionen (eine Datei pro Funktion)
│   └── Private/               interne Hilfsfunktionen
├── Scripts/                   eigenständige Skripte
│   └── WinMaintenance.ps1     Vollwartung (10 Schritte, EventLog, Exit-Codes)
├── Tests/                     Pester-Tests
├── AGENTS.md                  Arbeitsanweisungen für KI-Agenten (OpenCode)
├── Ideas.md                   Ideen & Backlog (ungeklärter Status)
├── opencode.json              OpenCode-Projektkonfiguration
└── PSScriptAnalyzerSettings.psd1
```

## Voraussetzungen

- Windows 10/11, Windows PowerShell 5.1 oder PowerShell 7+
- Für die Vollwartung: normale oder erhöhte PowerShell – die Erhöhung wird bei
  Bedarf per UAC angefordert. Einzelschritte mit Systemänderung benötigen
  weiterhin eine erhöhte PowerShell.
- Task-Scheduler-Dienst (für `Update-CondaPackage` und `Clear-DevCache` im
  Benutzerkontext)
- Optional: `PSWindowsUpdate` (für `Get-WindowsUpdate`), Chocolatey, Conda, winget.
  Fehlt `PSWindowsUpdate`, überspringt `Install-PendingWindowsUpdate` den Schritt
  mit einer Warnung. Nachinstallation nach Rückfrage:
  `Install-Module PSWindowsUpdate -Scope CurrentUser`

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
Invoke-SfcScan -StepName 'SFC (erste Runde)'
Repair-ComponentStore
Invoke-DiskCleanup
Optimize-Drive
Update-ChocolateyPackage
Update-CliTool
Update-CondaPackage
Clear-DevCache
```

Alle Ausgaben werden in die Tageslogdatei
`%USERPROFILE%\WinMaintenance_YYYY-MM-DD.log` geschrieben. Pro Lauf entsteht
eine eigene Datei: Eine bereits bestehende Tagesdatei wird beim Start
archiviert, zuerst als `...a.log`, falls belegt als `...b.log` usw. (danach
`aa`, `ab`, …). Die aktuelle Datei enthält damit immer den neuesten Lauf, `a`
den ältesten des Tages. Die Datei wird als UTF-8
mit BOM geschrieben. NUL-Zeichen, Fortschrittsbalken und mehrfache Leerzeilen
werden beim Schreiben bereinigt; die Defender-Abschnitte enthalten ein kurzes
Ergebnis, die letzte Zeile ist der Abschnitt `Zusammenfassung`. Die
winget-Ausgabe wird als UTF-8 dekodiert. Die Vollwartung schreibt zusätzlich
ins Windows-EventLog (Quelle `FullMaintenanceScript`).

Nach jedem Schritt erscheint im Konsolenfenster eine Statuszeile mit Dauer und
Exit-Code, z. B. `SFC (erste Runde) in 12,3 Sekunden abgeschlossen, Exit-Code = 0`.

### Exit-Codes von `WinMaintenance.ps1`

Der Exit-Code entspricht der **Position des Schritts** im Ablauf: Schritt 1 = 1,
Schritt 12 = 12. Wird ein Schritt eingefügt, entfernt oder umsortiert, werden
die Codes bewusst mitgezogen – Übersichtlichkeit hat Vorrang vor der
historischen Bedeutung einzelner Codes. Der Code für eine abgebrochene
Erhöhung folgt jeweils auf den letzten Schritt-Code (aktuell 13).

| Pos | Code | Schritt                          | Modulfunktion                  |
|----:|-----:|----------------------------------|--------------------------------|
| 1    | 1    | Datenträgerbereinigung           | `Invoke-DiskCleanup`           |
| 2    | 2    | SFC (erste Runde)                | `Invoke-SfcScan`               |
| 3    | 3    | DISM RestoreHealth               | `Repair-ComponentStore`        |
| 4    | 4    | SFC (zweite Runde)               | `Invoke-SfcScan`               |
| 5    | 5    | Defragmentierung                 | `Optimize-Drive`               |
| 6    | 6    | Chocolatey Upgrade               | `Update-ChocolateyPackage`     |
| 7    | 7    | CLI-Tools aktualisieren          | `Update-CliTool`               |
| 8    | 8    | Conda Update                     | `Update-CondaPackage`          |
| 9    | 9    | Entwickler-Caches leeren         | `Clear-DevCache`               |
| 10   | 10   | Windows Update                   | `Install-PendingWindowsUpdate` |
| 11   | 11   | Defender Update + Schnellscan    | `Invoke-DefenderMaintenance`   |
| 12   | 12   | Microsoft Store Updates (winget) | `Update-StoreApplication`      |
| 13   | –    | Zusammenfassung                  | `Stop-WindowsMaintenance`      |

Exit-Code **0** bedeutet Erfolg. Die Zusammenfassung hat keinen eigenen
Fehlercode; sie protokolliert den endgültigen Gesamt-Exit-Code. Exit-Code **13**
bedeutet, dass die UAC-Erhöhung abgebrochen oder fehlgeschlagen ist; es wurde
kein Wartungsschritt ausgeführt.

## Modulfunktionen

### Öffentliche Funktionen (`Public/`)

| Funktion                       | Zweck                                                        |
|--------------------------------|--------------------------------------------------------------|
| `Start-WindowsMaintenance`     | Sitzung starten: EventLog-Quelle, Logverzeichnis, Stopwatch  |
| `Invoke-SfcScan`               | Systemdateiprüfung (`sfc /scannow`)                          |
| `Repair-ComponentStore`        | Komponentenstore reparieren (`DISM /RestoreHealth`)          |
| `Invoke-DiskCleanup`           | Datenträgerbereinigung (`cleanmgr /sagerun:1`)               |
| `Optimize-Drive`              | Defragmentierung (HDD) bzw. Retrim/TRIM (SSD)                |
| `Update-ChocolateyPackage`    | `choco upgrade all -y` (bei Bedarf erhöht, UAC)              |
| `Update-CliTool`              | `llama.exe update`, `opencode update` (Benutzerkontext)      |
| `Update-CondaPackage`         | conda + alle Environments außer `base` (Benutzerkontext)     |
| `Clear-DevCache`              | Entwickler-Caches leeren (pip, NuGet; Benutzerkontext)       |
| `Invoke-DefenderMaintenance`  | Defender-Signaturen + Schnellscan                            |
| `Install-PendingWindowsUpdate`| Windows-Updates (PSWindowsUpdate; fehlt es: Skip)             |
| `Update-StoreApplication`     | Microsoft-Store-Updates über `winget` (Benutzerkontext)      |
| `Stop-WindowsMaintenance`     | Zusammenfassung/EventLog (Benutzerkontext)                   |

Fehlt `PSWindowsUpdate`, schreibt `Install-PendingWindowsUpdate` eine Warnung
(EventID 9920) und überspringt den Schritt; der restliche Wartungslauf bleibt
unberührt. Die Nachinstallation erfolgt nach Rückfrage (siehe
`AGENTS.md`, Regel 11).

`Optimize-Drive` verarbeitet ausschließlich `NTFS`, `ReFS`, `FAT`, `FAT32` und
`exFAT`; andere Dateisysteme (z. B. `ext4`, `btrfs`, `XFS`, `APFS`) werden ohne
Tool-Aufruf übersprungen. Festplatten werden defragmentiert, SSDs erhalten einen
Retrim/TRIM; die Ausgabe wird mit einer Abschnittsüberschrift je Laufwerk in die
Tageslogdatei geschrieben.

Hinweis: Microsoft dokumentiert für `defrag` nur NTFS, ReFS, FAT und FAT32.
exFAT ist bewusst in der Whitelist enthalten; scheitert `defrag` auf einem
exFAT-Volume, steht die Meldung in der Tageslogdatei, der Schritt läuft weiter.

`Update-CondaPackage` aktualisiert zuerst `conda` selbst und danach alle
registrierten Environments außer `base` mit `conda update --all -y -p <Pfad>`.
Schlägt ein Environment fehl, werden die übrigen weiterhin versucht; der Schritt
schlägt am Ende fehl.

`Clear-DevCache` führt die in `Private/Get-DevCacheDefinition.ps1` hinterlegten
Cache-Bereinigungen aus (derzeit `python -m pip cache purge` und
`dotnet nuget locals all --clear`). Eine weitere Cache-Bereinigung ergänzt man
durch einen zusätzlichen Eintrag in dieser Liste; `Clear-DevCache` selbst muss
nicht geändert werden:

```powershell
[pscustomobject]@{
    Name        = 'eindeutiger Name'   # für -Name
    Command     = 'befehl-oder-pfad'
    Arguments   = @('argument1', 'argument2')
    Description = 'kurze Beschreibung'
}
```

Fehlt ein Werkzeug, wird der Eintrag übersprungen; schlägt eine Bereinigung
fehl, laufen die übrigen weiter und der Schritt schlägt am Ende fehl. Der
Abschluss steht als Zeile `Caches: X bereinigt, Y übersprungen, Z fehlgeschlagen`
im Log.

`Update-CliTool` aktualisiert Kommandozeilentools über deren eigenen
Update-Befehl (derzeit `llama.exe update` und `opencode update`). Auch hier
genügt für ein weiteres Werkzeug ein zusätzlicher Eintrag in
`Private/Get-CliToolDefinition.ps1` mit demselben Schema (`Name`, `Command`,
`Arguments`, `Description`). Fehlt ein Werkzeug, wird es übersprungen; Fehler
werden gesammelt und der Schritt schlägt am Ende fehl. Der Abschluss steht als
Zeile `CLI-Tools: X aktualisiert, Y übersprungen, Z fehlgeschlagen` im Log.

### Rechtekontexte

- `Update-ChocolateyPackage`: Läuft der Aufrufer nicht erhöht, wird `choco` über
  `Start-Process -Verb RunAs` in einem erhöhten Prozess gestartet
  (UAC-Bestätigung erforderlich).
- `Update-CondaPackage`: Aktualisiert zuerst `conda` selbst und danach alle
  registrierten Environments außer `base`. Läuft der Aufrufer erhöht, wird der
  gesamte Ablauf über eine temporäre geplante Aufgabe im Benutzerkontext
  ausgeführt. Die Aufgabe wird nach dem Lauf entfernt; Voraussetzung ist der
  laufende Task-Scheduler-Dienst. Der Installationsort wird über `CONDA_EXE`,
  `_CONDA_ROOT`, den `PATH` und bekannte Anaconda-/Miniconda-Orte ermittelt;
  abweichend kann `-CondaRoot` angegeben werden.
- `Update-StoreApplication` und `Stop-WindowsMaintenance`: laufen im
  Benutzerkontext. Das Skript führt Schritt 10 und den Abschluss in einem
  de-elevierten Kindprozess aus. Beide schreiben direkt in die Tageslogdatei.

### Interne Hilfsfunktionen (`Private/`)

`Write-MaintenanceEvent` (EventLog), `Start-MaintenanceStep` /
`Complete-MaintenanceStep` (Zeitmessung + EventID 2000/2001),
`Initialize-MaintenanceEventLog` (EventLog-Quelle),
`Write-MaintenanceLogSection` (Abschnittsüberschriften in der Tageslogdatei),
`Get-MaintenanceLogArchivePath` (Archivname `a`, `b`, …, `aa` für eine
bestehende Tagesdatei),
`Get-DevCacheDefinition` (Liste der Cache-Bereinigungen für `Clear-DevCache`),
`Get-CliToolDefinition` (Liste der CLI-Aktualisierungen für `Update-CliTool`),
`Get-DiskMediaType` (Zuordnung Volume -> physischer Datenträger),
`Resolve-CondaExecutable` (Conda-Installation finden) sowie
`Test-IsElevated` / `Test-IsUnelevated` und die Kontexthelfer
(`New-ContextCommandWrapper`, `Invoke-ElevatedCommand`,
`Invoke-UnelevatedCommand`). Alle EventIDs sind mit den
bestehenden Integrationstests abgestimmt.

## Systemdateien manuell reparieren (SFC + DISM)

Schritte 1–3 der Vollwartung stimmen mit dem manuellen Ablauf überein. Die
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

## Ideen & Backlog

`Ideas.md` ist das Sammelbecken für Ideen und ToDos mit noch ungeklärtem
Status. Jeder Eintrag trägt einen Status (`Idee`, `Geplant`, `In Arbeit`,
`Verworfen`); umgesetzte Einträge werden entfernt (Historie im Git-Verlauf),
geklärte größere Themen wandern in ein GitHub-Issue.

## Entwicklung

```powershell
# Falls die Execution Policy AllSigned/Restricted ist, nur für diese Sitzung freischalten:
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force

# Tests (Pester 3.4 ist vorinstalliert)
Invoke-Pester -Path .\Tests

# Statische Analyse (einmalig: Install-Module PSScriptAnalyzer -Scope CurrentUser)
Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1
```

Neue Funktionen kommen als eigene Datei nach `WinMaintenance\Public\<Verb-Noun>.ps1`
und werden in `FunctionsToExport` im Manifest eingetragen.

**Encoding:** Alle `*.ps1`/`*.psm1`/`*.psd1` als UTF-8 **mit BOM** speichern. Windows
PowerShell 5.1 interpretiert BOM-lose UTF-8-Dateien als ANSI; Sonderzeichen wie `→`
führen dann zu Parse-Fehlern.

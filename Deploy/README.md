# WinMaintenance – Deploy-Paket

Dieses Verzeichnis enthält das lauffähige Einzelpaket der Windows-Wartung.
Es ist für die Weitergabe gedacht; die Entwicklungsdateien liegen außerhalb.

## Start

```powershell
powershell -ExecutionPolicy Bypass -File .\WinMaintenance.ps1
```

Die Execution Policy `AllSigned` auf vielen Rechnern würde das unsignierte
Skript blockieren. Deshalb ist der Start mit `-ExecutionPolicy Bypass`
dokumentiert. Das Skript fordert bei Bedarf selbst Administratorrechte per UAC
an.

Das Bundle meldet sich in der Log-Kopfzeile mit dem Zusatz `(Single-File)`
(z. B. `V0.43.1 (Single-File)`) und im TUI mit der Endung `sf`
(z. B. `v0.43.1sf`); die Entwicklungsvariante bleibt ohne Zusatz. Damit sind
Logs beider Varianten eindeutig zuzuordnen.

## Dateien

| Datei | Bedeutung |
|---|---|
| `WinMaintenance.ps1` | Das gebündelte Wartungsskript (Single-File-Bundle). |
| `WinMaintenance-<version>.zip` | Dasselbe Paket als ZIP zur Weitergabe. |
| `SHA256SUMS.txt` | SHA256 des Bundles. |
| `LICENSE-MIT`, `LICENSE-APACHE` | Lizenztexte (MIT OR Apache-2.0). |
| `.module/` | Wird bei Bedarf aus dem Bundle extrahiert und nach dem Lauf wieder entfernt. |

## Kommandozeilenoptionen

```powershell
powershell -ExecutionPolicy Bypass -File .\WinMaintenance.ps1 -UseSavedConfig
powershell -ExecutionPolicy Bypass -File .\WinMaintenance.ps1 -AllSteps -IncludeAllOptions -SkipWslUpdate
powershell -ExecutionPolicy Bypass -File .\WinMaintenance.ps1 -SkipElevation
powershell -ExecutionPolicy Bypass -File .\WinMaintenance.ps1 -ConfigAction Backup
powershell -ExecutionPolicy Bypass -File .\WinMaintenance.ps1 -Help
```

- `-UseSavedConfig` startet mit der gespeicherten `WinMaintenance.json` ohne TUI.
- `-AllSteps` startet ohne TUI alle Schritte; `-IncludeAllOptions` schaltet
  zusätzlich alle Unteroptionen ein.
- `-SkipElevation` unterbindet die UAC-Abfrage; das TUI erscheint normal, aber
  im nicht-erhöhten Modus.
- `-SkipWslUpdate` sperrt das Ubuntu-Update, ohne das sudo-Passwort zu prüfen.
- `-NoPasswordPrompt` prüft nur ein vorhandenes sudo-Passwort und deaktiviert
  das Ubuntu-Update sonst ohne Abfrage (für automatisierte Abläufe).
- `-DisableWatchdog` deaktiviert den Watchdog für diesen Lauf; kein Schritt
  wird wegen einer Zeitüberschreitung abgebrochen. Im TUI sind die
  Timeout-Werte ausgegraut. Die Taste `t` schaltet denselben Modus während des
  Laufs ein und wieder aus.
- `-ConfigAction <Reset|Backup|Swap>` verwaltet die `WinMaintenance.json` und
  beendet das Skript. Die Aktion läuft immer allein, ohne UAC, TUI oder
  WSL-Abfrage.
- `-Help` (Kurzform `-h`) zeigt Syntax, Parameterbeschreibungen, Beispiele und
  Exit-Codes und beendet das Skript mit Exit-Code 0. Dieselbe Ausgabe liefert
  `Get-Help .\WinMaintenance.ps1 -Full`. `-?` beantwortet PowerShell selbst mit
  der kurzen Standardansicht.

Ungültige Parameterkombinationen weist bereits die Parameterbindung ab.

## Konfiguration und Secrets

Beim Start legt das Skript im **Deploy-Verzeichnis** an:

- `WinMaintenance.json` – die TUI-Konfiguration.
- `.secrets\wsl-sudo.credential` – das DPAPI-verschlüsselte WSL-sudo-Passwort.

Beide Dateien sind benutzer- und maschinengebunden und gehören **nicht** in ein
Repository. Sie werden nicht mitgeliefert; jeder Empfänger legt sie beim ersten
Lauf selbst an.

## WSL-Passwort

Ist das Ubuntu-Update (WSL) aktiv und noch kein Passwort gespeichert, fragt das
Skript einmalig nach dem sudo-Passwort und legt es DPAPI-geschützt ab. Ein
späterer Lauf verwendet es ohne Nachfrage. Das Passwort wird nie im Klartext
gespeichert oder geloggt.

## Shutdown oder Neustart nach Wartungsende

Während des Laufs schaltet die Taste `s` den Shutdown und die Taste `r` den
Neustart nach Wartungsende ein; ein zweiter Druck auf dieselbe Taste nimmt die
Aktion wieder zurück. Shutdown und Neustart schließen sich aus. Ist eine Aktion
aktiv, wird auch bei einem Fehler-Exit-Code heruntergefahren bzw. neu gestartet
(60 Sekunden Vorlauf, `shutdown /a` bricht ab). Die Taste `t` schaltet den
Watchdog für den restlichen Lauf aus und mit einem weiteren `t` wieder ein.

## Überspringen

Die Taste `n` bricht den aktuellen Schritt ab und überspringt ihn; danach läuft
die Wartung mit dem nächsten Schritt weiter. Einmal `n` beendet den Schritt
sanft (30 Sekunden Karenz), zweimal `n` sofort. In beiden Fällen entfallen die
restlichen Teilabschnitte des Schritts. `Esc` nimmt ein Überspringen zurück,
solange der Schritt noch läuft.

## Abbruch

Die Taste `c` bricht gestuft ab: einmal `c` beendet die Folgeschritte, zweimal
`c` überspringt die restlichen Teilabschnitte, dreimal `c` beendet den laufenden
Schritt nach 30 Sekunden Karenz, viermal `c` beendet den Prozessbaum sofort.
`Strg+C` wirkt wie die vierte Stufe. `Esc` nimmt einen Abbruch der Stufen 1 bis
3 zurück, solange der Schritt noch läuft.

## Systemanforderungen

- Windows 10 oder Windows 11
- Windows PowerShell 5.1 oder PowerShell 7
- Für einzelne Schritte werden die jeweiligen Programme (Chocolatey, winget,
  WSL, VirtualBox usw.) benötigt; fehlen sie, wird der Schritt übersprungen.

## Lizenz

Das Projekt steht unter der Doppellizenz **MIT OR Apache-2.0**. Maßgeblich sind
die englischen Fassungen `LICENSE-MIT` und `LICENSE-APACHE`.

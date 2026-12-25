# CLAUDE.md

Dieses Projekt wird über **`AGENTS.md`** gesteuert. Dort stehen Layout, Befehle
und alle verbindlichen Regeln (Encoding, Rechtekontexte, Tests, Exit-Codes,
Commits, Berichte). Diese Datei bindet die Anweisungen nur ein, damit Claude Code
sie beim Start automatisch lädt – sie ersetzt sie nicht und wiederholt sie nicht.

@AGENTS.md

## Ergänzende Hinweise für Claude Code

- **Konfliktfall:** `AGENTS.md` gilt. Diese Datei enthält keine eigenen Regeln.
- **Kein Bash, sondern PowerShell.** Auf diesem Rechner ist die Execution Policy
  `AllSigned`, und jede Tool-Ausführung ist ein neuer Prozess. Skripte daher
  immer so starten:
  `powershell.exe -NoProfile -ExecutionPolicy Bypass -File <Skript>.ps1`
  (PowerShell 7: `pwsh.exe -NoProfile -ExecutionPolicy Bypass -File <Skript>.ps1`).
  Die Regel `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force;`
  gilt nur, wenn im selben Prozess weitergearbeitet wird.
- **PowerShell-Dateien** (`*.ps1`, `*.psm1`, `*.psd1`) nach jedem Schreiben als
  UTF-8 **mit BOM** und mit **CRLF** speichern; Windows PowerShell 5.1 liest
  BOM-lose Dateien als ANSI und bricht an Zeichen wie `→` oder `–`.
- **Zwei Engines:** Jede Änderung muss unter Windows PowerShell 5.1 und unter
  PowerShell 7 laufen. Die Tests laufen auf der im Modulmanifest gepinnten
  Pester-Version (`PrivateData.WinMaintenance.PesterVersion`, derzeit 6.3.0)
  mit `Should -Be`; `Should -Throw` ist nicht geprueft, Ausnahmen daher per
  try/catch. Pester 3.4.0 ist von diesem Rechner entfernt. Höhere 6.x-Versionen
  als der Pin entfernt `Update-PesterModule` nach erfolgreicher Prüfung.
- **Erhöhte Tests bündeln:** eine UAC-Bestätigung für die ganze Testreihe
  (erhöhter Job-Host oder geplante Aufgabe in eigener Sitzung, mit Aufräumen).
- **Dokumente für den Nutzer** (Berichte, Tabellen) entstehen als Markdown/CSV
  **und** als ODT/ODS über die UNO-API; siehe `Tools/build-report.py` und den
  Skill `libreoffice`.
- **Nicht verwechseln:** `README.md` ist die Nutzerdokumentation, `Reports/IDEAS.md`
  das Backlog und `Reports/` die Messberichte; der Ordner `Reports/` ist lokal und
  nicht im Repository - keine davon ist Anweisungsquelle.

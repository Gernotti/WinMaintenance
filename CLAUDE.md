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
  PowerShell 7 laufen. Pester 3.4.0 ist manuell installiert (nicht Bestandteil
  von Windows); bis zur Migration gilt `Should Be` statt `Should -Be`, und
  `Should Throw` unter PowerShell 7 ist zu meiden. Die Umstellung auf Pester 6
  ist in `IDEAS.md` geplant.
- **Erhöhte Tests bündeln:** eine UAC-Bestätigung für die ganze Testreihe
  (erhöhter Job-Host oder geplante Aufgabe in eigener Sitzung, mit Aufräumen).
- **Dokumente für den Nutzer** (Berichte, Tabellen) entstehen als Markdown/CSV
  **und** als ODT/ODS über die UNO-API; siehe `Tools/build-report.py` und den
  Skill `libreoffice`.
- **Nicht verwechseln:** `README.md` ist die Nutzerdokumentation, `IDEAS.md` das
  Backlog, `Reports/` die Messberichte – keine davon ist Anweisungsquelle.

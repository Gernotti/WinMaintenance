# Ideen & Backlog

Sammelbecken für Ideen und ToDos mit noch ungeklärtem Status ("Inbox").
Einträge werden hier gesammelt, später konkretisiert und bei Umsetzung
entfernt – die Historie bleibt im Git-Verlauf. Größere/geklärte Themen
wandern in ein GitHub-Issue.

**Status:** `Idee` · `Geplant` · `In Arbeit` · `Verworfen`

## Offen

- [ ] **Caches leeren** – Entwickler-Caches (pip, NuGet) per Skript bereinigen.
  - `python -m pip cache purge`
  - `dotnet nuget locals all --clear`
  - Offen: als Modulfunktion (z. B. `Clear-DevCache`) integrieren? Adminrechte
    nötig? Umfang/Risiko?
  - Status: Idee
- [ ] **Kommandozeilentools manuell aktualisieren** – Einige CLI-Tools werden
  nicht automatisch aktualisiert und benötigen einen expliziten Update-Befehl.
  Bekannt:
  - `llama.exe update`
  - `opencode update`
  - Offen: Liste vervollständigen (welche Tools fehlen noch?) und Befehle
    verifizieren; als Modulfunktion (z. B. `Update-CliTool`) integrieren?
  - Status: Idee
- [ ] **Doku-Ordner `docs` erstellen** – Projektdokumentation bündeln, darin u. a.
  einen Unterordner `docs/adr/` für Architecture Decision Records (ADRs).
  - `docs/` und `docs/adr/` anlegen
  - Offen: Inhalte/Reihenfolge (z. B. Rechtekonzepte, Logs/EventIDs,
    Exit-Codes), ADR-Vorlage und Nummerierung, Verweise aus README/AGENTS.md
  - Status: Idee
- [ ] **OpenSpec einrichten und verwenden** – OpenSpec für Projektspezifikation,
  -dokumentation und -planung einsetzen.
  - Offen: Initialisierung und Projektstruktur (z. B. Specs, Changes, Archive),
    Abgrenzung zu `docs/adr` und `Ideas.md`, Migrationsaufwand
  - Status: Idee
- [ ] **Zeitmarken im Log** – Aufrufe und Schritte in der Tageslogdatei mit
  Zeitstempel und Dauer versehen.
  - Jeder Aufruf erhält einen Zeitstempel.
  - Am Ende jedes Moduls/Schritts: `Dauer = xxx Sekunden`.
  - Letzte Zeile im Log: `Gesamtdauer = xxx Sekunden`.
  - Offen: Format/Genauigkeit (Sekunden, Dezimalstellen)? Auch im EventLog?
  - Status: Idee
- [ ] **Logdatei aufräumen** – Die Tageslogdatei ist noch sehr unaufgeräumt:
  viele Leerzeilen, wachsende Fortschrittsbalken und andere nutzlose Artefakte.
  - Zum Ende des Skripts aufräumen (Leerzeilen zusammenfassen, Fortschritts-
    und Steuerzeichen entfernen)
  - Offen: Beim Schreiben filtern oder nachträglich am Ende? Fortschrittsbalken
    bereits bei der Erfassung unterdrücken (`$ProgressPreference`,
    `-ProgressAction`)? Welche Artefakte/Regex-Regeln? Legitime Leerzeilen
    erhalten?
  - Status: Idee
- [ ] **Ubuntu-Update über WSL** – Das vorhandene Shell-Skript
  `/home/mge/aktualisiere_Ubuntu.sh` im WSL zum Aktualisieren des
  Ubuntu-Systems aus dem Wartungsskript aufrufen.
  - Aufruf aus WSL, z. B. `wsl.exe -d <Distribution> -- sudo /home/mge/aktualisiere_Ubuntu.sh`
  - sudo-Rechte erforderlich; Passwort-Prompt bzw. `sudo -n`/NOPASSWD klären
  - Offen: Distribution ermitteln, Ausgabe in die Tageslogdatei, Fehler- und
    Exit-Code-Behandlung, Verhalten wenn WSL nicht vorhanden ist
  - Status: Idee

## In Arbeit

_(leer)_

## Verworfen

_(leer)_

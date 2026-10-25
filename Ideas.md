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
- [ ] **Erweitertes Conda-Update** – Nach `conda update conda` alle eingerichteten
  Python-Environments **außer `base`** bestimmen und nacheinander aktualisieren.
  - Environments ermitteln (z. B. `conda env list --json`), `base` ausschließen
  - Je Environment: `conda upgrade --all -y` innerhalb des Environments
    (alternativ `conda upgrade --all -y -n <env>`; identisch zu
    `conda update --all -y`)
  - `base` wird ausdrücklich nicht mit diesem Befehl aktualisiert, sondern nur
    über den vorherigen Schritt `conda update conda`.
  - Offen: Reihenfolge festlegen? Bei Fehler in einem Environment abbrechen oder
    mit dem nächsten fortfahren? Logdatei je Environment?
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

## In Arbeit

_(leer)_

## Verworfen

_(leer)_

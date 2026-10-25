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

## In Arbeit

_(leer)_

## Verworfen

_(leer)_

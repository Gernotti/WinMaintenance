# Ideen & Backlog

Sammelbecken für Ideen und ToDos mit noch ungeklärtem Status ("Inbox").
Einträge werden hier gesammelt, später konkretisiert und bei Umsetzung
entfernt – die Historie bleibt im Git-Verlauf. Größere/geklärte Themen
wandern in ein GitHub-Issue.

**Status:** `Idee` · `Geplant` · `In Arbeit` · `Verworfen`

## Offen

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
- [ ] **NOPASSWD für apt-get statt Passwortdatei** – Optional: eng gefasste
  sudoers-Regel, damit das WSL-Update ohne gespeichertes sudo-Passwort läuft.
  - `/etc/sudoers.d/winmaintenance-apt` (root:root, 0440) mit exakten
    Argumenten je Befehl: `/usr/bin/apt-get update`,
    `/usr/bin/apt-get -y dist-upgrade`, `/usr/bin/apt-get -y autoremove`,
    `/usr/bin/apt-get -y autoclean`
  - Ohne Argumentangabe wären beliebige Argumente erlaubt; deshalb exakte
    Argumentlisten (schließt z. B. `-o APT::Update::Pre-Invoke::=…` aus)
  - `-o Dpkg::Options` nach `/etc/apt/apt.conf.d/90winmaintenance` verschieben,
    damit die Kommandozeile exakt der Regel entspricht
  - Einmalig manuell per `visudo`; das Skript prüft dann nur `sudo -n true`
    und kann auf die Passwortdatei verzichten
  - Status: Idee

## In Arbeit

_(leer)_

## Verworfen

_(leer)_

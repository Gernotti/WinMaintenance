# Sicherheitsrichtlinie

Dieses Repository enthält PowerShell-Werkzeuge, die mit Administratorrechten auf
Windows-Systemen laufen: Systemreparatur, Bereinigung, Paket- und
Anwendungsupdates, Entfernung von Bloatware. Fehler in diesem Bereich können
Rechteausweitung, Codeausführung oder Datenabfluss bedeuten. Meldungen zu
solchen Themen werden vertraulich behandelt.

## Schwachstelle melden

Bitte melde Sicherheitslücken **nicht** als öffentliches Issue, nicht als Pull
Request und nicht in einer Diskussion. Nutze den privaten Meldeweg von GitHub:

1. Repository öffnen, Reiter **Security**.
2. **Report a vulnerability** wählen.
3. Beschreibung, betroffene Version, Auswirkungen und – wenn möglich – eine
   Reproduktion mit Platzhalterdaten anhängen.

Der Bericht ist dann ausschließlich für die Maintainer sichtbar, bis ein Fix
veröffentlicht ist. Eine Kontaktadresse per E-Mail wird bewusst nicht
angegeben; der GitHub-Advisory-Weg ist der einzige Meldekanal.

## Was als Sicherheitsproblem gilt

- Codeausführung oder Rechteausweitung über WinMaintenance, insbesondere aus
  dem erhöhten Kontext heraus
- Umgehung einer Integritäts-, Prüfsummen- oder Signaturprüfung bei
  heruntergeladenen Paketen und Installern
- Ausführung fremdbestimmter Kommandozeilen, Skripte oder Registry-Inhalte mit
  Administratorrechten
- Abfluss von Zugangsdaten, Schlüsseln oder Systemdaten über Logs, Berichte,
  Diagnosearchive oder Release-Artefakte
- Fehlerhafte Rechte- oder Pfadbehandlung, die einem Benutzer ohne
  Administratorrechte eine erhöhte Wirkung verschafft
- Schwachstellen in der Release-Kette dieses Repositories (Workflow, Bundle,
  ZIP-Asset)

## Was kein Sicherheitsproblem ist

- Funktionsfehler, Abstürze und unerwartetes Verhalten ohne Sicherheitsfolge
- Bedienprobleme, Rechtschreibfehler, fehlende Funktionen, Wünsche
- Meldungen zu Werkzeugen Dritter (Chocolatey, winget, conda, Spybot,
  VirtualBox, Store-CLI und weitere), solange die Auswirkung nicht in
  WinMaintenance selbst entsteht
- Ergebnisse von Schwachstellenscannern ohne konkreten Angriffspfad in diesem
  Repository

Für alles davon ist der normale Issue-Bereich der richtige Ort.

## Ablauf

- Eingang wird in der Regel innerhalb von zehn Werktagen bestätigt.
- Nach der Bestätigung wird die Auswirkung geprüft und ein Fix vorbereitet. Ein
  Patch-Release erfolgt, sobald der Fix getestet ist.
- Die Schwachstelle wird erst nach dem Release öffentlich beschrieben, damit
  Nutzer aktualisieren können. Auf Wunsch wird der Melder im Advisory genannt.
- Es gibt kein Bug-Bounty-Programm und keine Vergütung.

## Unterstützte Versionen

Sicherheitsfixes erscheinen im jeweils neuesten Release und auf dem
Standardbranch `main`. Ältere Releases werden nicht separat mit Fixes
versorgt; ein Update auf die aktuelle Version wird empfohlen.

## Sicherheitsrelevante Hinweise zum Betrieb

WinMaintenance ändert Systemzustand und startet fremde Programme mit erhöhten
Rechten. Betreibe es nur auf Systemen, die du selbst administrierst, prüfe
Release-Artefakte vor der Ausführung und halte Abhängigkeiten aktuell. Details
zu Rechtekontexten und Verhalten stehen in `README.md` und `AGENTS.md`.

### Abbruch- und Überspring-Signaldateien (bewusst akzeptiert)

Der Lauf steuert Abbruch (Stufen 1 bis 3) und Überspringen über kleine
Signaldateien im Verzeichnis `%TEMP%` (`WinMaintenance_Abort_*.txt`,
`WinMaintenance_Skip_*.txt`). Ihr Pfad steht in den Umgebungsvariablen
`WINMAINTENANCE_ABORT_SIGNAL` und `WINMAINTENANCE_SKIP_SIGNAL`. Jeder Prozess
**desselben Benutzerkontos** kann diese Dateien lesen und schreiben.

Das ist bewusst akzeptiert und keine Rechteausweitung: Der Wartungslauf und
seine Kindprozesse laufen bereits unter demselben Konto. Wer die Datei
beschreiben kann, könnte den Lauf auch selbst starten oder beenden. Erhöhte
Schritte verlangen zusätzlich die UAC-Bestätigung dieses Kontos. Ein fremdes
Standardkonto erreicht die Datei nicht, weil `%TEMP%` pro Benutzer getrennt und
mit dessen Rechten geschützt ist. Ein exklusiver Handle oder eine Signatur auf
der Datei würde den prozessübergreifenden Mechanismus erschweren, ohne eine
echte Kontogrenze zu gewinnen.

# Autorenschaft

## Autor und Maintainer

Dr. Michael G. Erfurth

## KI-Hilfsmittel

Für Recherche, Codeentwurf, Tests, Dokumentation und Commit-Vorbereitung wird
**OpenCode** eingesetzt.

- **Vollständige Bezeichnung:** OpenCode, ein Open-Source-Coding-Agent von
  Anomaly (Anomaly Innovations), [opencode.ai](https://opencode.ai), Repository
  [anomalyco/opencode](https://github.com/anomalyco/opencode), MIT-Lizenz.
  Offizielle Kurzbeschreibung: "OpenCode is an open source coding agent."
  (Stand November 2026: OpenCode v2.)
- **Rolle:** Hilfsmittel, **kein Co-Autor**. OpenCode trifft keine
  Urheberrechts- oder Verantwortungsaussage und kann kein `Signed-off-by`
  (Developer Certificate of Origin) leisten.
- **Kennzeichnung:** Commits tragen am Ende `Assisted-by: OpenCode`. Das
  konkrete Modell bleibt bewusst offen: OpenCode kann verschiedene Modelle
  verwenden; welches eine Sitzung genutzt hat, wird nicht dauerhaft im
  Projekt festgehalten und ist nachträglich nicht sicher rekonstruierbar. Der
  menschliche Autor bleibt Autor im Sinne des Urheberrechts und
  verantwortlich für Prüfung, Lizenz und Inhalt.

## Verwendete Entwicklungswerkzeuge

Neben OpenCode kommen bei Tests und statischer Analyse zwei freie
Fremdwerkzeuge zum Einsatz. Beide laufen ausschließlich während der
Entwicklung; das Modul setzt sie zur Laufzeit nicht voraus.

| Werkzeug | Version | Lizenz | Quelle |
| --- | --- | --- | --- |
| Pester | 6.3.0 (Manifest-Pin) | Apache 2.0 | Pester Team, <https://github.com/Pester/Pester>; im Benutzerkontext aus der PowerShell Gallery installiert. Die verbindliche Version steht in `WinMaintenance.psd1` unter `PrivateData.WinMaintenance.PesterVersion`. |
| PSScriptAnalyzer | 1.25.0 | MIT | Microsoft, <https://github.com/PowerShell/PSScriptAnalyzer>; über die PowerShell Gallery bezogen |

- **Pester** führt die Tests unter `Tests/` aus, einzeln oder über
  `Tools/Invoke-TestsParallel.ps1`. Die Suite läuft auf der im Manifest
  gepinnten Version (derzeit 6.3.0) mit der Assertion-Syntax `Should -Be`.
  Bei einem Versionswechsel genügt die Änderung des Manifestwerts; Test-Runner,
  Performance-Messung und CLI-Aktualisierung lesen ihn aus demselben Feld.
- **PSScriptAnalyzer** prüft das Repository statisch, gesteuert über
  `Tools/Invoke-Lint.ps1` und `PSScriptAnalyzerSettings.psd1`. Beide Engines
  (Windows PowerShell 5.1 und PowerShell 7) müssen das Modul finden. Schritt 13
  aktualisiert es in jeder Engine, in der es bereits installiert ist, auf die
  neueste stabile Fassung der PowerShell Gallery; fehlt es, wird nichts
  installiert. Anpassungen der Einstellungen nach einem Update prüft der
  Hinweis in `PSScriptAnalyzerSettings.psd1`.
- Beide Lizenzen sind permissiv und enthalten kein Copyleft. Solange die
  Werkzeuge nur lokal zum Entwickeln und Testen dienen, entstehen daraus
  keine Pflichten für das Projekt. Würden sie später in einem
  Übergabepaket mitgeliefert, müssten die Lizenztexte beiliegen.

## Warum nicht als Co-Autor?

`Co-authored-by` ist eine GitHub-Konvention für Menschen und behauptet
Mitautorschaft und Mitverantwortung. Nach den Hinweisen des US Copyright
Office und dem Urteil Thaler v. Perlmutter können nur natürliche Personen
Urheber sein. Viele Projekte (Fedora, LLVM, OpenTelemetry) nutzen deshalb
`Assisted-by:` für KI-Werkzeuge. Der
[Linux-Kernel](https://docs.kernel.org/process/coding-assistants.html) führte
den Tag im Dezember 2025 ein und entfernte ihn im Oktober 2026 wieder, hält
aber an der Regel fest, dass KI-Agenten kein `Signed-off-by` setzen dürfen.
Die transparente Nennung im Repository und im Commit bleibt davon unberührt.
Quellen: [US Copyright Office zu KI](https://www.copyright.gov/ai/),
[Apache Responsible AI: Attribution Tags](https://rai.apache.org/authored-by-tags.html).

## Lizenz

Der Inhalt des Repositories steht unter der Doppellizenz **MIT OR
Apache-2.0**. Rechteinhaber ist Dr. Michael G. Erfurth. Die Texte liegen als
[LICENSE-MIT](LICENSE-MIT) und [LICENSE-APACHE](LICENSE-APACHE) im
Wurzelverzeichnis; Erläuterungen und der Hinweis zu fehlenden offiziellen
deutschen Fassungen stehen im Abschnitt "Lizenz" der [README](README.md).

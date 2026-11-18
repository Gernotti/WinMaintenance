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

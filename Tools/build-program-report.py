# -*- coding: utf-8 -*-
"""Erzeugt Sichtungsbericht (Markdown/ODT) und Arbeitsmappe (ODS) zum Programm-Inventar.

Quellen sind `Reports/Programm-Inventar-<Datum>.csv` und die dazugehoerigen
Scan-Metadaten `Reports/Programm-Inventar-<Datum>.scan.json`. Das Markdown wird
aus der CSV erzeugt, das ODT aus dem Markdown und das ODS aus der CSV.

Aufruf mit dem Python von LibreOffice:

    "C:\\Program Files\\LibreOffice\\program\\python.exe" Tools\\build-program-report.py [Datum]

Ohne Datum gilt der heutige Tag (yyyy-MM-dd). Der Listener wird bei Bedarf
selbst gestartet und am Ende wieder beendet.
"""
import csv
import json
import os
import re
import socket
import subprocess
import sys
import tempfile
import time
from collections import Counter

try:
    import uno  # noqa: F401
except ImportError:  # pragma: no cover
    sys.exit("Bitte mit dem Python von LibreOffice starten: "
             r"C:\Program Files\LibreOffice\program\python.exe")

try:
    import lo
except ImportError:  # pragma: no cover
    skill_scripts = os.path.join(
        os.path.expanduser("~"), ".config", "opencode", "skills",
        "libreoffice", "scripts")
    if os.path.isdir(skill_scripts):
        sys.path.append(skill_scripts)
    import lo

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.join(os.path.dirname(SCRIPT_DIR), "Reports")
DATE = sys.argv[1] if len(sys.argv) > 1 else time.strftime("%Y-%m-%d")
MD_PATH = os.path.join(BASE, "Programm-Update-Report-%s.md" % DATE)
ODT_PATH = os.path.join(BASE, "Programm-Update-Report-%s.odt" % DATE)
CSV_PATH = os.path.join(BASE, "Programm-Inventar-%s.csv" % DATE)
META_PATH = os.path.join(BASE, "Programm-Inventar-%s.scan.json" % DATE)
ODS_PATH = os.path.join(BASE, "Programm-Inventar-%s.ods" % DATE)

SOFFICE = r"C:\Program Files\LibreOffice\program\soffice.exe"
PROFILE_DIR = os.path.join(tempfile.gettempdir(), "opencode", "lo_profile")
PORT = lo.PORT

DASH = "\u2014"

RUBRICS = [
    "sinnvoll automatisierbar",
    "nur mit Whitelist/Freigabe",
    "nur melden",
    "nicht ins Skript",
]

RUBRIC_DESCRIPTIONS = {
    "sinnvoll automatisierbar": (
        "Kandidaten mit erkanntem Paketweg und ohne bekannten Vorbehalt. "
        "Empfohlene erste Sichtung fuer eine Aufnahme in eine Whitelist."
    ),
    "nur mit Whitelist/Freigabe": (
        "Kandidaten mit Vorbehalt: Major-Upgrade, aktiver Pin, bekannte Abhaengigkeit, "
        "Beta-Paket, Treiberbezug oder fehlende Paketzuordnung. Aufnahme nur nach "
        "Einzelfreigabe."
    ),
    "nur melden": (
        "Programme ohne erkannten automatisierten Update-Weg. Der Bericht nennt sie "
        "zur manuellen Pruefung."
    ),
    "nicht ins Skript": (
        "Laufzeiten, Treiber, Selbstupdater, lizenzgebundene Herstellerprogramme sowie "
        "Store-/MSIX-Sonderfaelle, die nicht in die automatisierte Wartung gehoeren."
    ),
}

COLUMNS = [
    ("Name", "Name"),
    ("Version", "Version"),
    ("Hersteller", "Hersteller"),
    ("Quelle", "Quelle"),
    ("Kategorie", "Kategorie"),
    ("Installationsort", "Installationsort"),
    ("Laufwerk", "Laufwerk"),
    ("Chocolatey", "Chocolatey"),
    ("WingetId", "winget-ID"),
    ("WingetQuelle", "winget-Quelle"),
    ("WingetVerfuegbar", "winget verfügbar"),
    ("npmPaket", "npm-Paket"),
    ("UpdateWeg", "Update-Weg"),
    ("VerfuegbareVersion", "Verfügbare Version"),
    ("MajorUpgrade", "Major-Upgrade"),
    ("PinStatus", "Pin-Status"),
    ("Rubrik", "Rubrik"),
    ("AbgedecktDurch", "Abgedeckt durch"),
    ("Vorschlag", "Vorschlag"),
    ("Hinweis", "Hinweis"),
    ("Entscheidung", "Entscheidung"),
]

COLUMN_WIDTHS = [
    4300, 1700, 3600, 2300, 2300, 6500, 850, 2200, 4300, 1500, 1900,
    2300, 3000, 1900, 1400, 1700, 2900, 5600, 6200, 8200, 2400,
]

PARAGRAPH_BREAK = uno.getConstantByName("com.sun.star.text.ControlCharacter.PARAGRAPH_BREAK")
HORI_LEFT = uno.Enum("com.sun.star.table.CellHoriJustify", "LEFT")
HORI_RIGHT = uno.Enum("com.sun.star.table.CellHoriJustify", "RIGHT")
VERT_CENTER = uno.Enum("com.sun.star.table.CellVertJustify", "CENTER")


def note(message):
    print("  Hinweis: %s" % message)


def ensure_listener():
    try:
        return lo.connect(tries=4)
    except Exception:  # noqa: BLE001
        pass

    if not os.path.exists(SOFFICE):
        sys.exit("LibreOffice nicht gefunden: %s" % SOFFICE)
    os.makedirs(PROFILE_DIR, exist_ok=True)
    url = "file:///" + PROFILE_DIR.replace("\\", "/")
    subprocess.Popen([
        SOFFICE, "--headless", "--invisible", "--norestore", "--nologo",
        "--nodefault", "-env:UserInstallation=%s" % url,
        "--accept=socket,host=127.0.0.1,port=%d;urp;StarOffice.ComponentContext" % PORT,
    ])
    for _ in range(120):
        try:
            with socket.create_connection(("127.0.0.1", PORT), timeout=1):
                break
        except OSError:
            time.sleep(0.5)
    return lo.connect(tries=40)


def is_dash(value):
    return value is None or str(value).strip() in ("", DASH, "-")


def display(value):
    text = "" if value is None else str(value).strip()
    return text if text else DASH


def md_cell(value):
    text = "" if value is None else str(value)
    text = text.replace("|", "/").replace("\r", " ").replace("\n", " ")
    text = re.sub(r"\s+", " ", text).strip()
    return text if text else DASH


def package_label(row):
    parts = []
    if not is_dash(row.get("WingetId")):
        parts.append("winget: %s" % row["WingetId"])
    if not is_dash(row.get("npmPaket")):
        parts.append("npm: %s" % row["npmPaket"])
    if not is_dash(row.get("Chocolatey")):
        parts.append("Chocolatey: %s" % row["Chocolatey"])
    return "; ".join(parts) if parts else DASH


def load_meta():
    if not os.path.exists(META_PATH):
        return {}
    try:
        with open(META_PATH, "r", encoding="utf-8-sig") as handle:
            return json.load(handle)
    except Exception as exc:  # noqa: BLE001
        note("Scan-Metadaten nicht lesbar: %s" % exc)
        return {}


def load_csv():
    if not os.path.exists(CSV_PATH):
        sys.exit("CSV fehlt: %s (zuerst Tools\\Get-ProgramInventory.ps1 ausfuehren)" % CSV_PATH)
    with open(CSV_PATH, "r", encoding="utf-8-sig", newline="") as handle:
        return list(csv.DictReader(handle))


def format_counts(counter, order=None):
    keys = list(order) if order else sorted(counter.keys())
    for key in counter:
        if key not in keys:
            keys.append(key)
    return [(key, counter.get(key, 0)) for key in keys if counter.get(key, 0) > 0]


def build_markdown(data, meta):
    lines = []

    def add(text=""):
        lines.append(text)

    def add_table(headers, rows):
        if not rows:
            add("Keine Eintraege.")
            add()
            return
        add("| " + " | ".join(md_cell(header) for header in headers) + " |")
        add("|" + "|".join("---" for _ in headers) + "|")
        for row in rows:
            add("| " + " | ".join(md_cell(cell) for cell in row) + " |")
        add()

    total = len(data)
    rubric_counts = Counter(row.get("Rubrik", "") for row in data)
    category_counts = Counter(row.get("Kategorie", "") for row in data)
    source_counts = Counter(row.get("Quelle", "") for row in data)
    update_path_counts = Counter(row.get("UpdateWeg", "") for row in data)
    coverage_counts = Counter(row.get("AbgedecktDurch", "") for row in data)
    open_updates = [row for row in data if not is_dash(row.get("VerfuegbareVersion"))]
    major_updates = [row for row in data if row.get("MajorUpgrade") == "Ja"]
    pinned = [row for row in data if not is_dash(row.get("PinStatus"))]

    computer = meta.get("Computer", os.environ.get("COMPUTERNAME", DASH))
    user = meta.get("User", os.environ.get("USERNAME", DASH))
    engine = meta.get("PowerShell", DASH)
    edition = meta.get("Engine", DASH)
    elevated = "ja" if meta.get("Elevated") else "nein"
    module_version = meta.get("ModuleVersion", DASH)
    timestamp = meta.get("Timestamp", DATE)

    add("# Programm- und Update-Inventar")
    add()
    add("**Systemweite Bestandsaufnahme der installierten Programme und Klassifizierung der Update-Wege**")
    add()
    add("Stand %s (%s) · Rechner %s · Benutzer %s · PowerShell %s (%s) · Erhöhung: %s · Modul %s"
        % (DATE, timestamp, computer, user, engine, edition, elevated, module_version))
    if meta.get("ElevationNote"):
        add()
        add("**Hinweis zur Erfassung:** %s" % meta["ElevationNote"])
    add()

    add("## 1. Kurzfassung")
    add()
    add("- **%d Einträge** aus Registry, Store/MSIX, Chocolatey, winget, npm (global), Store-CLI und portablen Verzeichnissen." % total)
    add("- **Rubriken:** %s." % ", ".join(
        "%d %s" % (rubric_counts.get(rubric, 0), rubric) for rubric in RUBRICS))
    add("- **Bereits abgedeckt:** %d Einträge durch vorhandene Wartungsschritte." % rubric_counts.get("bereits abgedeckt", 0))
    add("- **Offene Updates:** %d Einträge mit verfügbarer Version; davon %d Major-Upgrades." % (len(open_updates), len(major_updates)))
    add("- **Pins:** %d Einträge mit Pin-Status." % len(pinned))
    add("- **Entscheidung:** Die Spalte `Entscheidung` ist in CSV für die Sichtung je Programm vorgesehen; in der ODS enthält jede Datenzeile eine anklickbare Checkbox, die mit der Boolean-Zelle verknüpft ist. Bei ausgewählter Entscheidungszelle schaltet die Leertaste um; J/Y/W/T/1 setzen auf Wahr, N/F/0 auf Falsch (Dokumentmakros müssen dafür erlaubt sein).")
    add()

    add("## 2. Erfassung und Methodik")
    add()
    add("Der Scan liest ausschließlich installierte-Programm-Quellen und verändert nichts außer den Berichtsdateien. "
        "Die Erhöhung wurde für den Scan einmalig angefragt; wird sie abgelehnt, läuft der Scan ohne Erhöhung weiter.")
    add()
    sources = meta.get("Sources") or []
    if sources:
        source_rows = []
        for source in sources:
            source_rows.append([
                source.get("Name", DASH),
                source.get("Status", DASH),
                source.get("Count", 0),
                source.get("Note", DASH),
            ])
        add_table(["Quelle", "Status", "Anzahl", "Hinweis"], source_rows)
    else:
        add("Scan-Metadaten fehlen; Quellenstatus nicht verfügbar.")
        add()

    add("- **Registry:** Uninstall-Schlüssel unter HKLM (x64), HKLM (WOW6432Node, x86) und HKCU; gefiltert um Systemkomponenten, Parent-Einträge, Updates/Hotfixes und KB-Einträge.")
    add("- **Store/MSIX:** Appx-Pakete ohne Frameworks; erhöht für alle Benutzer, sonst nur aktueller Benutzer; je Paketfamilie die höchste Version.")
    add("- **Chocolatey:** `choco list --local-only --limit-output` und `choco outdated --limit-output`; Paket-Titel aus den Nuspec-Dateien.")
    add("- **winget:** `winget list`, `winget upgrade --include-unknown` und `winget pin list`; Paketzuordnung heuristisch über normalisierte Namen und ID-Endungen.")
    add("- **npm:** ausschließlich global installierte Pakete (`npm ls -g`), keine projektlokalen `node_modules`; offene Updates über `npm outdated -g`.")
    add("- **Store-CLI:** `store updates` für Store-fremde Anwendungen; Wiederholung beim Store-Neustart wie im Wartungsschritt 22.")
    add("- **Portable Verzeichnisse:** `C:\\SDRSharp`, `C:\\tools`, `C:\\Program Files\\Zubehoer`, `C:\\Program Files (x86)\\Zubehoer`, `D:\\SteamLibrary`, `D:\\Virtual Machines\\Emulation`, `E:\\U3_Programme`. Ausgenommen sind Steam-Spiele (`steamapps` bzw. bereits über Steam/Registry erfasste Spiele), Emulator-ROMs (`bios`, `roms`, `eXoDOS`, `storage`) sowie Unreal-Engine-Versionsordner (`UE_*`).")
    add("- **Abgleich mit WinMaintenance:** Die Abdeckung wird aus den echten Moduldefinitionen (CLI-Tools, ArtCraft-Apps, Bloatware) und der aktuellen Schrittliste des Wartungsskripts abgeleitet; die Schrittnummern entsprechen dem Stand Modul %s." % module_version)
    add("- **Grenzen:** Die Zuordnung Registry zu Chocolatey/winget und die Ermittlung portabler Programme sind heuristisch. Die Spalte `Hinweis` nennt die Grundlage. Versionen aus Dateieigenschaften können bei Portable-Wrappern die Wrapper-Version statt der eigentlichen Programmversion zeigen.")
    add("- **Unterdrückung von Dubletten:** Portable Programme werden übersprungen, wenn ihr Verzeichnis bereits über einen Registry-Eintrag erfasst ist. `C:\\tools` wird zusätzlich gegen die Chocolatey-Paketliste abgeglichen.")
    add()

    if meta.get("ContextNote"):
        add("**Kontext-Hinweis:** %s" % meta["ContextNote"])
        add()

    add("## 3. Ergebnisübersicht")
    add()
    add("### 3.1 Kategorien")
    add()
    add_table(["Kategorie", "Anzahl"], format_counts(category_counts))
    add("### 3.2 Update-Wege")
    add()
    add_table(["Update-Weg", "Anzahl"], format_counts(update_path_counts))
    add("### 3.3 Quellen")
    add()
    add_table(["Quelle", "Anzahl"], format_counts(source_counts))
    add("### 3.4 Rubriken")
    add()
    add_table(["Rubrik", "Anzahl"], [(rubric, rubric_counts.get(rubric, 0)) for rubric in RUBRICS] +
              [("bereits abgedeckt", rubric_counts.get("bereits abgedeckt", 0))])
    portable_roots = [
        "C:\\SDRSharp", "C:\\tools", "C:\\Program Files\\Zubehoer",
        "C:\\Program Files (x86)\\Zubehoer", "D:\\SteamLibrary",
        "D:\\Virtual Machines\\Emulation", "E:\\U3_Programme",
    ]
    portable_counts = []
    for root in portable_roots:
        count = sum(1 for row in data if row.get("Quelle") == "Portabel" and
                    str(row.get("Installationsort", "")).lower().startswith(root.lower()))
        if count:
            portable_counts.append((root, count))
    if portable_counts:
        add("### 3.5 Portable Funde nach Verzeichnis")
        add()
        add_table(["Verzeichnis", "Anzahl"], portable_counts)

    add("## 4. Sichtung nach Rubriken")
    add()
    for index, rubric in enumerate(RUBRICS, start=1):
        add("### 4.%d %s (%d)" % (index, rubric, rubric_counts.get(rubric, 0)))
        add()
        add(RUBRIC_DESCRIPTIONS[rubric])
        add()
        rows = [row for row in data if row.get("Rubrik") == rubric]
        if not rows:
            add("Keine Eintraege.")
            add()
            continue
        if rubric == "sinnvoll automatisierbar":
            table_rows = [[
                row["Name"], row["Kategorie"], package_label(row),
                row["Version"], row["VerfuegbareVersion"], row["Hinweis"],
            ] for row in rows]
            add_table(["Programm", "Kategorie", "Paket/ID", "Installiert", "Verfügbar", "Hinweis"], table_rows)
        elif rubric == "nur mit Whitelist/Freigabe":
            table_rows = [[
                row["Name"], row["Kategorie"], package_label(row),
                row["Version"], row["VerfuegbareVersion"],
                ("%s %s" % (row["Vorschlag"], row["Hinweis"])).strip(),
            ] for row in rows]
            add_table(["Programm", "Kategorie", "Paket/ID", "Installiert", "Verfügbar", "Vorbehalt"], table_rows)
        elif rubric == "nur melden":
            table_rows = [[
                row["Name"], row["Kategorie"], row["Quelle"],
                row["Installationsort"], row["Hinweis"],
            ] for row in rows]
            add_table(["Programm", "Kategorie", "Quelle", "Installationsort", "Hinweis"], table_rows)
        else:
            table_rows = [[
                row["Name"], row["Kategorie"], row["Quelle"],
                row["UpdateWeg"], row["Hinweis"],
            ] for row in rows]
            add_table(["Programm", "Kategorie", "Quelle", "Update-Weg", "Hinweis"], table_rows)

    add("## 5. Bereits abgedeckt")
    add()
    covered_total = rubric_counts.get("bereits abgedeckt", 0)
    add("%d Einträge sind bereits durch vorhandene Wartungsschritte abgedeckt. "
        "Die vollständige Zuordnung steht in CSV/ODS (Spalten `Rubrik` und `Abgedeckt durch`)." % covered_total)
    add()
    coverage_rows = [(key, count) for key, count in coverage_counts.most_common() if not is_dash(key)]
    add_table(["Abgedeckt durch", "Anzahl"], coverage_rows)

    add("## 6. Offene Updates")
    add()
    add("Einträge mit von einer Quelle gemeldeter verfügbarer Version (winget, Chocolatey oder npm).")
    add()
    open_rows = [[
        row["Name"], row["Version"], row["VerfuegbareVersion"],
        row["MajorUpgrade"], row["Rubrik"], row["UpdateWeg"],
        display(row.get("AbgedecktDurch")),
    ] for row in open_updates]
    add_table(["Programm", "Installiert", "Verfügbar", "Major-Upgrade", "Rubrik", "Update-Weg", "Abgedeckt durch"], open_rows)

    add("## 7. Auffälligkeiten")
    add()
    duplicate_names = [(name, count) for name, count in Counter(
        row.get("Name", "").strip() for row in data if row.get("Name", "").strip()).items() if count > 1]
    duplicate_names.sort(key=lambda item: (-item[1], item[0].lower()))
    if duplicate_names:
        details = []
        for name, count in duplicate_names:
            variants = sorted(set(
                "%s %s" % (row.get("Version", DASH), row.get("Quelle", DASH))
                for row in data if row.get("Name", "").strip() == name))
            details.append("**%s** (%d): %s" % (md_cell(name), count, "; ".join(md_cell(v) for v in variants)))
        add("- **Mehrfach vorkommende Namen:** " + " · ".join(details))
    else:
        add("- Keine mehrfach vorkommenden Namen.")

    winget_counts = Counter(
        row.get("WingetId", "") for row in data
        if not is_dash(row.get("WingetId")))
    duplicate_winget = [(key, count) for key, count in winget_counts.items() if count > 1]
    if duplicate_winget:
        add("- **Mehrfach zugeordnete winget-Pakete:** " + ", ".join(
            "%s (%d)" % (key, count) for key, count in sorted(duplicate_winget)))
    else:
        add("- Keine mehrfach zugeordneten winget-Pakete in der Klassifizierung.")

    if major_updates:
        add("- **Major-Upgrades:** " + ", ".join(
            "%s %s -> %s (%s)" % (row["Name"], row["Version"], row["VerfuegbareVersion"], row["Rubrik"])
            for row in major_updates) + ".")
    else:
        add("- Keine Major-Upgrades gemeldet.")

    if pinned:
        add("- **Aktive Pins:** " + ", ".join("%s (%s)" % (row["Name"], row["PinStatus"]) for row in pinned) + ".")
    else:
        add("- Keine aktiven Pins gemeldet.")

    missing_version = sum(1 for row in data if is_dash(row.get("Version")))
    missing_location = sum(1 for row in data if is_dash(row.get("Installationsort")))
    add("- **Unvollständige Angaben:** %d Einträge ohne Version, %d ohne Installationsort (bei Store-, Spiel- und Treiberpaketen teilweise normal)."
        % (missing_version, missing_location))
    if meta.get("ElevationNote"):
        add("- **Erhöhung:** %s" % meta["ElevationNote"])
    for source in sources:
        if source.get("Note"):
            add("- **Quelle %s:** %s" % (source.get("Name", DASH), source.get("Note")))
    add()

    add("## 8. Nächste Schritte (Phase 2)")
    add()
    sensible = [row for row in data if row.get("Rubrik") == "sinnvoll automatisierbar"]
    whitelist = [row for row in data if row.get("Rubrik") == "nur mit Whitelist/Freigabe"]
    winget_sensible = [row for row in sensible if row.get("UpdateWeg") == "winget"]
    npm_sensible = [row for row in sensible if row.get("UpdateWeg") == "npm"]
    add("- Die Listen unter Abschnitt 4 sind die Grundlage für die gemeinsame Sichtung. "
        "Je Programm wird in der Spalte `Entscheidung` (CSV/ODS, in der ODS als anklickbare Checkbox) festgehalten, ob es übernommen wird.")
    add("- **Erste Empfehlung:** %d Kandidaten in `sinnvoll automatisierbar` (%d winget, %d npm) und %d Kandidaten in `nur mit Whitelist/Freigabe`."
        % (len(sensible), len(winget_sensible), len(npm_sensible), len(whitelist)))
    add("- **Strukturfrage:** Ein neuer optionaler Sammelschritt für winget-Upgrades sonstiger Programme "
        "in der TUI-Gruppe `Updates` (mit Whitelist/Unteroptionen) steht als Vorschlag in `Reports/IDEAS.md` zur Diskussion; "
        "alternativ können einzelne Programme in bestehende Schritte einsortiert werden. "
        "Die Entscheidung folgt nach der Sichtung, nicht durch diesen Bericht.")
    add("- **Grundsatz:** Keine Aufnahme in einen automatischen Schritt ohne ausdrückliche Freigabe. "
        "Treiber, Laufzeiten, Selbstupdater und lizenzgebundene Programme bleiben außen vor.")
    add()

    add("## 9. Reproduktion")
    add()
    add("```powershell")
    add(r"Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force")
    add(r".\Tools\Get-ProgramInventory.ps1")
    add(r'& "C:\Program Files\LibreOffice\program\python.exe" .\Tools\build-program-report.py %s' % DATE)
    add("```")
    add()
    add("Der Scan fragt die Erhöhung einmalig per UAC an. Wird sie abgelehnt, läuft er ohne Erhöhung weiter und vermerkt das im Bericht.")
    add()

    add("## 10. Dateien")
    add()
    add("- `Reports\\Programm-Inventar-%s.csv` – vollständige Inventur und Klassifizierung (maschinenlesbar)" % DATE)
    add("- `Reports\\Programm-Inventar-%s.ods` – lesbare Arbeitsmappe (Inventar mit Autofilter je Spalte, Zusammenfassung; Tastatursteuerung der Entscheidungs-Checkboxen per Dokumentmakro)" % DATE)
    add("- `Reports\\Programm-Update-Report-%s.md` – dieser Sichtungsbericht (Quelle)" % DATE)
    add("- `Reports\\Programm-Update-Report-%s.odt` – lesbare Fassung des Berichts" % DATE)
    add("- `Reports\\Programm-Inventar-%s.scan.json` – interne Scan-Metadaten (Quellenstatus, Erhöhung)" % DATE)
    add("- `Tools\\Get-ProgramInventory.ps1` – Scanwerkzeug")
    add("- `Tools\\build-program-report.py` – Berichtserzeugung (Markdown/ODT und ODS)")
    add()

    return "\n".join(lines) + "\n"


def write_markdown(data, meta):
    text = build_markdown(data, meta)
    with open(MD_PATH, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)
    print("MD:  %s (%d Bytes)" % (MD_PATH, os.path.getsize(MD_PATH)))


# ------------------------------------------------------------------ Writer

INLINE_RE = re.compile(r"(\*\*[^*]+\*\*|`[^`]+`)")


def insert_runs(text_obj, cursor, text, size, weight, color, mono_size=None):
    for part in INLINE_RE.split(text):
        if not part:
            continue
        if part.startswith("**") and part.endswith("**") and len(part) > 4:
            cursor.CharFontName = "Liberation Sans"
            cursor.CharHeight = size
            cursor.CharWeight = 150.0
            cursor.CharColor = color
            text_obj.insertString(cursor, part[2:-2], False)
        elif part.startswith("`") and part.endswith("`") and len(part) > 2:
            cursor.CharFontName = "Liberation Mono"
            cursor.CharHeight = mono_size if mono_size else max(7.5, size - 0.7)
            cursor.CharWeight = 100.0
            cursor.CharColor = color
            text_obj.insertString(cursor, part[1:-1], False)
        else:
            cursor.CharFontName = "Liberation Sans"
            cursor.CharHeight = size
            cursor.CharWeight = weight
            cursor.CharColor = color
            text_obj.insertString(cursor, part, False)


def add_paragraph(doc, text="", size=9.5, weight=100, color=0x000000,
                  before=0, after=140, indent=0, hang=0):
    body = doc.Text
    cursor = body.createTextCursor()
    cursor.gotoEnd(False)
    cursor.ParaTopMargin = before
    cursor.ParaBottomMargin = after
    cursor.ParaLeftMargin = indent
    cursor.ParaFirstLineIndent = hang
    insert_runs(body, cursor, text, size, weight, color)
    body.insertControlCharacter(cursor, PARAGRAPH_BREAK, False)


def add_heading(doc, text, level):
    size = {1: 19.0, 2: 14.0, 3: 11.5}.get(level, 11.0)
    add_paragraph(doc, text, size=size, weight=150, color=lo.NAVY,
                  before=300 if level > 1 else 0, after=110)


def add_code_line(doc, line):
    body = doc.Text
    cursor = body.createTextCursor()
    cursor.gotoEnd(False)
    cursor.ParaTopMargin = 0
    cursor.ParaBottomMargin = 0
    cursor.ParaLeftMargin = 300
    cursor.CharFontName = "Liberation Mono"
    cursor.CharHeight = 8.5
    cursor.CharColor = 0x333333
    cursor.CharBackColor = 0xF2F2F2
    body.insertString(cursor, line if line else " ", False)
    body.insertControlCharacter(cursor, PARAGRAPH_BREAK, False)


def paint_cell(cell, text, size, head, band=False, align=0):
    cell.setString("")
    if head:
        cell.BackColor = lo.NAVY
    elif band:
        cell.BackColor = lo.BAND
    try:
        cell.VertOrient = 1
    except Exception:  # noqa: BLE001
        pass
    cursor = cell.createTextCursor()
    cursor.gotoStart(False)
    cursor.ParaAdjust = {0: 0, 1: 2, 2: 1}.get(align, 0)
    color = lo.WHITE if head else 0x000000
    weight = 150.0 if head else 100.0
    insert_runs(cell, cursor, text, float(size), weight, color, mono_size=max(7.5, size - 0.7))


def add_table(doc, rows, size=8.2, tables=None):
    columns = len(rows[0])
    table = doc.createInstance("com.sun.star.text.TextTable")
    table.initialize(len(rows), columns)
    table.HeaderRowCount = 1
    table.RepeatHeadline = True
    cursor = doc.Text.createTextCursor()
    cursor.gotoEnd(False)
    doc.Text.insertTextContent(cursor, table, False)

    for r, row in enumerate(rows):
        for c in range(columns):
            value = row[c] if c < len(row) else ""
            cell = table.getCellByPosition(c, r)
            paint_cell(cell, value, size, head=(r == 0), band=(r % 2 == 0), align=0)
    if tables is not None:
        tables.append(table)
    add_paragraph(doc, "", after=0)


def parse_markdown(path):
    with open(path, "r", encoding="utf-8") as handle:
        lines = handle.read().splitlines()

    blocks = []
    index = 0
    while index < len(lines):
        line = lines[index]
        stripped = line.strip()
        if not stripped:
            index += 1
            continue
        if stripped.startswith("```"):
            code = []
            index += 1
            while index < len(lines) and not lines[index].strip().startswith("```"):
                code.append(lines[index])
                index += 1
            index += 1
            blocks.append(("code", code))
            continue
        if stripped.startswith("|"):
            table = []
            while index < len(lines) and lines[index].strip().startswith("|"):
                row = lines[index].strip().strip("|")
                cells = [cell.strip() for cell in row.split("|")]
                if not all(re.fullmatch(r":?-{2,}:?", cell) for cell in cells if cell):
                    table.append(cells)
                index += 1
            blocks.append(("table", table))
            continue
        if stripped.startswith("#"):
            level = len(stripped) - len(stripped.lstrip("#"))
            blocks.append(("heading", (level, stripped[level:].strip())))
            index += 1
            continue
        if stripped.startswith("- "):
            blocks.append(("bullet", stripped[2:].strip()))
            index += 1
            continue
        match = re.match(r"^(\d+)\.\s+(.*)$", stripped)
        if match:
            blocks.append(("numbered", (int(match.group(1)), match.group(2).strip())))
            index += 1
            continue
        blocks.append(("para", stripped))
        index += 1
    return blocks


def build_odt(ctx, meta):
    blocks = parse_markdown(MD_PATH)
    doc = lo.new_writer(ctx)
    lo.page_style(doc, landscape=True)
    doc.DocumentProperties.Title = "Programm- und Update-Inventar"
    doc.DocumentProperties.Subject = "WinMaintenance, Bestandsaufnahme und Update-Klassifizierung, Stand %s" % DATE
    doc.DocumentProperties.Author = "Dr. Michael G. Erfurth"

    tables = []
    for kind, value in blocks:
        if kind == "heading":
            level, text = value
            if level == 1:
                add_paragraph(doc, text, size=19.0, weight=150, color=lo.NAVY, after=60)
            else:
                add_heading(doc, text, level)
        elif kind == "para":
            add_paragraph(doc, value)
        elif kind == "bullet":
            add_paragraph(doc, "\u2022\u2002" + value, indent=420, hang=-320, after=70)
        elif kind == "numbered":
            number, text = value
            add_paragraph(doc, "%d.\u2002%s" % (number, text), indent=420, hang=-320, after=70)
        elif kind == "code":
            for line in value:
                add_code_line(doc, line)
            add_paragraph(doc, "", after=80)
        elif kind == "table":
            add_table(doc, value, tables=tables)

    if tables:
        try:
            lo.sync_writer_tables(tables)
        except Exception as exc:  # noqa: BLE001
            note("Spaltenbreiten nicht angepasst (%s)" % exc)

    size = lo.store(doc, ODT_PATH, "writer8")
    print("ODT: %s (%d Bytes)" % (ODT_PATH, size))
    try:
        doc.close(True)
    except Exception:  # noqa: BLE001
        pass


# -------------------------------------------------------------------- Calc


def sheet_title(sheet, title, subtitle, columns):
    last = column_letter(columns)
    title_range = sheet.getCellRangeByName("A1:%s1" % last)
    title_range.merge(True)
    sheet.getCellByPosition(0, 0).setString(title)
    title_range.CellBackColor = lo.NAVY
    title_range.VertJustify = VERT_CENTER
    title_range.CharFontName = "Liberation Sans"
    title_range.CharHeight = 14.0
    title_range.CharWeight = 150.0
    title_range.CharColor = lo.WHITE
    title_range.HoriJustify = HORI_LEFT

    sub_range = sheet.getCellRangeByName("A2:%s2" % last)
    sub_range.merge(True)
    sheet.getCellByPosition(0, 1).setString(subtitle)
    sub_range.CharFontName = "Liberation Sans"
    sub_range.CharHeight = 8.5
    sub_range.CharColor = lo.MUTED
    sub_range.HoriJustify = HORI_LEFT


def column_letter(count):
    letter = ""
    number = count
    while number > 0:
        number, remainder = divmod(number - 1, 26)
        letter = chr(ord("A") + remainder) + letter
    return letter


def sheet_head_row(sheet, headers, row_index=2):
    for index, text in enumerate(headers):
        cell = sheet.getCellByPosition(index, row_index)
        cell.setString(text)
        cell.CharFontName = "Liberation Sans"
        cell.CharHeight = 9.0
        cell.CharWeight = 150.0
        cell.CharColor = lo.WHITE
        cell.CellBackColor = lo.NAVY
        cell.HoriJustify = HORI_LEFT
        cell.VertJustify = VERT_CENTER


def fill_text_rows(sheet, rows, first_row=4):
    for offset, row in enumerate(rows):
        for col, value in enumerate(row):
            cell = sheet.getCellByPosition(col, first_row - 1 + offset)
            cell.CharFontName = "Liberation Sans"
            cell.CharHeight = 8.5
            cell.VertJustify = VERT_CENTER
            cell.HoriJustify = HORI_LEFT
            if offset % 2 == 1:
                cell.CellBackColor = lo.BAND
            cell.setString(str(value) if value is not None else "")


def add_autofilter(doc, sheet, ref, name):
    try:
        address = sheet.getCellRangeByName(ref).RangeAddress
        ranges = doc.DatabaseRanges
        if ranges.hasByName(name):
            ranges.removeByName(name)
        ranges.addNewByName(name, address)
        ranges.getByName(name).AutoFilter = True
    except Exception as exc:  # noqa: BLE001
        note("AutoFilter nicht gesetzt (%s)" % exc)


def freeze_rows(doc, rows=3):
    try:
        doc.getCurrentController().freezeAtPosition(0, rows)
    except Exception as exc:  # noqa: BLE001
        note("Fixierung nicht gesetzt (%s)" % exc)


def create_sheet(doc, name, title, subtitle, headers, rows, widths, first_sheet=False):
    if first_sheet:
        sheet = doc.Sheets.getByIndex(0)
        sheet.Name = name
    else:
        doc.Sheets.insertNewByName(name, doc.Sheets.Count)
        sheet = doc.Sheets.getByName(name)
    sheet_title(sheet, title, subtitle, len(headers))
    sheet_head_row(sheet, headers, 2)
    if rows:
        fill_text_rows(sheet, rows, first_row=4)
    for index, width in enumerate(widths):
        sheet.Columns.getByIndex(index).Width = width
    if rows:
        lo.add_checkbox_column(doc, sheet, rows, headers, first_row=4,
                               column_header="Entscheidung", name_prefix="Entscheidung")
        add_autofilter(doc, sheet, "A3:%s%d" % (column_letter(len(headers)), 3 + len(rows)), name)
    freeze_rows(doc, 3)
    return sheet


def build_ods(ctx, data, meta):
    doc = lo.new_calc(ctx)
    doc.DocumentProperties.Title = "Programm-Inventar %s" % DATE
    doc.DocumentProperties.Subject = "WinMaintenance, installierte Programme und Update-Klassifizierung"
    doc.DocumentProperties.Author = "Dr. Michael G. Erfurth"

    total = len(data)
    computer = meta.get("Computer", os.environ.get("COMPUTERNAME", DASH))
    elevated = "erhöht" if meta.get("Elevated") else "nicht erhöht"

    headers = [header for _, header in COLUMNS]
    keys = [key for key, _ in COLUMNS]
    rows = [[row.get(key, "") for key in keys] for row in data]
    create_sheet(
        doc, "Inventar", "Programm- und Update-Inventar",
        "%s · %s · %s · %d Einträge · CSV: Programm-Inventar-%s.csv" % (
            DATE, computer, elevated, total, DATE),
        headers, rows, COLUMN_WIDTHS, first_sheet=True)

    # Zusammenfassung
    doc.Sheets.insertNewByName("Zusammenfassung", doc.Sheets.Count)
    sheet = doc.Sheets.getByName("Zusammenfassung")
    sheet_title(sheet, "Zusammenfassung",
                "Verteilung nach Rubrik, Kategorie, Update-Weg, Quelle, Major-Upgrade und Pin-Status · %s" % DATE, 2)
    row_index = 2
    numeric_format = lo.number_format(doc, "0")
    sections = [
        ("Rubrik", Counter(row.get("Rubrik", "") for row in data)),
        ("Kategorie", Counter(row.get("Kategorie", "") for row in data)),
        ("Update-Weg", Counter(row.get("UpdateWeg", "") for row in data)),
        ("Quelle", Counter(row.get("Quelle", "") for row in data)),
        ("Major-Upgrade", Counter(row.get("MajorUpgrade", "") for row in data)),
        ("Pin-Status", Counter(row.get("PinStatus", "") for row in data)),
    ]
    for title, counts in sections:
        cell = sheet.getCellByPosition(0, row_index)
        cell.setString(title)
        cell.CharFontName = "Liberation Sans"
        cell.CharHeight = 10.0
        cell.CharWeight = 150.0
        cell.CharColor = lo.NAVY
        row_index += 1
        for name, count in sorted(counts.items(), key=lambda item: (-item[1], item[0])):
            left = sheet.getCellByPosition(0, row_index)
            left.setString(name)
            left.CharFontName = "Liberation Sans"
            left.CharHeight = 9.0
            right = sheet.getCellByPosition(1, row_index)
            right.setValue(float(count))
            right.CharFontName = "Liberation Sans"
            right.CharHeight = 9.0
            right.NumberFormat = numeric_format
            right.HoriJustify = HORI_RIGHT
            row_index += 1
        row_index += 1

    open_updates = sum(1 for row in data if not is_dash(row.get("VerfuegbareVersion")))
    cell = sheet.getCellByPosition(0, row_index)
    cell.setString("Offene Updates (verfügbare Version vorhanden)")
    cell.CharFontName = "Liberation Sans"
    cell.CharHeight = 10.0
    cell.CharWeight = 150.0
    cell.CharColor = lo.NAVY
    right = sheet.getCellByPosition(1, row_index)
    right.setValue(float(open_updates))
    right.NumberFormat = numeric_format
    right.HoriJustify = HORI_RIGHT
    for index, width in enumerate([5600, 1800]):
        sheet.Columns.getByIndex(index).Width = width

    row_index += 2
    for offset, line in enumerate((
        "Tastatursteuerung (Dokumentmakros erlauben)",
        "Leertaste: Entscheidung der ausgewählten Zelle umschalten",
        "J / Y / W / T / 1: Wahr · N / F / 0: Falsch (Zelle in Spalte Entscheidung auswählen)",
    )):
        note_cell = sheet.getCellByPosition(0, row_index + offset)
        note_cell.setString(line)
        note_cell.CharFontName = "Liberation Sans"
        note_cell.CharHeight = 9.0
        note_cell.CharWeight = 150.0 if offset == 0 else 100.0
        note_cell.CharColor = lo.NAVY if offset == 0 else 0x555555

    lo.embed_choice_keys(doc, "Inventar", headers.index("Entscheidung"),
                         first_row=4, module_name="Entscheidung")
    size = lo.store(doc, ODS_PATH, "calc8")
    print("ODS: %s (%d Bytes)" % (ODS_PATH, size))
    try:
        doc.close(True)
    except Exception:  # noqa: BLE001
        pass


def main():
    if not os.path.exists(CSV_PATH):
        sys.exit("CSV fehlt: %s (zuerst Tools\\Get-ProgramInventory.ps1 ausfuehren)" % CSV_PATH)

    data = load_csv()
    meta = load_meta()
    write_markdown(data, meta)

    ctx = ensure_listener()
    try:
        build_odt(ctx, meta)
        build_ods(ctx, data, meta)
    finally:
        try:
            lo.desktop(ctx).terminate()
        except Exception:  # noqa: BLE001
            pass
        time.sleep(0.5)
        lo.cleanup([BASE, SCRIPT_DIR])


if __name__ == "__main__":
    main()

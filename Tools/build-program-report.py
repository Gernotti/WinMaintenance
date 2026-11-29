# -*- coding: utf-8 -*-
"""Erzeugt ODT und ODS zum Programm- und Update-Inventar.

Quellen sind `Reports/Programm-Update-Report-<Datum>.md` und
`Reports/Programm-Inventar-<Datum>.csv`. Das ODT wird aus dem Markdown
aufgebaut, das ODS aus der CSV (Inventar, Kandidaten, Zusammenfassung).

Aufruf mit dem Python von LibreOffice:

    "C:\\Program Files\\LibreOffice\\program\\python.exe" Tools\\build-program-report.py [Datum]

Ohne Datum gilt der heutige Tag (yyyy-MM-dd). Der Listener wird bei Bedarf
selbst gestartet und am Ende beendet.
"""
import csv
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
ODS_PATH = os.path.join(BASE, "Programm-Inventar-%s.ods" % DATE)

SOFFICE = r"C:\Program Files\LibreOffice\program\soffice.exe"
PROFILE_DIR = os.path.join(tempfile.gettempdir(), "opencode", "lo_profile")
PORT = lo.PORT

PARAGRAPH_BREAK = uno.getConstantByName("com.sun.star.text.ControlCharacter.PARAGRAPH_BREAK")
HORI_LEFT = uno.Enum("com.sun.star.table.CellHoriJustify", "LEFT")
HORI_CENTER = uno.Enum("com.sun.star.table.CellHoriJustify", "CENTER")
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
    except Exception:
        pass
    cursor = cell.createTextCursor()
    cursor.gotoStart(False)
    cursor.ParaAdjust = {0: 0, 1: 2, 2: 1}.get(align, 0)
    color = lo.WHITE if head else 0x000000
    weight = 150.0 if head else 100.0
    insert_runs(cell, cursor, text, float(size), weight, color, mono_size=max(7.5, size - 0.7))


def add_table(doc, rows, size=8.2):
    columns = len(rows[0])
    header = [str(cell).strip().lower() for cell in rows[0]]
    numeric_columns = set()
    if columns == 2:
        if header[1].startswith("anzahl"):
            weights = [3.4, 0.8]
            numeric_columns.add(1)
        elif header[0] in ("quelle", "risiko"):
            weights = [1.15, 2.85]
        else:
            weights = [3.0, 1.0]
    elif columns == 3:
        weights = [1.2, 2.2, 3.4]
    elif columns == 4:
        weights = [2.0, 2.2, 1.0, 2.5]
    elif columns == 5:
        weights = [2.1, 1.8, 0.85, 0.75, 2.6]
    else:
        weights = [1.0] * columns

    table = doc.createInstance("com.sun.star.text.TextTable")
    table.initialize(len(rows), columns)
    table.HeaderRowCount = 1
    table.RepeatHeadline = True
    cursor = doc.Text.createTextCursor()
    cursor.gotoEnd(False)
    doc.Text.insertTextContent(cursor, table, False)
    lo.writer_columns(table, weights)

    for r, row in enumerate(rows):
        for c in range(columns):
            value = row[c] if c < len(row) else ""
            cell = table.getCellByPosition(c, r)
            align = 2 if (r > 0 and c in numeric_columns) else 0
            paint_cell(cell, value, size, head=(r == 0), band=(r % 2 == 0), align=align)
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


def build_odt(ctx):
    blocks = parse_markdown(MD_PATH)
    doc = lo.new_writer(ctx)
    lo.page_style(doc, landscape=False)
    doc.DocumentProperties.Title = "Programm- und Update-Inventar"
    doc.DocumentProperties.Subject = "WinMaintenance, systemweiter Scan C:/D:, Stand 17.11.2026"
    doc.DocumentProperties.Author = "Dr. Michael G. Erfurth"

    for kind, value in blocks:
        if kind == "heading":
            level, text = value
            if level == 1:
                add_paragraph(doc, text, size=19.0, weight=150, color=lo.NAVY, after=60)
            else:
                add_heading(doc, text, level)
        elif kind == "para":
            if value.startswith("**Systemweiter Scan"):
                add_paragraph(doc, value, size=8.5, color=lo.MUTED, after=240)
            elif value.startswith("**Stand 17.11.2026"):
                add_paragraph(doc, value, size=8.5, color=lo.MUTED, after=240)
            else:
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
            add_table(doc, value)

    size = lo.store(doc, ODT_PATH, "writer8")
    print("ODT: %s (%d Bytes)" % (ODT_PATH, size))
    try:
        doc.close(True)
    except Exception:
        pass


# -------------------------------------------------------------------- Calc


def cell_format(doc, pattern):
    locale = uno.createUnoStruct("com.sun.star.lang.Locale")
    locale.Language = "de"
    locale.Country = "DE"
    key = doc.NumberFormats.queryKey(pattern, locale, True)
    if key == -1:
        key = doc.NumberFormats.addNew(pattern, locale)
    return key


def sheet_title(sheet, title, subtitle, columns):
    last = chr(ord("A") + columns - 1)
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


def fill_text_rows(sheet, rows, first_row=3):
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


def build_ods(ctx):
    with open(CSV_PATH, "r", encoding="utf-8-sig", newline="") as handle:
        data = list(csv.DictReader(handle))

    doc = lo.new_calc(ctx)
    doc.DocumentProperties.Title = "Programm-Inventar 17.11.2026"
    doc.DocumentProperties.Subject = "WinMaintenance, installierte Programme und Update-Wege"
    doc.DocumentProperties.Author = "Dr. Michael G. Erfurth"

    headers = ["Name", "Version", "Hersteller", "Quelle", "Kategorie",
               "Installationsort", "Laufwerk", "Chocolatey", "winget-ID",
               "winget-Quelle", "winget verfügbar", "Update-Weg",
               "Vorschlag", "Skript-Erweiterung", "Hinweis"]
    keys = ["Name", "Version", "Hersteller", "Quelle", "Kategorie",
            "Installationsort", "Laufwerk", "Chocolatey", "WingetId",
            "WingetQuelle", "WingetVerfuegbar", "UpdateWeg",
            "Vorschlag", "SkriptErweiterung", "Hinweis"]

    sheet = doc.Sheets.getByIndex(0)
    sheet.Name = "Inventar"
    sheet_title(sheet, "Programm- und Update-Inventar",
                "17.11.2026 · C: und D: · Registry, Store/MSIX, Chocolatey, winget · %d Einträge" % len(data),
                len(headers))
    sheet_head_row(sheet, headers)
    rows = [[row[key] for key in keys] for row in data]
    fill_text_rows(sheet, rows, first_row=4)

    widths = [5600, 1700, 4300, 2400, 2200, 6500, 900, 2400, 4300, 1500, 1800, 2900, 5000, 2100, 6800]
    for index, width in enumerate(widths):
        sheet.Columns.getByIndex(index).Width = width

    last_row = 3 + len(rows)
    add_autofilter(doc, sheet, "A3:O%d" % last_row, "Inventar")
    try:
        doc.getCurrentController().freezeAtPosition(0, 3)
    except Exception as exc:  # noqa: BLE001
        note("Fixierung nicht gesetzt (%s)" % exc)

    # Kandidaten
    candidate_keys = ["Name", "Kategorie", "Quelle", "WingetId", "Version",
                      "WingetVerfuegbar", "SkriptErweiterung", "Vorschlag", "Hinweis"]
    candidate_headers = ["Name", "Kategorie", "Quelle", "winget-ID", "Installiert",
                         "Verfügbar", "Empfehlung", "Vorschlag", "Hinweis"]
    candidates = [row for row in data if row["SkriptErweiterung"] in ("Ja", "Vielleicht")]
    sheet2 = doc.Sheets.insertNewByName("Kandidaten", doc.Sheets.Count)
    sheet2 = doc.Sheets.getByName("Kandidaten")
    sheet_title(sheet2, "Update-Kandidaten (Ja/Vielleicht)",
                "28 sofort per winget, 7 mit Vorbehalt · Stand 17.11.2026", len(candidate_headers))
    sheet_head_row(sheet2, candidate_headers)
    fill_text_rows(sheet2, [[row[key] for key in candidate_keys] for row in candidates], first_row=4)
    for index, width in enumerate([5200, 2600, 2600, 4600, 1600, 1800, 2200, 5200, 6200]):
        sheet2.Columns.getByIndex(index).Width = width
    add_autofilter(doc, sheet2, "A3:I%d" % (3 + len(candidates)), "Kandidaten")

    # Zusammenfassung
    sheet3 = doc.Sheets.insertNewByName("Zusammenfassung", doc.Sheets.Count)
    sheet3 = doc.Sheets.getByName("Zusammenfassung")
    sheet_title(sheet3, "Zusammenfassung",
                "Verteilung nach Kategorie, Update-Weg und Empfehlung · 17.11.2026", 2)
    row_index = 2
    for title, key in (("Kategorie", "Kategorie"), ("Update-Weg", "UpdateWeg"),
                       ("Empfehlung", "SkriptErweiterung")):
        cell = sheet3.getCellByPosition(0, row_index)
        cell.setString(title)
        cell.CharFontName = "Liberation Sans"
        cell.CharHeight = 10.0
        cell.CharWeight = 150.0
        cell.CharColor = lo.NAVY
        row_index += 1
        counts = Counter(row[key] for row in data)
        for name, count in sorted(counts.items(), key=lambda item: (-item[1], item[0])):
            left = sheet3.getCellByPosition(0, row_index)
            left.setString(name)
            left.CharFontName = "Liberation Sans"
            left.CharHeight = 9.0
            right = sheet3.getCellByPosition(1, row_index)
            right.setValue(float(count))
            right.CharFontName = "Liberation Sans"
            right.CharHeight = 9.0
            right.NumberFormat = cell_format(doc, "0")
            right.HoriJustify = HORI_RIGHT
            row_index += 1
        row_index += 1

    for index, width in enumerate([5200, 1600]):
        sheet3.Columns.getByIndex(index).Width = width

    size = lo.store(doc, ODS_PATH, "calc8")
    print("ODS: %s (%d Bytes)" % (ODS_PATH, size))
    try:
        doc.close(True)
    except Exception:
        pass


def main():
    if not os.path.exists(MD_PATH):
        sys.exit("Markdown fehlt: %s" % MD_PATH)
    if not os.path.exists(CSV_PATH):
        sys.exit("CSV fehlt: %s" % CSV_PATH)

    ctx = ensure_listener()
    try:
        build_odt(ctx)
        build_ods(ctx)
    finally:
        try:
            lo.desktop(ctx).terminate()
        except Exception:
            pass
        time.sleep(0.5)
        lo.cleanup([BASE, SCRIPT_DIR])


if __name__ == "__main__":
    main()

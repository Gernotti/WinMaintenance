# -*- coding: utf-8 -*-
"""Erzeugt ODT und ODS zum Performance-Bericht.

Quelle bleiben Markdown und CSV. Das Skript liest den Bericht als einfaches
Markdown (Ueberschriften, Absaetze, Listen, Tabellen, Codebloecke) und baut
daraus ein gestaltetes Writer-Dokument. Die Mess-CSV wird als Calc-Arbeitsblatt
mit Kopfzeile, Fixierung und AutoFilter ausgegeben, dazu eine
Zusammenfassungsseite.

Aufruf mit dem Python von LibreOffice:

    "C:\\Program Files\\LibreOffice\\program\\python.exe" Tools\\build-performance-report.py

Optionen: --md, --csv, --odt, --ods
"""

import argparse
import csv
import json
import os
import re
import sys
import time
import uno



BASE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Reports")
BASE = os.path.abspath(BASE)

SOFFICE = r"C:\Program Files\LibreOffice\program\soffice.exe"
PORT = 2002
PROFILE = os.path.join(
    os.environ.get("TEMP", os.path.join(os.environ.get("USERPROFILE", ""), "AppData", "Local", "Temp")),
    "opencode", "lo_profile")

NAVY = 0x1F3864
MUTED = 0x595959
BAND = 0xF2F5FA
WHITE = 0xFFFFFF
RULE = 0xD9D9D9

PARAGRAPH_BREAK = uno.getConstantByName("com.sun.star.text.ControlCharacter.PARAGRAPH_BREAK")
LINE_BREAK = uno.getConstantByName("com.sun.star.text.ControlCharacter.LINE_BREAK")
HORI_LEFT = uno.Enum("com.sun.star.table.CellHoriJustify", "LEFT")
HORI_CENTER = uno.Enum("com.sun.star.table.CellHoriJustify", "CENTER")
HORI_RIGHT = uno.Enum("com.sun.star.table.CellHoriJustify", "RIGHT")
VERT_CENTER = uno.Enum("com.sun.star.table.CellVertJustify", "CENTER")

DEFAULT_META = {
    "title": "Performance-Test: Linting und Fehlertests",
    "odt_subject": "WinMaintenance, Messung",
    "odt_subtitle": "Stand · PowerShell 5.1 und PowerShell 7",
    "ods_title": "Performance-Messung",
    "ods_subject": "WinMaintenance, Linting und Pester",
    "ods_subtitle": "Messung · PowerShell 5.1 und PowerShell 7",
    "date": "",
    "version": "",
    "git_commit": "",
    "mode": "",
    "report_md": "Performance.md",
    "csv_name": "Performance-Messung.csv",
    "commands": [],
    "quality_gates": {},
    "security_checks": [],
}


def load_meta(path):
    meta = dict(DEFAULT_META)
    if not path:
        return meta
    with open(path, "r", encoding="utf-8-sig") as handle:
        data = json.load(handle)
    report = data.get("Report") or {}
    paths = data.get("Paths") or {}
    meta.update({
        "title": data.get("Title") or meta["title"],
        "odt_subject": report.get("OdtSubject") or meta["odt_subject"],
        "odt_subtitle": report.get("OdtSubtitle") or meta["odt_subtitle"],
        "ods_title": report.get("OdsTitle") or meta["ods_title"],
        "ods_subject": report.get("OdsSubject") or meta["ods_subject"],
        "ods_subtitle": report.get("OdsSubtitle") or meta["ods_subtitle"],
        "date": data.get("DateDisplay") or "",
        "version": data.get("Version") or "",
        "git_commit": data.get("GitCommit") or "",
        "mode": data.get("Mode") or "",
        "report_md": report.get("Markdown") or os.path.basename(str(data.get("Report", {}).get("MarkdownPath", "")) or ""),
        "csv_name": os.path.basename(paths.get("Csv") or ""),
        "commands": list(data.get("Commands") or []),
        "quality_gates": data.get("QualityGates") or {},
        "security_checks": list(data.get("SecurityChecks") or []),
    })
    if not meta["report_md"]:
        meta["report_md"] = meta["ods_title"]
    return meta


def note(message):
    print("Hinweis: %s" % message)


def ensure_listener():
    if not os.path.exists(SOFFICE):
        sys.exit("LibreOffice nicht gefunden: %s" % SOFFICE)
    import subprocess
    subprocess.Popen([
        SOFFICE, "--headless", "--invisible", "--norestore", "--nologo", "--nodefault",
        "-env:UserInstallation=file:///%s" % PROFILE.replace("\\", "/"),
        "--accept=socket,host=127.0.0.1,port=%d;urp;StarOffice.ComponentContext" % PORT,
    ])
    local = uno.getComponentContext()
    resolver = local.ServiceManager.createInstanceWithContext(
        "com.sun.star.bridge.UnoUrlResolver", local)
    last = None
    for _ in range(80):
        try:
            return resolver.resolve(
                "uno:socket,host=127.0.0.1,port=%d;urp;StarOffice.ComponentContext" % PORT)
        except Exception as exc:  # noqa: BLE001
            last = exc
            time.sleep(0.25)
    raise last


def close_doc(doc):
    try:
        doc.close(True)
    except Exception:  # noqa: BLE001
        pass


# ------------------------------------------------------------------ Markdown

def parse_markdown(path):
    blocks = []
    with open(path, "r", encoding="utf-8-sig") as handle:
        lines = handle.read().splitlines()

    index = 0
    while index < len(lines):
        line = lines[index]
        stripped = line.strip()

        if not stripped:
            index += 1
            continue

        if stripped.startswith("```"):
            index += 1
            code = []
            while index < len(lines) and not lines[index].strip().startswith("```"):
                code.append(lines[index])
                index += 1
            blocks.append(("code", code))
            index += 1
            continue

        match = re.match(r"^(#{1,3})\s+(.*)$", stripped)
        if match:
            blocks.append(("h%d" % len(match.group(1)), match.group(2).strip()))
            index += 1
            continue

        if stripped.startswith("|"):
            rows = []
            while index < len(lines) and lines[index].strip().startswith("|"):
                raw = lines[index].strip()
                index += 1
                if re.match(r"^\|[\s:|-]+\|$", raw):
                    continue
                cells = [cell.strip() for cell in raw.strip("|").split("|")]
                rows.append(cells)
            if rows:
                blocks.append(("table", rows))
            continue

        if stripped.startswith("- "):
            items = []
            while index < len(lines) and lines[index].strip().startswith("- "):
                items.append(lines[index].strip()[2:].strip())
                index += 1
            blocks.append(("bullets", items))
            continue

        match = re.match(r"^(\d+)\.\s+(.*)$", stripped)
        if match:
            items = []
            while index < len(lines):
                item = re.match(r"^(\d+)\.\s+(.*)$", lines[index].strip())
                if not item:
                    break
                items.append(item.group(2).strip())
                index += 1
            blocks.append(("numbers", items))
            continue

        paragraph = stripped
        hard_break = line.endswith("  ")
        index += 1
        while index < len(lines):
            following = lines[index].strip()
            if (not following or following.startswith(("#", "|", "- ", "```"))
                    or re.match(r"^\d+\.\s", following)):
                break
            paragraph += ("\n" if hard_break else " ") + following
            hard_break = lines[index].endswith("  ")
            index += 1
        blocks.append(("p", paragraph))

    return blocks


def write_runs(cursor, text, size=9.5, color=0x000000, font="Liberation Sans"):
    """Schreibt Text mit **fett**-Auszeichnung an den Cursor."""
    cursor.CharFontName = font
    cursor.CharHeight = float(size)
    cursor.CharColor = int(color)
    for position, part in enumerate(text.split("**")):
        if not part:
            continue
        cursor.CharWeight = 150.0 if position % 2 == 1 else 100.0
        cursor.getText().insertString(cursor, part, False)


def add_paragraph(doc, text, size=9.5, weight=100, color=0x000000, before=0, after=150,
                  font="Liberation Sans"):
    cursor = doc.Text.createTextCursor()
    cursor.gotoEnd(False)
    cursor.ParaTopMargin = int(before)
    cursor.ParaBottomMargin = int(after)
    cursor.ParaAdjust = 0
    cursor.CharFontName = font
    cursor.CharHeight = float(size)
    cursor.CharColor = int(color)
    segments = text.split("\n")
    for segment_index, segment in enumerate(segments):
        for position, part in enumerate(segment.split("**")):
            if not part:
                continue
            cursor.CharWeight = 150.0 if position % 2 == 1 else float(weight)
            doc.Text.insertString(cursor, part, False)
        if segment_index < len(segments) - 1:
            doc.Text.insertControlCharacter(cursor, LINE_BREAK, False)
    doc.Text.insertControlCharacter(cursor, PARAGRAPH_BREAK, False)


def add_heading(doc, text, level):
    sizes = {1: 19.0, 2: 13.0, 3: 11.0}
    before = {1: 0, 2: 320, 3: 220}
    after = {1: 80, 2: 110, 3: 90}
    add_paragraph(doc, text, size=sizes[level], weight=150, color=NAVY,
                  before=before[level], after=after[level])


def add_bullets(doc, items, numbered=False):
    for position, item in enumerate(items, start=1):
        marker = "%d.  " % position if numbered else "\u2022  "
        cursor = doc.Text.createTextCursor()
        cursor.gotoEnd(False)
        cursor.ParaBottomMargin = 90
        cursor.ParaLeftMargin = 500
        cursor.ParaFirstLineIndent = -350
        cursor.CharFontName = "Liberation Sans"
        cursor.CharHeight = 9.5
        doc.Text.insertString(cursor, marker, False)
        write_runs(cursor, item)
        doc.Text.insertControlCharacter(cursor, PARAGRAPH_BREAK, False)


def add_code(doc, lines):
    for line in lines:
        cursor = doc.Text.createTextCursor()
        cursor.gotoEnd(False)
        cursor.ParaBottomMargin = 0
        cursor.ParaLeftMargin = 400
        cursor.CharFontName = "Liberation Mono"
        cursor.CharHeight = 8.0
        cursor.CharColor = 0x333333
        cursor.CharBackColor = 0xF4F4F4
        doc.Text.insertString(cursor, line if line else " ", False)
        doc.Text.insertControlCharacter(cursor, PARAGRAPH_BREAK, False)
    add_paragraph(doc, "", after=60)


def add_table(doc, rows, size=8.3):
    columns = max(len(row) for row in rows)
    table = doc.createInstance("com.sun.star.text.TextTable")
    table.initialize(len(rows), columns)
    try:
        table.HoriOrient = 7
        table.RelativeWidth = 0
        table.Width = 17000
        table.Split = False
        table.HeaderRowCount = 1
        table.RepeatHeadline = True
    except Exception as exc:  # noqa: BLE001
        note("Tabelleneigenschaften nicht gesetzt (%s)" % exc)

    cursor = doc.Text.createTextCursor()
    cursor.gotoEnd(False)
    doc.Text.insertTextContent(cursor, table, False)

    widths = [0] * columns
    for row in rows:
        for index, value in enumerate(row):
            widths[index] = max(widths[index], min(len(value), 60))
    widths = [max(width, 6) for width in widths]

    for row_index, row in enumerate(rows):
        for col_index in range(columns):
            cell = table.getCellByPosition(col_index, row_index)
            value = row[col_index] if col_index < len(row) else ""
            numeric = bool(re.match(r"^[\d.,\s\u2013\u2014%-]+$", value)) and any(ch.isdigit() for ch in value)
            align = 2 if numeric else 0
            if row_index == 0:
                paint(cell, value, size=size, weight=150, color=WHITE, back=NAVY, align=1)
            else:
                back = BAND if row_index % 2 == 0 else None
                paint(cell, value, size=size, weight=100, color=0x000000, back=back, align=align)

    try:
        separators = table.TableColumnSeparators
        total = float(sum(widths))
        accumulated = 0.0
        for index, width in enumerate(widths[:-1]):
            accumulated += width
            separators[index].Position = int(accumulated * 10000 / total)
        table.TableColumnSeparators = separators
    except Exception as exc:  # noqa: BLE001
        note("Spaltenbreiten nicht gesetzt (%s)" % exc)

    # Absatz hinter der Tabelle fuer Abstand zum naechsten Block.
    add_paragraph(doc, "", after=80)


def paint(cell, text, size=8.3, weight=100, color=0x000000, back=None, align=0):
    cell.setString("" if text is None else str(text))
    if back is not None:
        cell.BackColor = back
    try:
        cell.VertOrient = 1
    except Exception:  # noqa: BLE001
        pass
    cursor = cell.createTextCursor()
    cursor.gotoStart(False)
    cursor.gotoEnd(True)
    cursor.CharFontName = "Liberation Sans"
    cursor.CharHeight = float(size)
    cursor.CharWeight = float(weight)
    cursor.CharColor = int(color)
    cursor.ParaAdjust = {0: 0, 1: 2, 2: 1}.get(align, 0)
    cursor.ParaBottomMargin = 0
    cursor.ParaTopMargin = 0


def build_odt(ctx, md_path, odt_path, meta):
    doc = ctx.ServiceManager.createInstanceWithContext(
        "com.sun.star.frame.Desktop", ctx).loadComponentFromURL(
            "private:factory/swriter", "_blank", 0, ())
    doc.DocumentProperties.Title = meta["title"]
    doc.DocumentProperties.Subject = meta["odt_subject"]
    doc.DocumentProperties.Author = "Dr. Michael G. Erfurth"

    styles = doc.StyleFamilies.getByName("PageStyles")
    style = styles.getByName("Standard") if styles.hasByName("Standard") else styles.getByName("Default")
    style.Width, style.Height = 21000, 29700
    style.LeftMargin = 1000
    style.RightMargin = 1000
    style.TopMargin = 1200
    style.BottomMargin = 1200

    first_heading = True
    for kind, payload in parse_markdown(md_path):
        if kind == "h1":
            add_heading(doc, payload, 1)
            add_paragraph(doc, meta["odt_subtitle"], size=8.5, color=MUTED, after=260)
            first_heading = False
        elif kind == "h2":
            add_heading(doc, payload, 2)
        elif kind == "h3":
            add_heading(doc, payload, 3)
        elif kind == "p":
            add_paragraph(doc, payload)
        elif kind == "bullets":
            add_bullets(doc, payload)
        elif kind == "numbers":
            add_bullets(doc, payload, numbered=True)
        elif kind == "code":
            add_code(doc, payload)
        elif kind == "table":
            add_table(doc, payload)

    if first_heading:
        note("Keine H1-Ueberschrift gefunden.")

    doc.storeToURL(uno.systemPathToFileUrl(os.path.abspath(odt_path)),
                   (prop("FilterName", "writer8"), prop("Overwrite", True)))
    size = os.path.getsize(odt_path)
    close_doc(doc)
    print("ODT: %s (%d Bytes)" % (odt_path, size))


# ---------------------------------------------------------------------- Calc

def prop(name, value):
    item = uno.createUnoStruct("com.sun.star.beans.PropertyValue")
    item.Name = name
    item.Value = value
    return item


def number_format(doc, pattern):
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
    title_range.CellBackColor = NAVY
    title_range.VertJustify = VERT_CENTER
    title_range.CharFontName = "Liberation Sans"
    title_range.CharHeight = 13.0
    title_range.CharWeight = 150.0
    title_range.CharColor = WHITE
    title_range.HoriJustify = HORI_LEFT

    sub_range = sheet.getCellRangeByName("A2:%s2" % last)
    sub_range.merge(True)
    sheet.getCellByPosition(0, 1).setString(subtitle)
    sub_range.CharFontName = "Liberation Sans"
    sub_range.CharHeight = 8.5
    sub_range.CharColor = MUTED
    sub_range.HoriJustify = HORI_LEFT


def head_row(sheet, headers, row_index=2):
    for index, text in enumerate(headers):
        cell = sheet.getCellByPosition(index, row_index)
        cell.setString(text)
        cell.CharFontName = "Liberation Sans"
        cell.CharHeight = 9.0
        cell.CharWeight = 150.0
        cell.CharColor = WHITE
        cell.CellBackColor = NAVY
        cell.HoriJustify = HORI_LEFT if index in (0, 3, 4) else HORI_CENTER
        cell.VertJustify = VERT_CENTER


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


def build_ods(ctx, csv_path, ods_path, meta):
    with open(csv_path, "r", encoding="utf-8-sig", newline="") as handle:
        rows = list(csv.DictReader(handle))

    doc = ctx.ServiceManager.createInstanceWithContext(
        "com.sun.star.frame.Desktop", ctx).loadComponentFromURL(
            "private:factory/scalc", "_blank", 0, ())
    doc.DocumentProperties.Title = meta["ods_title"]
    doc.DocumentProperties.Subject = meta["ods_subject"]
    doc.DocumentProperties.Author = "Dr. Michael G. Erfurth"

    seconds = number_format(doc, "0,000")

    sheet = doc.Sheets.getByIndex(0)
    sheet.Name = "Messung"
    headers = ["Engine", "Phase", "Bereich", "Datei", "Test", "Sekunden", "Ergebnis", "Meldung"]
    for index, text in enumerate(headers):
        cell = sheet.getCellByPosition(index, 0)
        cell.setString(text)
        cell.CharFontName = "Liberation Sans"
        cell.CharHeight = 9.0
        cell.CharWeight = 150.0
        cell.CharColor = WHITE
        cell.CellBackColor = NAVY
        cell.HoriJustify = HORI_LEFT if index in (0, 3, 4) else HORI_CENTER
        cell.VertJustify = VERT_CENTER

    for row_index, record in enumerate(rows, start=1):
        values = [record.get("Engine", ""), record.get("Phase", ""), record.get("Area", ""),
                  record.get("File", ""), record.get("Test", ""), record.get("Seconds", ""),
                  record.get("Result", ""), record.get("Message", "")]
        for col_index, value in enumerate(values):
            cell = sheet.getCellByPosition(col_index, row_index)
            cell.CharFontName = "Liberation Sans"
            cell.CharHeight = 8.5
            cell.VertJustify = VERT_CENTER
            if row_index % 2 == 0:
                cell.CellBackColor = BAND
            if col_index == 5:
                try:
                    cell.setValue(float(value))
                    cell.NumberFormat = seconds
                except ValueError:
                    cell.setString(value)
                cell.HoriJustify = HORI_RIGHT
            elif col_index in (0, 1, 6):
                cell.setString(value)
                cell.HoriJustify = HORI_CENTER
            else:
                cell.setString(value)
                cell.HoriJustify = HORI_LEFT

    for index, width in enumerate([1500, 2600, 1800, 4800, 8000, 1500, 1900, 8000]):
        sheet.Columns.getByIndex(index).Width = width
    add_autofilter(doc, sheet, "A1:H%d" % (len(rows) + 1), "Messung")
    try:
        doc.getCurrentController().freezeAtPosition(0, 1)
    except Exception as exc:  # noqa: BLE001
        note("Fixierung nicht gesetzt (%s)" % exc)

    # Zusammenfassung
    summary = doc.Sheets.insertNewByName("Zusammenfassung", doc.Sheets.Count)
    summary = doc.Sheets.getByName("Zusammenfassung")
    sheet_title(summary, meta["ods_title"] + ": Zusammenfassung", meta["ods_subtitle"], 4)
    head_row(summary, ["Phase", "PowerShell 5.1 (s)", "PowerShell 7 (s)", "Bemerkung"], 3)

    totals = {"PS51": {}, "PS7": {}}
    for record in rows:
        engine = record.get("Engine", "")
        phase = record.get("Phase", "")
        if engine not in totals:
            continue
        try:
            value = float(record.get("Seconds", "0"))
        except ValueError:
            value = 0.0
        totals[engine][phase] = totals[engine].get(phase, 0.0) + value

    phase_labels = [
        ("engine-startup", "Engine-Start", "Mittel aus 3 Aufrufen"),
        ("import", "Modulimport", "einmal je Prozess"),
        ("manifest", "Manifestprüfung", "Test-ModuleManifest"),
        ("analyzer-total", "PSScriptAnalyzer kalt", "ohne Cache; beide Engines"),
        ("analyzer-cached", "PSScriptAnalyzer mit Datei-Cache", "warmer Lauf; beide Engines"),
        ("copy-module", "Modulordner kopieren", "Mittel aus 3 Läufen"),
        ("pester-parallel", "Pester-Suite parallel", "Invoke-TestsParallel -Engine All"),
        ("pester-full", "Pester seriell", "vollständiger Lauf je Engine"),
        ("pester-file", "Pester je Datei", "Summe aus Einzelprozessen"),
        ("pester-test", "Testfälle", "Summe aus Einzelprozessen"),
    ]
    present_phases = set(totals["PS51"]) | set(totals["PS7"])
    selected_labels = [item for item in phase_labels if item[0] in present_phases]
    zero = number_format(doc, "0,0")
    for offset, (phase, label, remark) in enumerate(selected_labels):
        row = 4 + offset
        values = [label, totals["PS51"].get(phase, 0.0), totals["PS7"].get(phase, 0.0), remark]
        for col, value in enumerate(values):
            cell = summary.getCellByPosition(col, row)
            cell.CharFontName = "Liberation Sans"
            cell.CharHeight = 9.0
            cell.VertJustify = VERT_CENTER
            if offset % 2 == 1:
                cell.CellBackColor = BAND
            if col in (1, 2):
                cell.setValue(float(value))
                cell.NumberFormat = zero
                cell.HoriJustify = HORI_RIGHT
            else:
                cell.setString(str(value))
                cell.HoriJustify = HORI_LEFT

    gate_names = [
        ("MeasureCompleted", "Messlauf abgeschlossen"),
        ("LintCleanBothEngines", "PSScriptAnalyzer 0 Befunde in beiden Engines"),
        ("PesterSuiteBothEngines", "Pester-Suite bestanden in beiden Engines"),
        ("ManifestValid", "Manifest gültig"),
        ("DeployDriftCheck", "Deploy-Drift-Check aktuell"),
        ("DeployArtifacts", "Deploy-Artefakte vollständig"),
        ("DeployZipClean", "Deploy-ZIP bereinigt und bytegleich"),
        ("SecurityChecks", "Sicherheitschecks bestanden"),
    ]
    gates = meta.get("quality_gates") or {}
    gate_row = 5 + len(selected_labels)
    head_row(summary, ["Qualitätsgate", "Status", "", ""], gate_row)
    for offset, (key, label) in enumerate(gate_names):
        row = gate_row + 1 + offset
        passed = bool(gates.get(key, False))
        values = [label, "bestanden" if passed else "fehlgeschlagen", "", ""]
        for col, value in enumerate(values):
            cell = summary.getCellByPosition(col, row)
            cell.CharFontName = "Liberation Sans"
            cell.CharHeight = 9.0
            cell.VertJustify = VERT_CENTER
            if offset % 2 == 1:
                cell.CellBackColor = BAND
            cell.setString(str(value))
            if col == 1:
                cell.CharWeight = 150.0
                cell.CharColor = 0x1F6F3F if passed else 0xB00020
            cell.HoriJustify = HORI_LEFT

    for index, width in enumerate([5600, 3000, 3000, 5200]):
        summary.Columns.getByIndex(index).Width = width

    # Deploy- und Sicherheitsprüfung
    security_rows = [record for record in rows
                     if record.get("Engine") in ("Security", "Deploy")
                     or record.get("Area") in ("security", "deploy")]
    security_sheet = doc.Sheets.insertNewByName("Sicherheit", doc.Sheets.Count)
    security_sheet = doc.Sheets.getByName("Sicherheit")
    sheet_title(security_sheet, "Deploy- und Sicherheitsprüfung", meta["ods_subtitle"], 5)
    head_row(security_sheet, ["Bereich", "Kennung/Datei", "Prüfung", "Ergebnis", "Sekunden"], 3)
    for row_index, record in enumerate(security_rows, start=4):
        values = [record.get("Area", ""), record.get("File", ""), record.get("Test", ""),
                  record.get("Result", ""), record.get("Seconds", "")]
        for col_index, value in enumerate(values):
            cell = security_sheet.getCellByPosition(col_index, row_index)
            cell.CharFontName = "Liberation Sans"
            cell.CharHeight = 8.5
            cell.VertJustify = VERT_CENTER
            if row_index % 2 == 1:
                cell.CellBackColor = BAND
            if col_index == 4:
                try:
                    cell.setValue(float(value))
                    cell.NumberFormat = seconds
                except ValueError:
                    cell.setString(value)
                cell.HoriJustify = HORI_RIGHT
            else:
                cell.setString(str(value))
                cell.HoriJustify = HORI_CENTER if col_index in (0, 3) else HORI_LEFT
            if col_index == 3:
                cell.CharWeight = 150.0
                if str(value) == "ok" or str(value) == "bestanden":
                    cell.CharColor = 0x1F6F3F
                elif str(value) in ("fehlgeschlagen", "befund"):
                    cell.CharColor = 0xB00020
    for index, width in enumerate([2000, 2400, 8500, 2300, 1600]):
        security_sheet.Columns.getByIndex(index).Width = width
    add_autofilter(doc, security_sheet, "A4:E%d" % (4 + len(security_rows)), "Sicherheit")
    try:
        doc.getCurrentController().freezeAtPosition(0, 4)
    except Exception as exc:  # noqa: BLE001
        note("Fixierung Sicherheit nicht gesetzt (%s)" % exc)

    hints = doc.Sheets.insertNewByName("Hinweise", doc.Sheets.Count)
    hints = doc.Sheets.getByName("Hinweise")
    head = hints.getCellByPosition(0, 0)
    head.setString("Hinweise zur Messung")
    head.CharFontName = "Liberation Sans"
    head.CharHeight = 13.0
    head.CharWeight = 150.0
    head.CharColor = NAVY

    version_text = "\u2014"
    if meta.get("version"):
        version_text = "WinMaintenance %s" % meta["version"]
        if meta.get("git_commit"):
            version_text += ", Commit %s" % meta["git_commit"]
    command_text = " | ".join(meta.get("commands") or []) or "\u2014"
    notes = [
        ("Quelle", "%s und %s" % (meta.get("report_md") or "\u2014",
                                  meta.get("csv_name") or os.path.basename(csv_path))),
        ("Version", version_text),
        ("Modus", meta.get("mode") or "\u2014"),
        ("Methode", "Tools\\Invoke-TestBenchmark.ps1; Messwerte aus measure-performance, "
                    "Invoke-TestsParallel und Build-Deploy -Check."),
        ("Messung", "PowerShell 5.1 und PowerShell 7; Pester parallel mit 6 Runspaces je Engine; "
                    "PSScriptAnalyzer kalt und mit Datei-Cache."),
        ("Befehle", command_text),
        ("Streuung", "Gesamtzeiten schwanken lastabhängig um 10\u201315 %; Vorher-nachher-Vergleiche "
                     "sind komponenten- und dateiweise aussagekräftiger."),
        ("Dezimaltrennzeichen", "Die CSV nutzt den Punkt, damit sie kulturunabhängig bleibt."),
        ("Bericht", (meta.get("report_md") or "Performance") + " beziehungsweise .odt"),
    ]
    for index, (label, text) in enumerate(notes):
        cell = hints.getCellByPosition(0, 2 + index)
        cell.setString(label)
        cell.CharFontName = "Liberation Sans"
        cell.CharHeight = 9.0
        cell.CharWeight = 150.0
        cell.VertJustify = VERT_CENTER

        cell = hints.getCellByPosition(1, 2 + index)
        cell.setString(text)
        cell.CharFontName = "Liberation Sans"
        cell.CharHeight = 9.0
        cell.IsTextWrapped = True
        cell.VertJustify = VERT_CENTER
    hints.Columns.getByIndex(0).Width = 3400
    hints.Columns.getByIndex(1).Width = 12000

    doc.storeToURL(uno.systemPathToFileUrl(os.path.abspath(ods_path)),
                   (prop("FilterName", "calc8"), prop("Overwrite", True)))
    size = os.path.getsize(ods_path)
    close_doc(doc)
    print("ODS: %s (%d Bytes)" % (ods_path, size))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--md", default=os.path.join(BASE, "Performance_2026-11-17.md"))
    parser.add_argument("--csv", default=os.path.join(
        BASE, "Performance-2026-11-17", "Performance-Messung-2026-11-17.csv"))
    parser.add_argument("--odt", default=os.path.join(BASE, "Performance_2026-11-17.odt"))
    parser.add_argument("--ods", default=os.path.join(
        BASE, "Performance-2026-11-17_Messung.ods"))
    parser.add_argument("--summary", default="")
    args = parser.parse_args()

    for path in (args.md, args.csv):
        if not os.path.exists(path):
            sys.exit("Quelle nicht gefunden: %s" % path)

    meta = load_meta(args.summary)
    ctx = ensure_listener()
    try:
        build_odt(ctx, args.md, args.odt, meta)
        build_ods(ctx, args.csv, args.ods, meta)
    finally:
        try:
            ctx.ServiceManager.createInstanceWithContext(
                "com.sun.star.frame.Desktop", ctx).terminate()
        except Exception:  # noqa: BLE001
            pass
    return 0


if __name__ == "__main__":
    sys.exit(main())

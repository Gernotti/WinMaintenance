# -*- coding: utf-8 -*-
"""Erzeugt die LibreOffice-Fassungen der Messberichte im Ordner Reports.

Quelle sind die Markdown- und CSV-Dateien in Reports/; dieses Skript erzeugt
daraus ODT (Bericht) und ODS (Messdaten). Die Formatierung folgt der Vorgabe
aus AGENTS.md: Gestaltung ueber die UNO-API, eigenes LibreOffice-Profil unter
%TEMP%\\opencode, keine Nachformatierung von Hand.

Aufruf (Python von LibreOffice, nicht Conda):

    "C:\\Program Files\\LibreOffice\\program\\python.exe" Tools\\build-report.py

Das Skript startet den headless-Listener bei Bedarf selbst und beendet ihn
am Ende wieder. Die Hilfsfunktionen stammen aus dem Skill `libreoffice`.
"""
import csv
import os
import socket
import subprocess
import sys
import tempfile
import time

try:
    import uno  # noqa: F401
except ImportError:  # pragma: no cover - nur bei falschem Interpreter
    sys.exit("Bitte mit dem Python von LibreOffice starten: "
             r"C:\Program Files\LibreOffice\program\python.exe")

try:
    import lo
except ImportError:  # pragma: no cover - Umgebung des Skills
    skill_scripts = os.path.join(
        os.path.expanduser("~"), ".config", "opencode", "skills",
        "libreoffice", "scripts")
    if os.path.isdir(skill_scripts):
        sys.path.append(skill_scripts)
    try:
        import lo
    except ImportError:
        sys.exit("Modul 'lo' nicht gefunden. Erwartet unter %s." % skill_scripts)

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.join(os.path.dirname(SCRIPT_DIR), "Reports")
CSV_PATH = os.path.join(BASE, "Datentraegerbereinigung_Messung_2026-11-12.csv")
ODS_PATH = os.path.join(BASE, "Datentraegerbereinigung_Messung_2026-11-12.ods")
ODT_PATH = os.path.join(BASE, "Datentraegerbereinigung_2026-11-12.odt")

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


# ------------------------------------------------------------------ Listener

def ensure_listener():
    try:
        return lo.connect(tries=4)
    except Exception:  # noqa: BLE001 - kein Listener aktiv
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


def close_doc(doc):
    try:
        doc.close(True)
    except Exception:  # noqa: BLE001
        pass


# ------------------------------------------------------------- Writer-Helfer

def para(doc, text="", size=9.5, weight=100, color=0x000000, before=0, after=140,
         indent=0, hang=0, align=0):
    body = doc.Text
    cursor = body.createTextCursor()
    cursor.gotoEnd(False)
    cursor.CharFontName = "Liberation Sans"
    cursor.CharHeight = size
    cursor.CharWeight = weight
    cursor.CharColor = color
    cursor.ParaTopMargin = before
    cursor.ParaBottomMargin = after
    cursor.ParaAdjust = align
    cursor.ParaLeftMargin = indent
    cursor.ParaFirstLineIndent = hang
    if text:
        body.insertString(cursor, text, False)
    body.insertControlCharacter(cursor, PARAGRAPH_BREAK, False)


def heading(doc, text, size=13.0, before=260, after=110):
    para(doc, text, size=size, weight=150, color=lo.NAVY, before=before, after=after)


def bullet(doc, text):
    para(doc, "\u2022\u2002" + text, indent=420, hang=-320, after=70)


def numbered(doc, index, text):
    para(doc, "%d.\u2002%s" % (index, text), indent=420, hang=-320, after=70)


def add_table(doc, rows, weights, numeric=(), size=8.5):
    table = doc.createInstance("com.sun.star.text.TextTable")
    table.initialize(len(rows), len(rows[0]))
    table.HeaderRowCount = 1
    table.RepeatHeadline = True
    cursor = doc.Text.createTextCursor()
    cursor.gotoEnd(False)
    doc.Text.insertTextContent(cursor, table, False)
    lo.writer_columns(table, weights)

    for r, row in enumerate(rows):
        for c, value in enumerate(row):
            head = r == 0
            back = lo.NAVY if head else (lo.BAND if r % 2 == 0 else None)
            lo.paint_writer(
                table.getCellByPosition(c, r), value,
                size=size,
                weight=150 if head else 100,
                color=lo.WHITE if head else 0x000000,
                back=back,
                align=2 if (not head and c in numeric) else 0,
            )
    para(doc, "", after=0)


def build_odt(ctx):
    doc = lo.new_writer(ctx)
    lo.page_style(doc, landscape=False)
    doc.DocumentProperties.Title = "Datentraegerbereinigung: Analyse der 372 Sekunden"
    doc.DocumentProperties.Subject = "WinMaintenance, Wartungslauf 12.11.2026"
    doc.DocumentProperties.Author = "Dr. Michael G. Erfurth"

    para(doc, "Datenträgerbereinigung: Analyse der 372 Sekunden",
         size=19, weight=150, color=lo.NAVY, after=70)
    para(doc, "Stand 12.11.2026 · Quellen: WinMaintenance_2026-11-12.log, CBS.log, "
              "System-Ereignisprotokoll · Umfang: ein Wartungslauf (0.24.3) und sechs Messläufe",
         size=8.5, color=lo.MUTED, after=240)

    heading(doc, "Zusammenfassung")
    para(doc, "Die Datenträgerbereinigung dauerte im Wartungslauf vom 12.11.2026 372 Sekunden "
              "und war damit nach DISM der zweitgrößte Posten. Die Messung zeigt: Der Aufwand "
              "steckt fast vollständig im Handler Recycle Bin. Er braucht 391 Sekunden für "
              "1,4 GB, während alle übrigen 31 Handler zusammen etwa 63 Sekunden benötigen.")
    para(doc, "Derselbe Papierkorb lässt sich über die Shell-Schnittstelle in rund zwei Sekunden "
              "leeren. Der Handler arbeitet die Einträge einzeln über die Shell ab und erreicht "
              "dabei nur 3,6 MB/s.")

    heading(doc, "Befund aus dem Laufprotokoll")
    para(doc, "Das Tageslog enthält zum Schritt nur zwei Zeilen, weil cleanmgr.exe weder nach "
              "stdout schreibt noch Ereignisse protokolliert:")
    bullet(doc, "=== Datentraegerbereinigung | 2026-11-12 11:37:12 ===")
    bullet(doc, "=== Datentraegerbereinigung erledigt nach 00:06:10.1 | 2026-11-12 11:43:22 ===")
    para(doc, "Ersatzweise wurden die Spuren ausgewertet, die Windows selbst hinterlässt. Das "
              "CBS-Protokoll enthält 7.936 Zeilen im Zeitfenster, das System-Ereignisprotokoll 106.",
         before=90)

    heading(doc, "Rekonstruierte Timeline")
    add_table(doc, [
        ["Zeitfenster", "Dauer", "Beobachtung"],
        ["11:37:12–11:37:34", "22 s", "AppModel-State-Meldungen, zwölf RestartManager-Sitzungen, "
                                      "TrustedInstaller startet und stoppt, CBS-Sitzungen für "
                                      "Language Pack und DISM-Paketenumeration"],
        ["11:37:34–11:41:53", "259 s", "keine Spur in einem der beiden Protokolle"],
        ["11:41:53–11:42:57", "64 s", "erneut zwölf RestartManager-Sitzungen"],
        ["11:42:57–11:43:22", "25 s", "erneut AppModel-State-Meldungen, danach Ende"],
    ], weights=[1.35, 0.5, 3.6], numeric=(1,))
    para(doc, "Die CBS-gestützten Handler (Update Cleanup, Previous Installations, Language Pack, "
              "Windows ESD, Upgrade Discarded Files) verursachen zusammen nur etwa 17 Sekunden. "
              "Die verbreitete Vermutung, diese Handler seien die langen Posten, trifft hier "
              "nicht zu.", before=110)

    heading(doc, "Bisect-Messung")
    para(doc, "Gemessen wurde erhöht mit dem Testprofil StateFlags0002 und cleanmgr /sagerun:2, "
              "jeweils mit einem Watchdog von zehn Minuten. Die Produktionswerte StateFlags0001 "
              "blieben unverändert.")
    add_table(doc, [
        ["Gruppe", "Handler", "Dauer (s)", "Freigegeben (MB)"],
        ["G0 Leerlauf (kein Handler)", "0", "27,7", "−3,1"],
        ["G1 Content Indexer", "1", "4,1", "−1,7"],
        ["G2 Delivery Optimization u. a.", "6", "6,7", "−0,7"],
        ["G3 Temporary Files/Logs", "6", "5,7", "7,3"],
        ["G4 Recycle Bin/Caches", "4", "390,8", "1.401,5"],
        ["G5 CBS/DISM-Handler", "13", "19,0", "15,0"],
    ], weights=[2.6, 0.75, 0.95, 1.15], numeric=(1, 2, 3))
    para(doc, "Der erste Lauf (G0) enthält den Kaltstart von cleanmgr; alle folgenden Läufe "
              "brauchen zwischen vier und neunzehn Sekunden. Die negativen Werte entstehen, weil "
              "Windows während der Messung selbst Dateien anlegt.", before=110)

    heading(doc, "Isolationstest")
    para(doc, "Um den Papierkorb von den drei übrigen Handlern der Gruppe G4 zu trennen, wurde er "
              "allein gemessen – mit 200 MB in 100 Dateien.")
    add_table(doc, [
        ["Vorgang", "Datenmenge", "Dauer", "Rate"],
        ["Handler Recycle Bin allein", "200 MB", "30,7 s", "6,5 MB/s"],
        ["Clear-RecycleBin -Force", "200 MB", "0,28 s", "714,3 MB/s"],
        ["In den Papierkorb verschieben (Referenz)", "200 MB", "0,38 s", "526,3 MB/s"],
        ["Remove-Item -Recurse (Referenz)", "200 MB", "0,04 s", "5.000 MB/s"],
    ], weights=[2.7, 0.9, 0.75, 0.95], numeric=(1, 2, 3))
    para(doc, "Hochgerechnet auf die 1.411 MB aus dem Wartungslauf: rund 2 Sekunden über die Shell "
              "statt 391 Sekunden über den Handler. Beide Varianten leeren den Papierkorb "
              "vollständig.", before=110)

    heading(doc, "Bewertung")
    bullet(doc, "Eine reine Whitelist der Handler spart kaum Zeit. Alle Handler außer dem "
                "Papierkorb kosten zusammen etwa 63 Sekunden einschließlich Kaltstart.")
    bullet(doc, "Der Papierkorb ist der einzige Handler mit nennenswertem Nutzen: Er gibt 1,4 GB "
                "frei. Ihn abzuschalten wäre der falsche Schluss.")
    bullet(doc, "Der richtige Hebel ist, den Handler abzuwählen und den Papierkorb selbst zu "
                "leeren. Das spart rund sechs Minuten pro Lauf bei gleicher Freigabe.")
    bullet(doc, "Ein Nebenbefund bleibt offen: Im Wartungslauf hat der Handler den Papierkorb "
                "trotz aktivem Flag und Exit-Code 0 nicht geleert (59 Einträge, 1,4 GB blieben "
                "liegen). Im Messlauf räumte derselbe Handler korrekt ab.")

    heading(doc, "Empfehlung")
    for index, text in enumerate([
        "Recycle Bin aus der Handler-Liste in Invoke-DiskCleanup nehmen und den Papierkorb direkt "
        "leeren, am robustesten über SHEmptyRecycleBin mit NOCONFIRMATION, NOPROGRESSUI und NOSOUND.",
        "Die freigegebenen Megabyte ins Tageslog schreiben; der Handler liefert diese Angabe nicht.",
        "Die übrigen Handler unverändert über cleanmgr laufen lassen.",
        "Optional die Handler-Liste über die JSON-Konfiguration steuerbar machen "
        "(diskCleanupHandlers), damit Ausnahmen ohne Codeänderung möglich sind.",
    ], start=1):
        numbered(doc, index, text)

    heading(doc, "Methode und Grenzen")
    para(doc, "Sechs Messläufe mit je einem Watchdog von zehn Minuten, Exit-Code in allen Fällen 0. "
              "Der Messrechner war während der Läufe nicht anderweitig beschäftigt; einzelne Läufe "
              "streuen um wenige Sekunden. Die Messung fand um 14:33 Uhr statt, also rund drei "
              "Stunden nach dem Wartungslauf; der Papierkorbinhalt hatte sich in der Zwischenzeit "
              "durch eine Nutzeraktion verändert.")

    size = lo.store(doc, ODT_PATH, "writer8")
    close_doc(doc)
    print("ODT: %s (%d Bytes)" % (ODT_PATH, size))


# --------------------------------------------------------------- Calc-Helfer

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
        cell.CharHeight = 9.5
        cell.CharWeight = 150.0
        cell.CharColor = lo.WHITE
        cell.CellBackColor = lo.NAVY
        cell.HoriJustify = HORI_LEFT if index == 0 else HORI_CENTER
        cell.VertJustify = VERT_CENTER


def fill_rows(sheet, rows, formats, first_row=3):
    for offset, row in enumerate(rows):
        for col, value in enumerate(row):
            cell = sheet.getCellByPosition(col, first_row - 1 + offset)
            cell.CharFontName = "Liberation Sans"
            cell.CharHeight = 9.5
            cell.VertJustify = VERT_CENTER
            if offset % 2 == 1:
                cell.CellBackColor = lo.BAND
            if col == 0:
                cell.setString(str(value))
                cell.HoriJustify = HORI_LEFT
            else:
                cell.setValue(float(value))
                cell.HoriJustify = HORI_RIGHT
                cell.NumberFormat = formats[col]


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
    doc.DocumentProperties.Title = "Datentraegerbereinigung: Messergebnisse 12.11.2026"
    doc.DocumentProperties.Subject = "WinMaintenance, Bisect-Messung der VolumeCaches-Handler"
    doc.DocumentProperties.Author = "Dr. Michael G. Erfurth"

    dec = cell_format(doc, "0,0")
    dec2 = cell_format(doc, "0,00")
    dec_group = cell_format(doc, "#.##0,0")
    whole = cell_format(doc, "0")

    sheet = doc.Sheets.getByIndex(0)
    sheet.Name = "Bisect"
    sheet_title(sheet, "Datenträgerbereinigung: Bisect-Messung",
                "12.11.2026 · erhöht · Testprofil StateFlags0002 · cleanmgr /sagerun:2 · sechs Läufe",
                4)
    sheet_head_row(sheet, ["Gruppe", "Handler", "Dauer (s)", "Freigegeben (MB)"])
    rows = [[r["Gruppe"], r["Handler"], r["Dauer_s"], r["Freigegeben_MB"]] for r in data]
    fill_rows(sheet, rows, {1: whole, 2: dec, 3: dec_group}, first_row=4)
    for index, width in enumerate([7400, 2300, 2400, 3400]):
        sheet.Columns.getByIndex(index).Width = width
    add_autofilter(doc, sheet, "A3:D%d" % (2 + len(rows)), "Messung")
    try:
        doc.getCurrentController().freezeAtPosition(0, 3)
    except Exception as exc:  # noqa: BLE001
        note("Fixierung nicht gesetzt (%s)" % exc)

    sheet2 = doc.Sheets.insertNewByName("Isolationstest", doc.Sheets.Count)
    sheet2 = doc.Sheets.getByName("Isolationstest")
    sheet_title(sheet2, "Isolationstest: Recycle-Bin-Handler gegen Shell",
                "12.11.2026 · je 200 MB in 100 Dateien · erhöhte Sitzung", 4)
    sheet_head_row(sheet2, ["Vorgang", "Datenmenge (MB)", "Dauer (s)", "Rate (MB/s)"])
    fill_rows(sheet2, [
        ["Handler Recycle Bin allein", 200, 30.7, 6.5],
        ["Clear-RecycleBin -Force", 200, 0.28, 714.3],
        ["In den Papierkorb verschieben (Referenz)", 200, 0.38, 526.3],
        ["Remove-Item -Recurse (Referenz)", 200, 0.04, 5000.0],
    ], {1: whole, 2: dec2, 3: dec_group}, first_row=4)
    for index, width in enumerate([8400, 3000, 2400, 2600]):
        sheet2.Columns.getByIndex(index).Width = width

    sheet3 = doc.Sheets.insertNewByName("Hinweise", doc.Sheets.Count)
    sheet3 = doc.Sheets.getByName("Hinweise")
    head = sheet3.getCellByPosition(0, 0)
    head.setString("Hinweise zur Messung")
    head.CharFontName = "Liberation Sans"
    head.CharHeight = 14.0
    head.CharWeight = 150.0
    head.CharColor = lo.NAVY

    notes = [
        ("Quelle", "WinMaintenance_2026-11-12.log, C:\\Windows\\Logs\\CBS\\CBS.log, "
                   "System-Ereignisprotokoll (Fenster 11:37–11:44)."),
        ("Methode", "Sechs Läufe mit cleanmgr /sagerun:2, je ein Handler-Set über "
                    "StateFlags0002 aktiviert, Watchdog zehn Minuten, Exit-Code stets 0."),
        ("Produktion", "StateFlags0001 blieb während der gesamten Messung unverändert; "
                       "StateFlags0002 wurde nach dem Lauf wieder entfernt."),
        ("Kaltstart", "Der Lauf G0 war der erste und enthält den Start von cleanmgr; "
                      "die Folgeläufe brauchen vier bis neunzehn Sekunden."),
        ("Negative Werte", "Windows legt während der Messung selbst Dateien an, daher können "
                           "die freigegebenen Megabyte leicht negativ ausfallen."),
        ("Papierkorb", "Im Wartungslauf blieb der Papierkorb trotz aktivem Handler gefüllt "
                       "(59 Einträge, 1,4 GB). Im Messlauf räumte derselbe Handler korrekt ab."),
        ("Bericht", "Datentraegerbereinigung_2026-11-12.md beziehungsweise .odt"),
    ]
    for index, (label, text) in enumerate(notes):
        label_cell = sheet3.getCellByPosition(0, 2 + index)
        label_cell.setString(label)
        label_cell.CharFontName = "Liberation Sans"
        label_cell.CharHeight = 9.5
        label_cell.CharWeight = 150.0
        label_cell.VertJustify = VERT_CENTER

        text_cell = sheet3.getCellByPosition(1, 2 + index)
        text_cell.setString(text)
        text_cell.CharFontName = "Liberation Sans"
        text_cell.CharHeight = 9.5
        text_cell.IsTextWrapped = True
        text_cell.VertJustify = VERT_CENTER
    sheet3.Columns.getByIndex(0).Width = 3000
    sheet3.Columns.getByIndex(1).Width = 12000

    size = lo.store(doc, ODS_PATH, "calc8")
    close_doc(doc)
    print("ODS: %s (%d Bytes)" % (ODS_PATH, size))


def main():
    if not os.path.isdir(BASE):
        sys.exit("Ordner Reports/ nicht gefunden: %s" % BASE)
    ctx = ensure_listener()
    try:
        build_odt(ctx)
        build_ods(ctx)
    finally:
        try:
            lo.desktop(ctx).terminate()
        except Exception:  # noqa: BLE001
            pass
    return 0


if __name__ == "__main__":
    sys.exit(main())

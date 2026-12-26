#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""ConPTY-Recorder fuer WinMaintenance.

Startet einen Kindprozess in einer Pseudo-Konsole (ConPTY via pywinpty),
leitet Ausgabe und Tastatur durch und schreibt zwei Protokolle:

Zwingende Abhaengigkeit ist das Python-Paket pywinpty (ConPTY); fehlt es,
bricht der Recorder mit Installationshinweis ab. Start-RecordedRun.ps1
wechselt in dem Fall auf den Plain-Modus.

  WinMaintenance-ConPTY_<Zeitstempel>.log          Zeitstempel je Ausgabeblock
  WinMaintenance-ConPTY-RawANSI_<Zeitstempel>.log  exakter Ausgabestrom (ANSI)

Ablage ist standardmaessig das Benutzerprofil, also neben dem Tageslog des
Laufs. Der Zeitstempel folgt dem Tageslog (Jahr-Monat-Tag_Stunde-Minute); ist
der Name in derselben Minute belegt, werden Sekunden und bei Bedarf ein
Zaehler ergaenzt. Beide Dateien eines Laufs tragen denselben Stempel.

Der Recorder ist fuer echte TUI-Laeufe gedacht: Die Konsole bleibt bedienbar,
die TUI wird weitergereicht. Zeitstempel beziehen sich auf den Zeitpunkt, an
dem ein Ausgabeblock beim Recorder ankommt; sub-Sekunden-Abweichungen sind
moeglich und fuer den Vergleich mit dem Tageslog unkritisch.

Mit --cols und --rows startet die Pseudo-Konsole in einer expliziten Groesse
(Spalten x Zeilen). Diese Startgroesse bleibt aktiv, bis sich die Groesse des
sichtbaren Fensters tatsaechlich aendert; danach folgt der Recorder wieder dem
Fenster. Ohne Angabe startet die Pseudo-Konsole in der aktuellen Fenstergroesse
(Rueckfall 120 Spalten x 30 Zeilen).

Die Timeline enthaelt nur die normalen Konsolenmeldungen; reine
TUI-Fortschrittsframes (Cursor speichern/wiederherstellen bzw. Vollbild mit
ausgeblendetem Cursor) werden ausgeblendet. Die RawANSI-Datei enthaelt
weiterhin den vollstaendigen, exakten Ausgabestrom inklusive aller Frames.
"""

from __future__ import annotations

import argparse
import ctypes
import datetime as _dt
import os
import re
import shutil
import sys
import threading
import time

try:
    import msvcrt
except ImportError:  # pragma: no cover - Windows only
    msvcrt = None

try:
    from winpty import PtyProcess
except ImportError as exc:  # pragma: no cover - dependency check
    raise SystemExit(
        "pywinpty fehlt. Bitte im OpenCode-Environment installieren: "
        "conda install -n OpenCode -c conda-forge pywinpty -y"
    ) from exc


ANSI_RE = re.compile(
    r"\x1b\[[0-?]*[ -/]*[@-~]"          # CSI
    r"|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)"  # OSC (nicht gierig ueber mehrere Titel)
    r"|\x1b[@-_]"                       # einfache ESC-Sequenzen
)

# Anfragen, die ein echtes Terminal beantworten muss. Ohne Antwort wartet
# PowerShell/ConPTY teils sekundenlang und wiederholt die Anfrage.
QUERY_RE = re.compile(r"\x1b\[6n|\x1b\[5n|\x1b\[>c|\x1b\[c")
QUERY_RESPONSES = {
    "\x1b[6n": "\x1b[1;1R",      # Cursor Position Report
    "\x1b[5n": "\x1b[0n",        # Device Status Report
    "\x1b[>c": "\x1b[>0;1;0c",   # Secondary Device Attributes
    "\x1b[c": "\x1b[?1;2c",      # Primary Device Attributes
}

# Windows-Scantasten -> VT-Sequenzen fuer die ConPTY-Eingabe.
SPECIAL_KEYS = {
    0x48: "\x1b[A",  # Up
    0x50: "\x1b[B",  # Down
    0x4D: "\x1b[C",  # Right
    0x4B: "\x1b[D",  # Left
    0x47: "\x1b[H",  # Home
    0x4F: "\x1b[F",  # End
    0x49: "\x1b[5~",  # Page Up
    0x51: "\x1b[6~",  # Page Down
    0x52: "\x1b[2~",  # Insert
    0x53: "\x1b[3~",  # Delete
    0x3B: "\x1bOP",  # F1
    0x3C: "\x1bOQ",  # F2
    0x3D: "\x1bOR",  # F3
    0x3E: "\x1bOS",  # F4
    0x3F: "\x1b[15~",  # F5
    0x40: "\x1b[17~",  # F6
    0x41: "\x1b[18~",  # F7
    0x42: "\x1b[19~",  # F8
    0x43: "\x1b[20~",  # F9
    0x44: "\x1b[21~",  # F10
    0x85: "\x1b[23~",  # F11
    0x86: "\x1b[24~",  # F12
    0x73: "\x1b[1;2D",  # Ctrl+Left
    0x74: "\x1b[1;2C",  # Ctrl+Right
    0x8D: "\x1b[1;2A",  # Ctrl+Up
    0x91: "\x1b[1;2B",  # Ctrl+Down
}


def _set_console_mode(handle, mode):
    try:
        return bool(ctypes.windll.kernel32.SetConsoleMode(handle, mode))
    except Exception:
        return False


def _get_console_mode(handle):
    mode = ctypes.c_uint32()
    try:
        if ctypes.windll.kernel32.GetConsoleMode(handle, ctypes.byref(mode)):
            return int(mode.value)
    except Exception:
        pass
    return None


class ConsoleMode:
    """Aktiviert VT-Ausgabe und liest Ctrl+C als Taste statt als Signal."""

    def __init__(self):
        self.kernel32 = ctypes.windll.kernel32
        self.stdout_handle = self.kernel32.GetStdHandle(-11)
        self.stdin_handle = self.kernel32.GetStdHandle(-10)
        self.old_stdout = _get_console_mode(self.stdout_handle)
        self.old_stdin = _get_console_mode(self.stdin_handle)

    def __enter__(self):
        if self.old_stdout is not None:
            _set_console_mode(self.stdout_handle, self.old_stdout | 0x0004)
        if self.old_stdin is not None:
            _set_console_mode(self.stdin_handle, self.old_stdin & ~0x0001)
        return self

    def __exit__(self, exc_type, exc, tb):
        if self.old_stdout is not None:
            _set_console_mode(self.stdout_handle, self.old_stdout)
        if self.old_stdin is not None:
            _set_console_mode(self.stdin_handle, self.old_stdin)
        return False


def clean_for_timeline(text: str) -> str:
    text = ANSI_RE.sub("", text)
    text = text.replace("\r", "")
    text = "".join(ch for ch in text if ch in "\n\t" or ord(ch) >= 32)
    return text


class TimelineFilter:
    """Filtert TUI-Fortschrittsframes fuer die Timeline aus dem Ausgabestrom.

    Die TUI zeichnet ihre Fortschrittsbereiche per Cursor-Speichern/-Wieder-
    herstellen (ESC 7 ... ESC 8) oder als Vollbild mit ausgeblendetem Cursor
    (CSI ?25l ... ?25h). Diese Rahmen enthalten nur Neuzeichnungen des bereits
    sichtbaren Bildschirms und wuerden die Timeline mit aneinandergeklebten
    alten Bildschirmzeilen fluten. Der Filter verwirft solche Rahmen und
    entfernt uebrige ANSI-Sequenzen; normaler Text (Meldungen, Zusammenfassung)
    bleibt vollstaendig erhalten. RawANSI wird davon nicht beruehrt.

    Der Zustand bleibt ueber Ausgabeblocks erhalten, damit auch ueber
    Blockgrenzen geteilte Sequenzen korrekt erkannt werden.
    """

    def __init__(self):
        self._saved_cursor_depth = 0
        self._cursor_hidden = False
        self._pending = ""
        self._held_spaces = ""
        self._line_has_text = False

    @property
    def suppressed(self) -> bool:
        return self._saved_cursor_depth > 0 or self._cursor_hidden

    def feed(self, text: str) -> str:
        data = self._held_spaces + self._pending + text
        self._pending = ""
        self._held_spaces = ""
        out = []
        i = 0
        length = len(data)
        while i < length:
            ch = data[i]
            if ch == "\x1b":
                if i + 1 >= length:
                    self._pending = data[i:]
                    break
                nxt = data[i + 1]
                if nxt == "7":
                    self._saved_cursor_depth += 1
                    i += 2
                    continue
                if nxt == "8":
                    if self._saved_cursor_depth > 0:
                        self._saved_cursor_depth -= 1
                    i += 2
                    continue
                if nxt == "[":
                    j = i + 2
                    while j < length and ("0" <= data[j] <= "?" or " " <= data[j] <= "/"):
                        j += 1
                    if j >= length:
                        self._pending = data[i:]
                        break
                    sequence = data[i:j + 1]
                    if sequence == "\x1b[?25l":
                        self._cursor_hidden = True
                    elif sequence == "\x1b[?25h":
                        self._cursor_hidden = False
                    elif sequence[-1] in ("H", "f"):
                        # Die Fortschrittsanzeige (PowerShell 7) loescht ihre
                        # Zeile mit Leerzeichen und positioniert den Cursor
                        # danach per ESC[<Zeile>;1H neu. Reine Leerzeichen
                        # dieser Loeschzeile nicht in die Timeline uebernehmen.
                        if not self._line_has_text:
                            k = len(out) - 1
                            while k >= 0 and out[k] == " ":
                                k -= 1
                            del out[k + 1:]
                    i = j + 1
                    continue
                if nxt == "]":
                    j = i + 2
                    end = -1
                    while j < length:
                        if data[j] == "\x07":
                            end = j + 1
                            break
                        if data[j] == "\x1b" and j + 1 < length and data[j + 1] == "\\":
                            end = j + 2
                            break
                        if data[j] == "\x1b" and j + 1 >= length:
                            break
                        j += 1
                    if end < 0:
                        self._pending = data[i:]
                        break
                    i = end
                    continue
                if " " <= nxt <= "/":
                    j = i + 2
                    while j < length and " " <= data[j] <= "/":
                        j += 1
                    if j >= length:
                        self._pending = data[i:]
                        break
                    i = j + 1
                    continue
                # Einfache Zweizeichen-Escape-Sequenz.
                i += 2
                continue
            if not self.suppressed:
                out.append(ch)
                if ch == "\n":
                    self._line_has_text = False
                elif ch not in (" ", "\r"):
                    self._line_has_text = True
            i += 1
        # Leerzeichen am Blockende zurueckhalten: Erst der naechste Block
        # entscheidet, ob sie Inhalt sind oder eine Loeschzeile vor einer
        # Cursorpositionierung (die dann verworfen wird).
        k = len(out)
        while k > 0 and out[k - 1] == " ":
            k -= 1
        if k < len(out):
            self._held_spaces = "".join(out[k:])
            del out[k:]
        return "".join(out)


def write_timeline_line(handle, timestamp: str, line: str):
    handle.write(f"[{timestamp}] {line}\n")
    handle.flush()


def _enable_utf8_console():
    """Setzt die Ausgabekonsole auf UTF-8, ohne die Tastatureingabe zu aendern."""
    try:
        ctypes.windll.kernel32.SetConsoleOutputCP(65001)
    except Exception:
        pass
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass


def _recording_paths(log_dir: str):
    """Ermittelt einen freien Namen und beide Protokolldateien.

    Der Stempel folgt dem Tageslog: Minutenaufloesung, bei belegtem Namen
    Sekunden, danach ein Zaehler. Beide Dateien eines Laufs bleiben gepaart.
    """
    now = _dt.datetime.now()
    for index in range(1000):
        if index == 0:
            stamp = now.strftime("%Y-%m-%d_%H-%M")
        elif index == 1:
            stamp = now.strftime("%Y-%m-%d_%H-%M-%S")
        else:
            stamp = now.strftime("%Y-%m-%d_%H-%M-%S") + f"_{index}"

        timeline_path = os.path.join(log_dir, f"WinMaintenance-ConPTY_{stamp}.log")
        raw_path = os.path.join(log_dir, f"WinMaintenance-ConPTY-RawANSI_{stamp}.log")
        if not os.path.exists(timeline_path) and not os.path.exists(raw_path):
            return stamp, timeline_path, raw_path

    raise RuntimeError(f"Fuer '{log_dir}' wurde kein freier Aufzeichnungsname gefunden.")


def main() -> int:
    _enable_utf8_console()
    parser = argparse.ArgumentParser(
        description="Startet ein Kommando in ConPTY und protokolliert die Ausgabe."
    )
    parser.add_argument("--log-dir", default=os.path.expanduser("~"),
                        help="Zielordner fuer die Protokolle (Standard: Benutzerprofil)")
    parser.add_argument("--cwd", default=os.getcwd(), help="Arbeitsverzeichnis des Kindprozesses")
    parser.add_argument("--no-input", action="store_true", help="Tastatureingabe nicht weiterleiten (nur Ausgabe testen)")
    parser.add_argument("--cols", type=int, help="Startbreite in Spalten (nur gemeinsam mit --rows, 40-500)")
    parser.add_argument("--rows", type=int, help="Startzeilen (nur gemeinsam mit --cols, 10-200)")
    parser.add_argument("command", nargs=argparse.REMAINDER, help="Kommando nach '--'")
    args = parser.parse_args()

    command = list(args.command)
    if command and command[0] == "--":
        command = command[1:]
    if not command:
        parser.error("Kein Kommando angegeben. Beispiel: -- pwsh -NoProfile -File script.ps1")

    if (args.cols is None) != (args.rows is None):
        parser.error("--cols und --rows bitte nur gemeinsam angeben.")
    if args.cols is not None:
        if args.cols < 40 or args.cols > 500:
            parser.error("--cols muss zwischen 40 und 500 liegen.")
        if args.rows < 10 or args.rows > 200:
            parser.error("--rows muss zwischen 10 und 200 liegen.")

    log_dir = os.path.abspath(os.path.expanduser(args.log_dir))
    os.makedirs(log_dir, exist_ok=True)
    stamp, timeline_path, raw_path = _recording_paths(log_dir)

    try:
        window_size = shutil.get_terminal_size(fallback=(120, 30))
        window_rows, window_cols = window_size.lines, window_size.columns
    except Exception:
        window_rows, window_cols = 30, 120

    explicit_size = args.cols is not None
    if explicit_size:
        rows, cols = args.rows, args.cols
    else:
        rows, cols = window_rows, window_cols

    print("ConPTY-Recorder")
    print(f"Stempel: {stamp}")
    print(f"Kommando: {' '.join(command)}")
    print(f"Arbeitsverzeichnis: {args.cwd}")
    if explicit_size:
        print(f"Startgroesse: {cols} Spalten x {rows} Zeilen (explizit, Fenster {window_cols}x{window_rows})")
    else:
        print(f"Startgroesse: {cols} Spalten x {rows} Zeilen (Fenster)")
    print(f"Timeline: {timeline_path}")
    print(f"Rohausgabe: {raw_path}")
    sys.stdout.flush()

    done = threading.Event()
    pty = None
    reader = None
    raw = None
    timeline = None
    timeline_filter = TimelineFilter()

    try:
        raw = open(raw_path, "w", encoding="utf-8", errors="replace", newline="")
        timeline = open(timeline_path, "w", encoding="utf-8", errors="replace", newline="\n")
        timeline.write(f"=== ConPTY-Start: {_dt.datetime.now().isoformat()} ===\n")
        timeline.write(f"=== Kommando: {' '.join(command)} ===\n")
        timeline.write(
            f"=== Groesse: {cols}x{rows} Spalten x Zeilen "
            f"(Start: {'explizit' if explicit_size else 'Fenster'}, Fenster: {window_cols}x{window_rows}) ===\n"
        )
        timeline.write("=== Timeline: TUI-Fortschrittsframes ausgeblendet (vollstaendige Rohausgabe in RawANSI) ===\n")
        timeline.flush()

        pty = PtyProcess.spawn(command, cwd=os.path.abspath(args.cwd), dimensions=(rows, cols))
        write_lock = threading.Lock()
        timeline_lock = threading.Lock()

        def send_input(data):
            if not data:
                return
            try:
                with write_lock:
                    pty.write(data)
            except Exception:
                pass

        def read_output():
            try:
                while True:
                    try:
                        data = pty.read(4096)
                    except EOFError:
                        break
                    except OSError:
                        break
                    if not data:
                        if not pty.isalive():
                            break
                        time.sleep(0.01)
                        continue
                    if isinstance(data, bytes):
                        text = data.decode("utf-8", errors="replace")
                    else:
                        text = data

                    # Terminalanfragen selbst beantworten und nicht an das
                    # echte Terminal weiterreichen; sonst warten Kind und
                    # Konsole auf Antworten, die nie oder doppelt kommen.
                    responses = []
                    for match in QUERY_RE.finditer(text):
                        response = QUERY_RESPONSES.get(match.group(0))
                        if response:
                            responses.append(response)
                    if responses:
                        send_input("".join(responses))
                    display_text = QUERY_RE.sub("", text)

                    now = _dt.datetime.now().strftime("%Y-%m-%d %H:%M:%S.%f")[:-3]
                    sys.stdout.write(display_text)
                    sys.stdout.flush()
                    raw.write(text)
                    raw.flush()

                    cleaned = clean_for_timeline(timeline_filter.feed(text))
                    if cleaned:
                        with timeline_lock:
                            for line in cleaned.split("\n"):
                                line = line.rstrip("\t")
                                if line.strip():
                                    write_timeline_line(timeline, now, line)
            finally:
                done.set()

        reader = threading.Thread(target=read_output, name="conpty-reader", daemon=True)
        reader.start()

        # Basis ist die beim Start sichtbare Fenstergroesse. Eine explizite
        # Startgroesse bleibt aktiv, bis sich das Fenster tatsaechlich aendert;
        # erst dann wird die Pseudo-Konsole auf die neue Fenstergroesse gesetzt.
        # Achtung: shutil.get_terminal_size erwartet den Rueckfall als
        # (Spalten, Zeilen), Vergleiche laufen dagegen als (Zeilen, Spalten).
        last_window_rows = window_rows
        last_window_cols = window_cols
        last_applied_size = (rows, cols)
        with ConsoleMode():
            while not done.is_set() and pty.isalive():
                if not args.no_input and msvcrt is not None:
                    try:
                        while msvcrt.kbhit():
                            ch = msvcrt.getwch()
                            if ch in ("\x00", "\xe0"):
                                # Nach dem Extended-Key-Praefix folgt der
                                # Scancode unmittelbar. Nicht auf kbhit()
                                # warten: Eine zu fruehe Pruefung hat den
                                # Scancode als normales Zeichen weitergereicht
                                # (Pfeil hoch wurde zu 'H', Lauf 13.12.2026).
                                ch2 = msvcrt.getwch()
                                code = ord(ch2)
                                seq = SPECIAL_KEYS.get(code)
                                if seq:
                                    pty.write(seq)
                                continue
                            if ch == "\x03":
                                pty.write("\x03")
                            elif ch == "\r":
                                pty.write("\r")
                            elif ch == "\x08":
                                pty.write("\x7f")
                            else:
                                pty.write(ch)
                    except Exception:
                        pass

                try:
                    size = shutil.get_terminal_size(fallback=(last_window_cols, last_window_rows))
                    current_rows, current_cols = size.lines, size.columns
                    if (current_rows, current_cols) != (last_window_rows, last_window_cols):
                        last_window_rows, last_window_cols = current_rows, current_cols
                        if (last_window_rows, last_window_cols) != last_applied_size:
                            pty.setwinsize(last_window_rows, last_window_cols)
                            last_applied_size = (last_window_rows, last_window_cols)
                            now_text = _dt.datetime.now().isoformat()
                            with timeline_lock:
                                timeline.write(
                                    f"=== Groesse geaendert: {last_window_cols}x{last_window_rows} Spalten x Zeilen "
                                    f"({now_text}) ===\n"
                                )
                                timeline.flush()
                except Exception:
                    pass
                time.sleep(0.01)

        if reader is not None:
            reader.join(timeout=2.0)
        exit_code = getattr(pty, "exitstatus", None)
        if exit_code is None:
            exit_code = 0 if not pty.isalive() else -1
        now = _dt.datetime.now().isoformat()
        with timeline_lock:
            timeline.write(f"=== ConPTY-Ende: {now}, ExitCode={exit_code} ===\n")
            timeline.flush()
        print()
        print(f"=== ConPTY-Ende: {now}, ExitCode={exit_code} ===")
        print(f"Timeline: {timeline_path}")
        print(f"Rohausgabe: {raw_path}")
        return 0 if exit_code == 0 else int(exit_code)
    finally:
        done.set()
        try:
            if reader is not None:
                reader.join(timeout=1.0)
        except Exception:
            pass
        try:
            if timeline is not None:
                timeline.close()
        except Exception:
            pass
        try:
            if raw is not None:
                raw.close()
        except Exception:
            pass
        try:
            if pty is not None:
                pty.close(force=True)
        except Exception:
            pass


if __name__ == "__main__":
    raise SystemExit(main())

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
    r"\x1b\[[0-?]*[ -/]*[@-~]"      # CSI
    r"|\x1b\][^\x07]*(?:\x07|\x1b\\)"  # OSC
    r"|\x1b[@-_]"                   # einfache ESC-Sequenzen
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
    parser.add_argument("command", nargs=argparse.REMAINDER, help="Kommando nach '--'")
    args = parser.parse_args()

    command = list(args.command)
    if command and command[0] == "--":
        command = command[1:]
    if not command:
        parser.error("Kein Kommando angegeben. Beispiel: -- pwsh -NoProfile -File script.ps1")

    log_dir = os.path.abspath(os.path.expanduser(args.log_dir))
    os.makedirs(log_dir, exist_ok=True)
    stamp, timeline_path, raw_path = _recording_paths(log_dir)

    try:
        size = shutil.get_terminal_size(fallback=(120, 30))
        rows, cols = size.lines, size.columns
    except Exception:
        rows, cols = 30, 120

    print("ConPTY-Recorder")
    print(f"Stempel: {stamp}")
    print(f"Kommando: {' '.join(command)}")
    print(f"Arbeitsverzeichnis: {args.cwd}")
    print(f"Timeline: {timeline_path}")
    print(f"Rohausgabe: {raw_path}")
    sys.stdout.flush()

    done = threading.Event()
    pty = None
    reader = None
    raw = None
    timeline = None

    try:
        raw = open(raw_path, "w", encoding="utf-8", errors="replace", newline="")
        timeline = open(timeline_path, "w", encoding="utf-8", errors="replace", newline="\n")
        timeline.write(f"=== ConPTY-Start: {_dt.datetime.now().isoformat()} ===\n")
        timeline.write(f"=== Kommando: {' '.join(command)} ===\n")
        timeline.flush()

        pty = PtyProcess.spawn(command, cwd=os.path.abspath(args.cwd), dimensions=(rows, cols))
        write_lock = threading.Lock()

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

                    cleaned = clean_for_timeline(text)
                    if cleaned:
                        for line in cleaned.split("\n"):
                            line = line.rstrip("\t")
                            if line:
                                write_timeline_line(timeline, now, line)
            finally:
                done.set()

        reader = threading.Thread(target=read_output, name="conpty-reader", daemon=True)
        reader.start()

        last_size = (rows, cols)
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
                    size = shutil.get_terminal_size(fallback=last_size)
                    if (size.lines, size.columns) != last_size:
                        last_size = (size.lines, size.columns)
                        pty.setwinsize(last_size[0], last_size[1])
                except Exception:
                    pass
                time.sleep(0.01)

        if reader is not None:
            reader.join(timeout=2.0)
        exit_code = getattr(pty, "exitstatus", None)
        if exit_code is None:
            exit_code = 0 if not pty.isalive() else -1
        now = _dt.datetime.now().isoformat()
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

# WinMaintenance

PowerShell-Werkzeuge zur automatisierten Windows-Wartung: Systemdateireparatur
(SFC/DISM), Datenträgerbereinigung, Defragmentierung, Paket-Updates
(Chocolatey, winget, Windows Update), Defender-Scan und EventLog-Logging.

## Struktur

```
.
├── WinMaintenance/            Modul
│   ├── WinMaintenance.psd1    Manifest (Version, Exporte)
│   ├── WinMaintenance.psm1    Root-Modul (lädt Public/ und Private/)
│   ├── Public/                exportierte Funktionen (eine Datei pro Funktion)
│   └── Private/               interne Hilfsfunktionen
├── Scripts/                   eigenständige Skripte
│   ├── CleanupFullWin.ps1     Vollwartung (10 Schritte, EventLog, Exit-Codes)
│   └── RepairWin.ps1          SFC -> DISM -> SFC mit Logs
├── Tests/                     Pester-Tests
├── AGENTS.md                  Arbeitsanweisungen für KI-Agenten (OpenCode)
├── opencode.json              OpenCode-Projektkonfiguration
└── PSScriptAnalyzerSettings.psd1
```

## Voraussetzungen

- Windows 10/11, Windows PowerShell 5.1 oder PowerShell 7+
- Für die Skripte: erhöhte PowerShell (Administrator)
- Optional: `PSWindowsUpdate` (für `Get-WindowsUpdate`), Chocolatey, winget

## Verwendung

```powershell
# Modul laden
Import-Module .\WinMaintenance\WinMaintenance.psd1

# Nur Systemdateireparatur (als Administrator)
.\Scripts\RepairWin.ps1

# Vollwartung (als Administrator)
.\Scripts\CleanupFullWin.ps1
```

Logs werden unter `%SystemDrive%\RepairLogs` abgelegt; die Vollwartung
schreibt zusätzlich ins Windows-EventLog (Quelle `FullMaintenanceScript`).

### Exit-Codes von `CleanupFullWin.ps1`

| Code | Schritt                          |
|-----:|----------------------------------|
| 0    | Erfolg                           |
| 1    | SFC (erste Runde)                |
| 2    | DISM RestoreHealth               |
| 3    | SFC (zweite Runde)               |
| 4    | Datenträgerbereinigung           |
| 5    | Defragmentierung                 |
| 6    | Chocolatey Upgrade               |
| 7    | Conda Update                     |
| 8    | Defender Update + Schnellscan    |
| 9    | Windows Update                   |
| 10   | Microsoft Store Updates (winget) |

## Entwicklung

```powershell
# Falls die Execution Policy AllSigned/Restricted ist, nur für diese Sitzung freischalten:
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force

# Tests (Pester 3.4 ist vorinstalliert)
Invoke-Pester -Path .\Tests

# Statische Analyse (einmalig: Install-Module PSScriptAnalyzer -Scope CurrentUser)
Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1
```

Neue Funktionen kommen als eigene Datei nach `WinMaintenance\Public\<Verb-Noun>.ps1`
und werden in `FunctionsToExport` im Manifest eingetragen.

**Encoding:** Alle `*.ps1`/`*.psm1`/`*.psd1` als UTF-8 **mit BOM** speichern. Windows
PowerShell 5.1 interpretiert BOM-lose UTF-8-Dateien als ANSI; Sonderzeichen wie `→`
führen dann zu Parse-Fehlern.

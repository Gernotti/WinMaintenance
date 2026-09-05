# ============================================
#  Repair-Windows.ps1
#  Führt SFC + DISM in korrekter Reihenfolge aus
#  Erstellt Logs und zeigt Statusübersicht
# ============================================


<# Reparatur von Windows‑Systemdateien (SFC + DISM)
01
Eingabeaufforderung als Administrator öffnen
Alle Reparaturbefehle benötigen erhöhte Rechte.

Drücke Win → tippe cmd

Rechtsklick auf Eingabeaufforderung → Als Administrator ausführen

02
Systemdateiprüfung (SFC) ausführen
Immer zuerst
SFC prüft und repariert geschützte Windows-Systemdateien.

sfc /scannow

Repariert viele häufige Integritätsfehler

Kann 5–15 Minuten dauern

Wenn Fehler nicht repariert werden können → weiter mit DISM

03
Komponentenstore prüfen (DISM /ScanHealth)
DISM erkennt tiefere Beschädigungen im WinSxS-Komponentenstore.

dism /online /cleanup-image /scanhealth

Erkennt beschädigte Manifeste, Payloads und Abhängigkeiten

Dauert 1–3 Minuten

Meldet: No corruption, Repairable, oder Not repairable

04
Komponentenstore reparieren (DISM /RestoreHealth)
Wichtigster Schritt
DISM repariert den WinSxS‑Store, aus dem SFC seine Dateien bezieht.

dism /online /cleanup-image /restorehealth

Repariert beschädigte Systemkomponenten

Kann 5–20 Minuten dauern

Bei Fehler 0x800f081f → ISO als Quelle nötig

05
SFC erneut ausführen
Nach DISM kann SFC nun Dateien reparieren, die vorher nicht reparierbar waren.

sfc /scannow

Sollte jetzt keine Integritätsverletzungen mehr melden

Wenn doch → Logs prüfen

06
Optional: DISM- und SFC-Logs prüfen
Für tiefergehende Fehleranalyse, z. B. fehlende DLLs oder beschädigte Manifeste.

DISM-Log: C:\Windows\Logs\DISM\dism.log

SFC-Log: C:\Windows\Logs\CBS\CBS.log

Nach Cannot repair member file oder 0x800f081f suchen #>

$LogPath = "$env:SystemDrive\RepairLogs"
New-Item -ItemType Directory -Force -Path $LogPath | Out-Null

Write-Host "=== Windows Reparatur gestartet ===" -ForegroundColor Cyan
Write-Host "Logs werden gespeichert unter: $LogPath" -ForegroundColor DarkGray

# -----------------------------
# 1. SFC (erste Runde)
# -----------------------------
Write-Host "`n[1/3] Starte SFC..." -ForegroundColor Yellow
$sfcLog = Join-Path $LogPath "sfc_first.log"
sfc /scannow | Tee-Object -FilePath $sfcLog

# -----------------------------
# 2. DISM Reparatur
# -----------------------------
Write-Host "`n[2/3] Starte DISM RestoreHealth..." -ForegroundColor Yellow
$dismLog = Join-Path $LogPath "dism.log"
DISM /Online /Cleanup-Image /RestoreHealth | Tee-Object -FilePath $dismLog

# -----------------------------
# 3. SFC (zweite Runde)
# -----------------------------
Write-Host "`n[3/3] Starte SFC erneut..." -ForegroundColor Yellow
$sfcLog2 = Join-Path $LogPath "sfc_second.log"
sfc /scannow | Tee-Object -FilePath $sfcLog2

# -----------------------------
# Zusammenfassung
# -----------------------------
Write-Host "`n=== Reparatur abgeschlossen ===" -ForegroundColor Green
Write-Host "SFC (erste Runde):  $sfcLog"
Write-Host "DISM:               $dismLog"
Write-Host "SFC (zweite Runde): $sfcLog2"

Write-Host "`nBitte Logs prüfen, falls Fehler gemeldet wurden." -ForegroundColor Cyan

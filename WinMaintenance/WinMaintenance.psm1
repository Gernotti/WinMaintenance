#Requires -Version 5.1
<#
.SYNOPSIS
    Root-Modul fuer WinMaintenance.

.DESCRIPTION
    Laedt alle Funktionen aus Private\ und Public\ per Dot-Sourcing und
    exportiert ausschliesslich die Public-Funktionen. Die Dateinamen in
    Public\ muessen exakt dem Funktionsnamen entsprechen
    (z. B. Public\Invoke-SfcScan.ps1 -> function Invoke-SfcScan).

    Definiert zudem die modulweite Konfiguration (EventLog-Quelle, Logname und
    Logverzeichnis), auf die die Wartungsfunktionen zugreifen.
#>

Set-StrictMode -Version Latest

# Modulkonfiguration (von den Public/Private-Funktionen genutzt)
$script:MaintenanceEventSource = 'FullMaintenanceScript'
$script:MaintenanceEventLog = 'Application'

# Wurzel des geladenen Moduls: im Repository '...\WinMaintenance', im
# Deploy-Bundle '...\Deploy\.module'. Daran erkennt die Versionsanzeige den
# Single-File-Build (Endung 'sf').
$script:MaintenanceModuleRoot = $PSScriptRoot

# Tageslog im Benutzerprofil: WinMaintenance_YYYY-MM-DD.log
$script:MaintenanceLogFile = Join-Path -Path $env:USERPROFILE -ChildPath ("WinMaintenance_{0}.log" -f (Get-Date -Format 'yyyy-MM-dd'))

# WSL-sudo-Passwort: DPAPI-verschluesselt im Repo, per .gitignore ausgeschlossen.
$script:WslSudoCredentialFile = Join-Path -Path (Split-Path -Parent $PSScriptRoot) -ChildPath '.secrets\wsl-sudo.credential'
$script:WslSudoPasswordCache = $null

# Test-Schalter: erzwingt den aktuellen Kontext (nur fuer Integrationstests).
$script:MaintenanceForceCurrentContext = ($env:WINMAINTENANCE_TEST_CONTEXT -eq 'Current')

# Fortschrittszustand der beiden Balken (wird vom Wartungsskript gesetzt).
$script:ProgressState = $null

# Staging-Ordner der Diagnose-Abschnitte (wird von
# Get-MaintenanceDiagnosticStagingRoot gefuellt und am Laufende entfernt).
$script:MaintenanceDiagnosticStagingRoot = $null

# Cache der bevorzugten PowerShell-Engine (von Get-PreferredPowerShellExecutable
# gefuellt). Vorbelegt, damit StrictMode beim ersten Zugriff nicht anschlaegt.
$script:PreferredPowerShellCache = $null

$publicPath = Join-Path -Path $PSScriptRoot -ChildPath 'Public'
$privatePath = Join-Path -Path $PSScriptRoot -ChildPath 'Private'

$private = @(Get-ChildItem -Path $privatePath -Filter '*.ps1' -ErrorAction SilentlyContinue)
$public = @(Get-ChildItem -Path $publicPath  -Filter '*.ps1' -ErrorAction SilentlyContinue)

foreach ($file in @($private + $public)) {
    try {
        . $file.FullName
    }
    catch {
        Write-Error -Message "Fehler beim Laden von '$($file.FullName)': $($_.Exception.Message)"
    }
}

if ($public.Count -gt 0) {
    Export-ModuleMember -Function $public.BaseName
}

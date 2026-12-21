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

# PowerShell 7 liefert Write-EventLog und New-EventLog nicht mehr mit.
# Ein unqualifizierter Aufruf wuerde die Windows-PowerShell-5.1-Kompatibilitaets-
# schicht aktivieren; dabei legt PowerShell pro Prozess ein Proxy-Modul unter
# %TEMP%\remoteIpMoProxy_* an. Die beiden Funktionen bilden die benoetigten
# Parameter auf die .NET-EventLog-API ab und verhindern so den Proxy-Ordner.
# Unter Windows PowerShell 5.1 bleiben die nativen Cmdlets zustaendig.
if ($PSVersionTable.PSEdition -eq 'Core') {
    function Write-EventLog {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
            Justification = 'Kompatibilitaets-Shim; entspricht dem Verhalten des nativen Cmdlets.')]
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
            Justification = 'Kompatibilitaets-Shim nur unter PowerShell 7; unter 5.1 bleiben die nativen Cmdlets aktiv.')]
        [CmdletBinding()]
        param(
            [Parameter(Mandatory = $true)]
            [string]$LogName,

            [Parameter(Mandatory = $true)]
            [string]$Source,

            [Parameter(Mandatory = $true)]
            [string]$Message,

            [System.Diagnostics.EventLogEntryType]$EntryType = [System.Diagnostics.EventLogEntryType]::Information,

            [int]$EventId = 0,

            [int]$Category = 0,

            [byte[]]$RawData
        )

        if ($PSBoundParameters.ContainsKey('RawData') -and $null -ne $RawData) {
            [System.Diagnostics.EventLog]::WriteEntry($Source, $Message, $EntryType, $EventId, $Category, $RawData)
        }
        else {
            [System.Diagnostics.EventLog]::WriteEntry($Source, $Message, $EntryType, $EventId)
        }
    }

    function New-EventLog {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '',
            Justification = 'Kompatibilitaets-Shim nur unter PowerShell 7; unter 5.1 bleiben die nativen Cmdlets aktiv.')]
        [CmdletBinding(SupportsShouldProcess = $true)]
        param(
            [Parameter(Mandatory = $true)]
            [string]$LogName,

            [Parameter(Mandatory = $true)]
            [string]$Source
        )

        if (-not [System.Diagnostics.EventLog]::SourceExists($Source)) {
            if ($PSCmdlet.ShouldProcess($Source, 'EventLog-Quelle anlegen')) {
                [System.Diagnostics.EventLog]::CreateEventSource($Source, $LogName)
            }
        }
    }

    # ConfigDefender ist ebenfalls nicht als Core-kompatibel markiert. Der
    # direkte Import mit -SkipEditionCheck laedt die CDXML-Cmdlets im
    # PowerShell-7-Prozess und vermeidet den Proxy-Ordner.
    try {
        Import-Module -Name 'ConfigDefender' -SkipEditionCheck -Scope Local -ErrorAction Stop
    }
    catch {
        Write-Verbose "ConfigDefender konnte nicht direkt geladen werden: $($_.Exception.Message)"
    }
}

# Wurzel des geladenen Moduls: im Repository '...\WinMaintenance', im
# Deploy-Bundle '...\Deploy\.module'. Daran erkennt die Versionsanzeige den
# Single-File-Build (Endung 'sf').
$script:MaintenanceModuleRoot = $PSScriptRoot

# Logdatei im Benutzerprofil: WinMaintenance_YYYY-MM-DD_HH-mm.log. Der
# verbindliche Pfad wird beim Sitzungsstart von New-MaintenanceLogPath
# bestimmt; dieser Wert ist nur der Fallback fuer Einzelfunktionen.
$script:MaintenanceLogFile = Join-Path -Path $env:USERPROFILE -ChildPath ("WinMaintenance_{0}.log" -f (Get-Date -Format 'yyyy-MM-dd_HH-mm'))

# WSL-sudo-Passwort: DPAPI-verschluesselt neben der WinMaintenance.json.
# Das Einstiegsskript setzt WINMAINTENANCE_SECRETS_DIR auf sein eigenes
# Verzeichnis (Scripts bzw. Deploy); ohne die Variable gilt der Modulort.
# Per .gitignore ausgeschlossen.
$secretDirectory = if (-not [string]::IsNullOrWhiteSpace($env:WINMAINTENANCE_SECRETS_DIR)) {
    $env:WINMAINTENANCE_SECRETS_DIR
}
else {
    Join-Path -Path (Split-Path -Parent $PSScriptRoot) -ChildPath '.secrets'
}
$script:WslSudoCredentialFile = Join-Path -Path $secretDirectory -ChildPath 'wsl-sudo.credential'
$script:WslSudoPasswordCache = $null

# Remote-Linux-Geraete (SSH): sudo-Passwoerter DPAPI-verschluesselt im
# selben .secrets-Verzeichnis. NOPASSWD-Geraete werden ohne Passwortdatei
# im Speicher vermerkt.
$script:RemoteLinuxCredentialDirectory = $secretDirectory
$script:RemoteLinuxSudoPasswordCache = @{}
$script:RemoteLinuxPasswordlessDevices = @{}

# Test-Schalter: erzwingt den aktuellen Kontext (nur fuer Integrationstests).
$script:MaintenanceForceCurrentContext = ($env:WINMAINTENANCE_TEST_CONTEXT -eq 'Current')

# Fortschrittszustand der beiden Balken (wird vom Wartungsskript gesetzt).
$script:ProgressState = $null

# Watchdog-Modus: Das Wartungsskript setzt den Wert aus -DisableWatchdog oder
# der Taste 't'. In Kindprozessen liefert die Signaldatei den aktuellen Stand
# (siehe Test-MaintenanceWatchdogDisabled).
$script:MaintenanceWatchdogDisabled = $false

# Staging-Ordner der Diagnose-Abschnitte (wird von
# Get-MaintenanceDiagnosticStagingRoot gefuellt und am Laufende entfernt).
$script:MaintenanceDiagnosticStagingRoot = $null

# Temporaeres Arbeitsverzeichnis des Laufs (temp_WinMaintenance neben dem
# Hauptskript; vom Hauptskript ueber Initialize-MaintenanceTempRoot gesetzt
# und am Laufende ueber Remove-MaintenanceTempRoot entfernt).
$script:MaintenanceTempRoot = $null
$script:MaintenanceTempRootCreated = $false

# Cache der laufenden PowerShell-Engine (Get-CurrentPowerShellExecutable) und
# der Modulpfade je Engine (Get-MaintenanceEngineModulePath). Vorbelegt, damit
# StrictMode beim ersten Zugriff nicht anschlaegt.
$script:CurrentPowerShellCache = $null
$script:EngineModulePathCache = @{}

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

function Test-MaintenanceWatchdogDisabled {
    <#
    .SYNOPSIS
        Prueft, ob der Watchdog fuer diesen Lauf deaktiviert ist.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Der Wartungslauf kann den Watchdog
        mit dem Startparameter -DisableWatchdog oder waehrend des Laufs mit
        der Taste 't' abschalten. Der Zustand liegt in einer kleinen
        Signaldatei im temporaeren Arbeitsverzeichnis des Laufs, deren Pfad die Umgebungsvariable
        WINMAINTENANCE_WATCHDOG_SIGNAL nennt. Kindprozesse erben den Pfad und
        lesen den aktuellen Wert bei jeder Pruefung neu; dadurch wirkt ein
        Umschalten auch in einem bereits laufenden Schritt.

        Fuer Tests und Aufrufe im Modulkontext laesst sich der Zustand
        zusaetzlich ueber $script:MaintenanceWatchdogDisabled setzen. Die
        Signaldatei hat Vorrang, sofern sie vorhanden ist.

    .PARAMETER SignalPath
        Pfad der Signaldatei. Ohne Angabe gilt die Umgebungsvariable
        WINMAINTENANCE_WATCHDOG_SIGNAL.

    .OUTPUTS
        System.Boolean - $true, wenn der Watchdog deaktiviert ist.

    .EXAMPLE
        Test-MaintenanceWatchdogDisabled
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [string]$SignalPath = $env:WINMAINTENANCE_WATCHDOG_SIGNAL
    )

    if ([string]::IsNullOrWhiteSpace($SignalPath)) {
        return [bool]$script:MaintenanceWatchdogDisabled
    }

    try {
        if (-not (Test-Path -LiteralPath $SignalPath)) {
            return [bool]$script:MaintenanceWatchdogDisabled
        }
        return ((Get-Content -LiteralPath $SignalPath -Raw).Trim() -eq '1')
    }
    catch {
        return [bool]$script:MaintenanceWatchdogDisabled
    }
}

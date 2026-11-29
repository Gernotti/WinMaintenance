function Write-MaintenanceStartFailureLog {
    <#
    .SYNOPSIS
        Haelt einen fehlgeschlagenen Start (Exit-Code 99) im Log fest.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Wenn die Erhoehung per UAC
        abgebrochen wird oder fehlschlaegt, laeuft keine Wartungssitzung; die
        Meldung soll trotzdem nachvollziehbar bleiben.

        Die Meldung geht in eine neue Logdatei nach dem Schema
        'WinMaintenance_YYYY-MM-DD_HH-mm.log'. Bestehende Logs und
        Diagnose-ZIPs bleiben unveraendert; sie werden weder umbenannt noch
        archiviert. Liegt in derselben Minute bereits eine Datei, ergaenzt
        New-MaintenanceLogPath die Sekunde.

        Die Datei wird als UTF-8 mit BOM geschrieben, passend zur uebrigen
        Logausgabe.

    .PARAMETER Reason
        Klartextgrund, z. B. 'Die UAC-Abfrage wurde abgebrochen - die Wartung
        wurde nicht gestartet.'

    .PARAMETER Directory
        Zielordner; Standard ist das Benutzerprofil. Der Test uebergibt einen
        eigenen Ordner, damit er keine prozessweite Umgebungsvariable aendern
        muss.

    .OUTPUTS
        String mit dem vollstaendigen Pfad der geschriebenen Logdatei.

    .EXAMPLE
        Write-MaintenanceStartFailureLog -Reason 'Die Erhoehung ist fehlgeschlagen.'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Reason,

        [string]$Directory = $env:USERPROFILE
    )

    $directory = $Directory
    if ([string]::IsNullOrWhiteSpace($directory)) {
        $directory = $env:USERPROFILE
    }

    $logPath = New-MaintenanceLogPath -Directory $directory

    $line = '=== Windows-Wartung nicht gestartet: {0} (Exit-Code 99) ===' -f $Reason
    [IO.File]::AppendAllText($logPath, $line + [Environment]::NewLine, (New-Object Text.UTF8Encoding $true))

    return $logPath
}

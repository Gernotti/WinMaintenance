function Write-MaintenanceStartFailureLog {
    <#
    .SYNOPSIS
        Haelt einen fehlgeschlagenen Start (Exit-Code 99) in einer Logdatei fest.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Wenn die Erhoehung per UAC
        abgebrochen wird oder fehlschlaegt, laeuft keine Wartungssitzung; die
        Meldung soll trotzdem nachvollziehbar bleiben.

        Ist die Tageslogdatei 'WinMaintenance_YYYY-MM-DD.log' noch frei, wird
        sie dafuer angelegt. Existiert sie bereits (ein abgeschlossener oder
        laufender Lauf), bleibt sie unangetastet: Der Startfehler geht dann in
        eine eigene Datei 'WinMaintenance_YYYY-MM-DD_HHmmss_Startfehler.log'.
        So haengt die Meldung nicht am Ende eines fremden Laufs.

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
    $baseName = 'WinMaintenance_{0}' -f (Get-Date -Format 'yyyy-MM-dd')
    $logPath = Join-Path -Path $directory -ChildPath ($baseName + '.log')

    if (Test-Path -LiteralPath $logPath) {
        $stamp = Get-Date -Format 'HHmmss'
        $logPath = Join-Path -Path $directory -ChildPath ('{0}_{1}_Startfehler.log' -f $baseName, $stamp)
        $counter = 2
        while (Test-Path -LiteralPath $logPath) {
            $logPath = Join-Path -Path $directory -ChildPath ('{0}_{1}_{2}_Startfehler.log' -f $baseName, $stamp, $counter)
            $counter++
        }
    }

    $line = '=== Windows-Wartung nicht gestartet: {0} (Exit-Code 99) ===' -f $Reason
    [IO.File]::AppendAllText($logPath, $line + [Environment]::NewLine, (New-Object Text.UTF8Encoding $true))

    return $logPath
}

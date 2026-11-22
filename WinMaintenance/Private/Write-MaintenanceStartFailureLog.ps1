function Write-MaintenanceStartFailureLog {
    <#
    .SYNOPSIS
        Haelt einen fehlgeschlagenen Start (Exit-Code 99) im Tageslog fest.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Wenn die Erhoehung per UAC
        abgebrochen wird oder fehlschlaegt, laeuft keine Wartungssitzung; die
        Meldung soll trotzdem nachvollziehbar bleiben.

        Die Meldung geht in die Standard-Tageslogdatei
        'WinMaintenance_YYYY-MM-DD.log'. Existiert sie bereits (ein
        abgeschlossener oder laufender Lauf), wird sie nach dem ueblichen
        Schema archiviert ('...a.log', '...b.log', ...) - zusammen mit ihrer
        Begleit-ZIP. Danach entsteht eine neue Tagesdatei mit der
        Startfehler-Zeile. Eine eigene Namensgebung gibt es nicht.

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
        # Bestehende Tagesdatei nach dem ueblichen Schema archivieren; die
        # Begleit-ZIP wandert mit demselben Suffix.
        $archivePath = Get-MaintenanceLogArchivePath -LogPath $logPath -CompanionExtension '.zip'
        $archiveZipPath = [IO.Path]::ChangeExtension($archivePath, '.zip')
        $companionZipPath = [IO.Path]::ChangeExtension($logPath, '.zip')
        try {
            Move-Item -LiteralPath $logPath -Destination $archivePath -ErrorAction Stop
            if (Test-Path -LiteralPath $companionZipPath) {
                Move-Item -LiteralPath $companionZipPath -Destination $archiveZipPath -ErrorAction Stop
            }
        }
        catch {
            Write-Warning "Bestehende Logdatei konnte nicht archiviert werden: $($_.Exception.Message)"
        }
    }

    $line = '=== Windows-Wartung nicht gestartet: {0} (Exit-Code 99) ===' -f $Reason
    [IO.File]::AppendAllText($logPath, $line + [Environment]::NewLine, (New-Object Text.UTF8Encoding $true))

    return $logPath
}

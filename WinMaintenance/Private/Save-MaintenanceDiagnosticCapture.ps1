function Save-MaintenanceDiagnosticCapture {
    <#
    .SYNOPSIS
        Sichert Staging- oder Kindprotokolle fuer das Diagnose-Paket.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Kopiert eine Datei oder den Inhalt
        eines Verzeichnisses in den Aufnahmeordner des laufenden Schritts.
        Den Ordner gibt der Elternprozess ueber die Umgebungsvariable
        WINMAINTENANCE_DIAGNOSTIC_CAPTURE vor; Write-StepDiagnostic uebernimmt
        den Inhalt spaeter in den Diagnose-Abschnitt.

        Wird nur bei Abbruch, Ueberspringen nach Karenz oder Watchdog
        aufgerufen, damit ein regulaerer Lauf keine zusaetzlichen Dateien
        erzeugt. Ohne Umgebungsvariable tut die Funktion nichts.

        Anlass war der Lauf am 26.11.2026: Der Schritt 'Spiele aktualisieren'
        blieb nach seiner Abschlussmeldung stehen; die Staging- und
        Kindprotokolle wurden beim Aufraeumen geloescht und die Ursache war
        nachtraeglich nicht mehr belegbar.

    .PARAMETER SourcePath
        Datei oder Verzeichnis, dessen Inhalt gesichert wird.

    .PARAMETER Label
        Kurzbezeichnung fuer den Zielordner (z. B. 'benutzerkontext').

    .EXAMPLE
        Save-MaintenanceDiagnosticCapture -SourcePath $context.Directory -Label 'benutzerkontext'

    .OUTPUTS
        Keine.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Kopiert nur Protokolldateien in den Aufnahmeordner des laufenden Schritts.')]
    param(
        [Parameter(Mandatory = $true)]
        [string]$SourcePath,

        [string]$Label = 'aufnahme',

        [string]$TargetRoot = $env:WINMAINTENANCE_DIAGNOSTIC_CAPTURE
    )

    if ([string]::IsNullOrWhiteSpace($TargetRoot) -or [string]::IsNullOrWhiteSpace($SourcePath)) {
        return
    }
    if (-not (Test-Path -LiteralPath $SourcePath)) {
        return
    }

    try {
        if (-not (Test-Path -LiteralPath $TargetRoot)) {
            New-Item -ItemType Directory -Path $TargetRoot -Force | Out-Null
        }
        $safeLabel = [regex]::Replace($Label, '[^\w\-]+', '_').Trim('_')
        if ([string]::IsNullOrWhiteSpace($safeLabel)) {
            $safeLabel = 'aufnahme'
        }
        $folderName = '{0}_{1}_{2}' -f (Get-Date -Format 'HHmmss'), $safeLabel, ([guid]::NewGuid().ToString('N').Substring(0, 4))
        $folder = Join-Path $TargetRoot $folderName
        New-Item -ItemType Directory -Path $folder -Force | Out-Null

        if (Test-Path -LiteralPath $SourcePath -PathType Container) {
            Copy-Item -Path (Join-Path $SourcePath '*') -Destination $folder -Recurse -Force -ErrorAction SilentlyContinue
        }
        else {
            Copy-Item -LiteralPath $SourcePath -Destination $folder -Force -ErrorAction SilentlyContinue
        }
    }
    catch {
        Write-Verbose "Diagnose-Aufnahme nicht erstellbar: $($_.Exception.Message)"
    }
}

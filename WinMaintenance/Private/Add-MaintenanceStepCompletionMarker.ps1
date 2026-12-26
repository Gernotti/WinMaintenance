function Add-MaintenanceStepCompletionMarker {
    <#
    .SYNOPSIS
        Vermerkt den regulaeren Abschluss eines Wartungsschritts.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Schritten, die im Kindprozess
        laufen, kann der Elternprozess nicht ansehen, ob sie ihre Arbeit
        bereits beendet haben. Complete-MaintenanceStep hinterlaesst deshalb
        beim Status 'erledigt' eine Zeile
        '<Zeitstempel> <TAB> <Schrittname> <TAB> <clean|skip>' in der
        Markerdatei, die der Elternprozess ueber die Umgebungsvariable
        WINMAINTENANCE_STEP_DONE_MARKER vorgibt.

        'skip' bedeutet: Beim Abschluss war bereits ein Ueberspringen oder
        Abbruch angefordert. Der Schritt hat dann gegebenenfalls nur einen
        Teil seiner Unterpunkte erledigt; der Elternprozess wertet ihn
        weiterhin als 'uebersprungen'. Nur 'clean' gilt als regulaerer
        Abschluss.

        'partial' bedeutet: Der Schritt ist gelaufen, hat aber einen Unterpunkt
        bewusst uebersprungen (z. B. Windows-Updates ohne PSWindowsUpdate).
        Die Zeile enthaelt zusaetzlich als viertes Feld den Grund; der
        Elternprozess nennt ihn in seiner Abschlussmeldung, wertet den Schritt
        aber weiterhin als erfolgreich beendet.

        Anlass war der Lauf am 26.11.2026: Der Schritt 'Spiele aktualisieren'
        meldete um 17:50:32 'abgeschlossen', der Prozess lief aber weiter;
        nach einem 'n' um 18:11:58 protokollierte der Elternprozess denselben
        Schritt zusaetzlich als 'uebersprungen'. Mit dem Marker erkennt der
        Elternprozess, dass der Schritt fertig war, und ueberschreibt das
        Ergebnis nicht mehr.

        Ohne Umgebungsvariable oder ohne -Path tut die Funktion nichts.

    .PARAMETER Name
        Anzeigename des abgeschlossenen Schritts.

    .PARAMETER Path
        Markerdatei. Ohne Angabe die Umgebungsvariable
        WINMAINTENANCE_STEP_DONE_MARKER.

    .PARAMETER SkipActive
        Beim Abschluss war bereits ein Ueberspringen oder Abbruch angefordert.
        Die Zeile erhaelt dann 'skip' statt 'clean' und gilt nicht als
        regulaerer Abschluss.

    .PARAMETER Partial
        Ein Unterpunkt des Schritts wurde uebersprungen; die Zeile erhaelt
        'partial' und den optionalen Grund als viertes Feld.

    .PARAMETER Reason
        Kurzer Grund fuer 'partial', der in der Markerdatei und spaeter in
        der Abschlussmeldung des Elternprozesses erscheint.

    .EXAMPLE
        Add-MaintenanceStepCompletionMarker -Name 'SFC'

    .OUTPUTS
        Keine.
    #>
    [CmdletBinding()]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Schreibt nur eine Zeile in die Markerdatei des laufenden Schritts.')]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [string]$Path = $env:WINMAINTENANCE_STEP_DONE_MARKER,

        [switch]$SkipActive,

        [switch]$Partial,

        [string]$Reason
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or [string]::IsNullOrWhiteSpace($Name)) {
        return
    }

    try {
        $state = if ($Partial) { 'partial' } elseif ($SkipActive) { 'skip' } else { 'clean' }
        $line = "{0}`t{1}`t{2}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Name, $state
        if ($Partial -and -not [string]::IsNullOrWhiteSpace($Reason)) {
            $safeReason = ($Reason -replace "[`t`r`n]+", ' ').Trim()
            $line = "{0}`t{1}" -f $line, $safeReason
        }
        [IO.File]::AppendAllText($Path, $line + [Environment]::NewLine, (New-Object Text.UTF8Encoding($false)))
    }
    catch {
        Write-Verbose "Abschlussmarker nicht schreibbar: $($_.Exception.Message)"
    }
}

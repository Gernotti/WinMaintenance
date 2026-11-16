function New-MaintenanceFailureException {
    <#
    .SYNOPSIS
        Erzeugt eine Ausnahme mit Teil-Exit-Code fuer einen Wartungsschritt.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Schritte, die mehrere Einzelaktionen
        zusammenfassen (z. B. CLI-Tools, ArtCraft-Apps, Conda-Environments),
        melden ueber diese Ausnahme, welche Teile gescheitert sind.

        Die Teilliste bestimmt die Bitfolge: der erste Teil belegt Bit 1 (Wert
        1), der zweite Bit 2 (Wert 2), der dritte Bit 3 (Wert 4) und so weiter.
        Mehrere Fehler werden bitorientiert zusammengefasst. Ab dem 16. Teil
        belegt der Wert 32768 das Sammelbit 'weitere Teile' (Exit-Codes sind
        auf 31 Nutzbits begrenzt).

        Der Code steht als 'MaintenanceExitCode' in den Ausnahmedaten; der
        Kindprozess des Schritts beendet sich damit. Die Namen der
        gescheiterten Teile stehen zusaetzlich in 'MaintenanceFailureParts'
        und in der Meldung, die die Konsole ausgibt.

    .PARAMETER Message
        Meldung der Ausnahme.

    .PARAMETER Part
        Vollstaendige Teilliste in fester Reihenfolge.

    .PARAMETER FailedPart
        Namen der gescheiterten Teile aus 'Part'.

    .PARAMETER ExitCode
        Fertiger Exit-Code, wenn keine Teilliste vorliegt (z. B. wenn ein
        Kindprozess seinen Code bereits gemeldet hat). -1 berechnet den Code
        aus 'Part' und 'FailedPart'.

    .EXAMPLE
        throw (New-MaintenanceFailureException -Message 'Zwei Tools fehlgeschlagen.' -Part @('opencode','pi') -FailedPart @('pi'))

    .OUTPUTS
        System.Exception
    #>
    [CmdletBinding()]
    [OutputType([System.Exception])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur ein Ausnahmeobjekt; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,

        [string[]]$Part = @(),

        [string[]]$FailedPart = @(),

        [int]$ExitCode = -1
    )

    if ($ExitCode -lt 0) {
        $ExitCode = 0
        for ($index = 0; $index -lt $Part.Count; $index++) {
            if ($FailedPart -contains $Part[$index]) {
                if ($index -lt 15) {
                    $ExitCode = $ExitCode -bor (1 -shl $index)
                }
                else {
                    $ExitCode = $ExitCode -bor 32768
                }
            }
        }
    }

    $exception = [System.InvalidOperationException]::new($Message)
    if ($ExitCode -gt 0) {
        $exception.Data['MaintenanceExitCode'] = [int]$ExitCode
    }
    if ($FailedPart.Count -gt 0) {
        $exception.Data['MaintenanceFailureParts'] = @($FailedPart)
    }

    return $exception
}

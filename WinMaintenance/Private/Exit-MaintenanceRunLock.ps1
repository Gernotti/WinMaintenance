function Exit-MaintenanceRunLock {
    <#
    .SYNOPSIS
        Gibt die Lauf-Sperre frei.

    .DESCRIPTION
        Schliesst das exklusive Dateihandle. Die Datei bleibt mit den
        Metadaten des letzten Laufs liegen; aktiv ist sie nur, solange ein
        Prozess das Handle offen haelt.

    .PARAMETER Lock
        Ergebnisobjekt aus Enter-MaintenanceRunLock.

    .EXAMPLE
        Exit-MaintenanceRunLock -Lock $lock
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Gibt nur das Laufzeit-Handle frei.')]
    [CmdletBinding()]
    param(
        [AllowNull()]
        $Lock
    )

    if ($null -eq $Lock) { return }
    if ($null -ne $Lock.PSObject.Properties['Stream'] -and $null -ne $Lock.Stream) {
        try {
            $Lock.Stream.Dispose()
        }
        catch {
            Write-Verbose "Lauf-Sperre nicht freigebbar: $($_.Exception.Message)"
        }
        $Lock.Stream = $null
    }
}

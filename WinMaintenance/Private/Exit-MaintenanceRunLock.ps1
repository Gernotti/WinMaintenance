function Exit-MaintenanceRunLock {
    <#
    .SYNOPSIS
        Gibt die Lauf-Sperre frei.

    .DESCRIPTION
        Schliesst das exklusive Dateihandle und entfernt die Sperrdatei
        anschliessend. Aktiv ist die Sperre nur, solange ein Prozess das
        Handle offen haelt; ein regulaeres Laufende hinterlaesst keine Datei.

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
    $ownedHandle = $false
    if ($null -ne $Lock.PSObject.Properties['Stream'] -and $null -ne $Lock.Stream) {
        $ownedHandle = $true
        try {
            $Lock.Stream.Dispose()
        }
        catch {
            Write-Verbose "Lauf-Sperre nicht freigebbar: $($_.Exception.Message)"
        }
        $Lock.Stream = $null
    }

    if ($ownedHandle) {
        $lockPath = ''
        if ($null -ne $Lock.PSObject.Properties['LockPath']) {
            $lockPath = [string]$Lock.LockPath
        }
        if ([string]::IsNullOrWhiteSpace($lockPath)) {
            $lockPath = Get-MaintenanceRunLockPath
        }
        try {
            Remove-Item -LiteralPath $lockPath -Force -ErrorAction SilentlyContinue
        }
        catch {
            Write-Verbose "Lauf-Sperrdatei nicht entfernbar: $($_.Exception.Message)"
        }
    }
}

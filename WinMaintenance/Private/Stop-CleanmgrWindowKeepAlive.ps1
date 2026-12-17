function Stop-CleanmgrWindowKeepAlive {
    <#
    .SYNOPSIS
        Beendet den Hintergrund-Impulsgeber fuer das cleanmgr-Fenster.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Stoppt den von
        Start-CleanmgrWindowKeepAlive gestarteten Timer und liefert die
        gezaehlten Impulse, beruehrten Fenster sowie einen eventuell
        aufgetretenen Fehler als Objekt zurueck. Die Funktion wirft nicht,
        damit ein Fehler der Abhilfe den Wartungsschritt nicht scheitern
        laesst.

    .PARAMETER KeepAlive
        Objekt aus Start-CleanmgrWindowKeepAlive; $null ist erlaubt.

    .EXAMPLE
        Stop-CleanmgrWindowKeepAlive -KeepAlive $keepAlive

    .OUTPUTS
        PSCustomObject mit ImpulseCount, WindowTouchCount, LastWindowCount
        und LastError.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Timer-Helfer; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    param(
        [AllowNull()]
        [object]$KeepAlive
    )

    $result = [pscustomobject]@{
        ImpulseCount = 0
        WindowTouchCount = 0
        LastWindowCount = 0
        LastError = ''
    }

    if ($null -eq $KeepAlive) {
        return $result
    }

    $refresher = $null
    try {
        if ($null -ne $KeepAlive.PSObject.Properties['Refresher']) {
            $refresher = $KeepAlive.Refresher
        }
    }
    catch {
        $result.LastError = $_.Exception.Message
        return $result
    }

    if ($null -eq $refresher) {
        return $result
    }

    try {
        $result.ImpulseCount = [int]$refresher.ImpulseCount
        $result.WindowTouchCount = [int]$refresher.WindowTouchCount
        $result.LastWindowCount = [int]$refresher.LastWindowCount
        $result.LastError = [string]$refresher.LastError
        $refresher.Stop()
    }
    catch {
        $result.LastError = $_.Exception.Message
    }

    return $result
}

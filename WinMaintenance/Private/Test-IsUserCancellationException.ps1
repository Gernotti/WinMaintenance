function Test-IsUserCancellationException {
    <#
    .SYNOPSIS
        Erkennt einen abgebrochenen UAC-Dialog in einer Ausnahme.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. 'Start-Process -Verb RunAs' meldet
        einen abgebrochenen UAC-Dialog je nach PowerShell-Version
        unterschiedlich: Windows PowerShell 5.1 verpackt den Fehler in eine
        InvalidOperationException, PowerShell 7 liefert die Win32Exception
        teilweise direkt. Gesucht wird deshalb in der gesamten Kette der
        inneren Ausnahmen nach ERROR_CANCELLED (1223) bzw. dem HRESULT
        0x800704C7.

    .PARAMETER Exception
        Die aufgetretene Ausnahme.

    .EXAMPLE
        Test-IsUserCancellationException -Exception $_.Exception

    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [System.Exception]$Exception
    )

    $current = $Exception
    $depth = 0
    while ($null -ne $current -and $depth -lt 10) {
        if ($current -is [System.ComponentModel.Win32Exception] -and $current.NativeErrorCode -eq 1223) {
            return $true
        }
        # HRESULT_FROM_WIN32(ERROR_CANCELLED) = 0x800704C7
        if ($current.HResult -eq -2147023673) {
            return $true
        }

        $current = $current.InnerException
        $depth++
    }

    return $false
}

function Test-IsElevated {
    <#
    .SYNOPSIS
        Prueft, ob der aktuelle Prozess mit Administratorrechten laeuft.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ermittelt ueber das
        WindowsPrincipal, ob der aktuelle Prozess erhoeht ist. Wird von den
        Wartungsfunktionen genutzt, um den passenden Rechtekontext zu waehlen.

    .EXAMPLE
        Test-IsElevated

    .OUTPUTS
        Boolean. $true, wenn der Prozess erhoeht laeuft.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-PendingReboot {
    <#
    .SYNOPSIS
        Prueft, ob Windows einen Neustart erwartet.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die ueblichen Registry-Marker
        fuer einen ausstehenden Neustart:
        Component Based Servicing, Windows Update und
        PendingFileRenameOperations. Exit-Code 1618 (ein anderer
        Installationsvorgang laeuft) ist bewusst kein Neustart-Signal;
        echte Neustart-Codes sind 3010 und 1641.

        Die Funktion veraendert keinen Systemzustand.

    .OUTPUTS
        PSCustomObject mit Pending (Boolean) und Reasons (String[]).

    .EXAMPLE
        if ((Test-PendingReboot).Pending) { 'Neustart empfohlen' }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $reasons = New-Object System.Collections.Generic.List[string]

    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') {
        $reasons.Add('Component Based Servicing') | Out-Null
    }
    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') {
        $reasons.Add('Windows Update') | Out-Null
    }

    try {
        $sessionManager = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name 'PendingFileRenameOperations' -ErrorAction Stop
        $pendingRenames = $sessionManager.PendingFileRenameOperations
        if ($null -ne $pendingRenames -and @($pendingRenames).Count -gt 0) {
            $reasons.Add('PendingFileRenameOperations') | Out-Null
        }
    }
    catch {
        Write-Verbose "PendingFileRenameOperations nicht lesbar: $($_.Exception.Message)"
    }

    return [pscustomobject]@{
        Pending = ($reasons.Count -gt 0)
        Reasons = @($reasons)
    }
}

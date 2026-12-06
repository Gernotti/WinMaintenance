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

        PendingFileRenameOperations ist eine Folge von Paaren (Quelle, Ziel).
        Nur ein Paar mit Ziel ist eine echte Umbenennung und damit ein
        Neustart-Signal. Ein leeres Ziel ist eine reine Loeschvormerkung: Sie
        blockiert keinen Installer, und Windows sowie Dienste wie Gaming
        Services legen sie bei jedem Start neu an (typisch
        'gamingservicesproxy_*.dll.0'). Solche Eintraege werden deshalb
        ignoriert, damit die Meldung nicht dauerhaft erscheint.

        Die Funktion veraendert keinen Systemzustand.

    .OUTPUTS
        PSCustomObject mit Pending (Boolean), Reasons (String[]) und Details
        (String[] mit den ausloesenden Eintraegen fuer das Log).

    .EXAMPLE
        if ((Test-PendingReboot).Pending) { 'Neustart empfohlen' }
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $reasons = New-Object System.Collections.Generic.List[string]
    $details = New-Object System.Collections.Generic.List[string]

    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') {
        $reasons.Add('Component Based Servicing') | Out-Null
        $details.Add('Component Based Servicing\RebootPending vorhanden') | Out-Null
    }
    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') {
        $reasons.Add('Windows Update') | Out-Null
        $details.Add('WindowsUpdate\Auto Update\RebootRequired vorhanden') | Out-Null
    }

    try {
        $sessionManager = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name 'PendingFileRenameOperations' -ErrorAction Stop
        $pendingRenames = @($sessionManager.PendingFileRenameOperations)

        # Paarweise auswerten: ungerade Reste und leere Ziele sind reine
        # Loeschvormerkungen und zaehlen nicht als Neustart-Signal.
        $renames = New-Object System.Collections.Generic.List[string]
        for ($index = 0; $index -lt $pendingRenames.Count; $index += 2) {
            $source = [string]$pendingRenames[$index]
            $target = ''
            if (($index + 1) -lt $pendingRenames.Count) {
                $target = [string]$pendingRenames[$index + 1]
            }
            if ([string]::IsNullOrWhiteSpace($source) -or [string]::IsNullOrWhiteSpace($target)) {
                continue
            }
            $renames.Add(("{0} -> {1}" -f $source, $target)) | Out-Null
        }

        if ($renames.Count -gt 0) {
            $reasons.Add('PendingFileRenameOperations') | Out-Null
            foreach ($rename in $renames) {
                $details.Add($rename) | Out-Null
            }
        }
    }
    catch {
        Write-Verbose "PendingFileRenameOperations nicht lesbar: $($_.Exception.Message)"
    }

    return [pscustomobject]@{
        Pending = ($reasons.Count -gt 0)
        Reasons = @($reasons)
        Details = @($details)
    }
}

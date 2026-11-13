function Get-VirtualBoxLatestVersion {
    <#
    .SYNOPSIS
        Ermittelt die aktuelle VirtualBox-Version von der Oracle-Distribution.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest 'LATEST.TXT' aus dem
        Download-Verzeichnis von Oracle VirtualBox und liefert die
        Versionsnummer im Format MAJOR.MINOR.PATCH.

        Ist die Datei nicht erreichbar (kein Netz, Proxy, Zeitlimit), wird
        $null zurueckgegeben. Der Aufrufer entscheidet dann, ob winget allein
        ueber die Aktualisierung entscheidet.

    .PARAMETER Url
        Adresse der Versionsdatei.

    .PARAMETER TimeoutSeconds
        Zeitlimit fuer den Abruf in Sekunden.

    .EXAMPLE
        Get-VirtualBoxLatestVersion

    .OUTPUTS
        String mit der Version oder $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$Url = 'https://download.virtualbox.org/virtualbox/LATEST.TXT',

        [int]$TimeoutSeconds = 30
    )

    # Test-Schalter fuer Integrationstests.
    if ($env:WINMAINTENANCE_TEST_VIRTUALBOX -eq '1') {
        return '7.2.24'
    }

    try {
        $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec $TimeoutSeconds -ErrorAction Stop
    }
    catch {
        return $null
    }

    $text = [string]$response.Content
    if ($text -match '(?m)^\s*(\d+\.\d+\.\d+)\s*$') {
        return $Matches[1]
    }

    return $null
}

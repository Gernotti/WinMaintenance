function Get-JDownloaderUpdateLogState {
    <#
    .SYNOPSIS
        Wertet das Update-Log von JDownloader fuer den laufenden Schritt aus.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Waehrend '-forceupdate' schreibt
        JDownloader das Log 'org.jdownloader.update.UpdateManager.log.0' in das
        Sitzungsverzeichnis unter 'logs'. Es nennt zwei Dinge, die der Schritt
        unterscheiden muss:

        - 'Completed': Der Update-Client hat seine Pruefung abgeschlossen
          ('DefaultCallbackHandler(onResults)] -> Confirmed: ...' oder
          '-> empty'). Dann steht das Ergebnis fest, auch wenn die Revision
          unveraendert bleibt.

        - 'ServerRejected': Der Server hat eine Anfrage mit 400, 403 oder 5xx
          abgelehnt ('Invalid Response Code: ...'). JDownloader wiederholt die
          Anfrage je nach Fehler ueber einen anderen Endpunkt; eine Ablehnung
          allein sagt deshalb noch nicht, dass das Update gescheitert ist.
          Der Aufrufer bewertet sie erst, wenn keine abgeschlossene Pruefung
          folgt.

    .PARAMETER Text
        Inhalt des Update-Logs. Darf leer sein.

    .OUTPUTS
        PSCustomObject mit Completed (Boolean) und ServerRejected (String oder
        $null).

    .EXAMPLE
        $state = Get-JDownloaderUpdateLogState -Text $logText
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    $completed = $false
    $serverRejected = $null

    if (-not [string]::IsNullOrEmpty($Text)) {
        $completed = [regex]::IsMatch($Text, 'DefaultCallbackHandler\(onResults\)\]\s*->\s*(?:Confirmed:|empty)\b')

        $rejectMatches = [regex]::Matches($Text, 'Invalid Response Code:[^\r\n]*?\b(400|403|5\d\d)\b')
        if ($rejectMatches.Count -gt 0) {
            $serverRejected = $rejectMatches[$rejectMatches.Count - 1].Groups[1].Value
        }
    }

    return [pscustomobject]@{
        Completed = $completed
        ServerRejected = $serverRejected
    }
}

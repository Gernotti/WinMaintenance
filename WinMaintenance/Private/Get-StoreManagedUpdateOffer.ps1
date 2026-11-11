function Get-StoreManagedUpdateOffer {
    <#
    .SYNOPSIS
        Liest die Store-managed Update-Angebote aus der Store-CLI-Suche.
    .DESCRIPTION
        Wertet den Abschnitt "Store-managed updates available" aus. Die
        Tabelle wird zeilenweise gelesen; die Kopfzeile (Name, Publisher,
        Version, Date) wird uebersprungen. Je Datenzeile werden Name
        (Spalte 1) und Version (Spalte 3) geliefert. Fehlt der Abschnitt,
        wird eine leere Liste geliefert.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Output
    )

    $text = $Output -replace "$([char]27)\[[0-?]*[ -/]*[@-~]", ''
    $text = $text -replace "`r", ''

    $offers = @()
    $inSection = $false
    $headerPending = $false
    foreach ($line in ($text -split "`n")) {
        if ($line -match '(?i)^[ \t]*Store-managed updates? available') {
            $inSection = $true
            $headerPending = $true
            continue
        }
        if (-not $inSection) {
            continue
        }
        if ($line -match '(?i)^[ \t]*External application updates? available') {
            break
        }
        if ($line -match '└') {
            break
        }
        if ($line -notmatch '│') {
            continue
        }

        $cells = @($line.Split('│') | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
        if ($cells.Count -lt 3) {
            continue
        }
        if ($headerPending) {
            $headerPending = $false
            if ($cells[0] -eq 'Name') {
                continue
            }
        }
        $offers += [pscustomobject]@{
            Name = $cells[0]
            Version = $cells[2]
        }
    }

    return @($offers)
}

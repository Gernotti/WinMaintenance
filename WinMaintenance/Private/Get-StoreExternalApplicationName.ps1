function Get-StoreExternalApplicationName {
    <#
    .SYNOPSIS
        Liest die Namen der Store-fremden Anwendungen aus der Store-CLI-Suche.
    .DESCRIPTION
        Wertet den Abschnitt "External application updates available" aus.
        Die Tabelle wird zeilenweise gelesen; die Kopfzeile (Name, Publisher,
        Version, Date) wird uebersprungen, der erste Zellwert jeder Datenzeile
        ist der Anwendungsname. Fehlt der Abschnitt, wird eine leere Liste
        geliefert.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Output
    )

    $text = $Output -replace "$([char]27)\[[0-?]*[ -/]*[@-~]", ''
    $text = $text -replace "`r", ''

    $names = @()
    $inSection = $false
    $headerPending = $false
    foreach ($line in ($text -split "`n")) {
        if ($line -match '(?i)^[ \t]*External application updates? available') {
            $inSection = $true
            $headerPending = $true
            continue
        }
        if (-not $inSection) {
            continue
        }
        if ($line -match '└') {
            break
        }
        if ($line -notmatch '│') {
            continue
        }

        $cells = @($line.Split('│') | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
        if ($cells.Count -eq 0) {
            continue
        }
        if ($headerPending) {
            $headerPending = $false
            if ($cells[0] -eq 'Name') {
                continue
            }
        }
        $names += $cells[0]
    }

    return [string[]]@($names | Select-Object -Unique)
}

function Get-AdditionalProgramCatalog {
    <#
    .SYNOPSIS
        Liefert den gemeinsamen Katalog der Zusatzprogramme fuer TUI und Ausfuehrung.

    .DESCRIPTION
        Interne Datenquelle. Jeder Eintrag nennt eine stabile Id, den
        Anzeigenamen, den Update-Weg und einen kurzen Hinweis fuer die
        Detaileinstellungen. Die Id 'libreoffice' vertritt die offiziellen
        MSI-Updates samt Help Packs; winget-Programme tragen 'winget:<ID>'.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param()

    $catalog = @()
    foreach ($definition in @(Get-AdditionalProgramDefinition)) {
        $wingetId = [string]$definition.WingetId
        $catalog += [pscustomobject]@{
            Id = "winget:$wingetId"
            Name = [string]$definition.Name
            Source = 'winget'
            Reference = $wingetId
            Hint = "winget · $wingetId"
        }
    }
    $catalog += [pscustomobject]@{
        Id = 'libreoffice'
        Name = 'LibreOffice'
        Source = 'libreoffice'
        Reference = 'Hersteller-MSIs'
        Hint = 'Herstellerweg · MSI in vorhandener Release-Linie'
    }
    return $catalog
}

function Get-BloatwareCbsPackageIndex {
    <#
    .SYNOPSIS
        Liest die normalisierten Namen der CBS-Pakete aus der Registry.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Die CBS-Paketnamen stehen unter
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based
        Servicing\Packages'. Sie werden von Sonderzeichen befreit und
        kleingeschrieben, damit ein Suchwort wie 'wordpad' ohne teuren
        DISM-Aufruf gefunden werden kann.

        Die Funktion wirft bei einem Lesefehler; der Aufrufer entscheidet dann,
        die schnelle Vorpruefung zu ueberspringen und den bisherigen
        DISM-Weg zu gehen.

    .EXAMPLE
        $index = Get-BloatwareCbsPackageIndex

    .OUTPUTS
        System.String[] mit normalisierten Paketnamen.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    $packageKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\Packages'
    $items = @(Get-ChildItem -LiteralPath $packageKey -ErrorAction Stop)

    $normalized = foreach ($item in $items) {
        $name = [string]$item.PSChildName
        if ([string]::IsNullOrWhiteSpace($name)) {
            continue
        }
        ($name -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
    }

    return @($normalized)
}

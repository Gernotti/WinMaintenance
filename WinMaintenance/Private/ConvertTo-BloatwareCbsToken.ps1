function ConvertTo-BloatwareCbsToken {
    <#
    .SYNOPSIS
        Leitet aus einem Capability- oder Feature-Namen ein CBS-Suchwort ab.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Der Name wird von den
        Microsoft-Praefixen, der Versionsangabe und der Endung 'Root' befreit
        und auf Buchstaben und Ziffern reduziert. Das Ergebnis eignet sich fuer
        einen schnellen Vergleich mit den normalisierten Namen der CBS-Pakete.

    .PARAMETER Name
        Capability- oder Feature-Name, z. B. 'Microsoft.Windows.WordPad~~~~0.0.1.0'.

    .EXAMPLE
        ConvertTo-BloatwareCbsToken -Name 'MicrosoftWindowsPowerShellV2Root'

    .OUTPUTS
        System.String (kleingeschriebenes Suchwort).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    $token = $Name
    $token = $token -replace '^Microsoft\.Windows\.', ''
    $token = $token -replace '^MicrosoftWindows', ''
    $token = $token -replace '~.*$', ''
    $token = $token -replace 'Root$', ''
    $token = $token -replace '[^A-Za-z0-9]', ''

    return $token.ToLowerInvariant()
}

function Remove-HigherPesterVersion {
    <#
    .SYNOPSIS
        Entfernt installierte Pester-6.x-Versionen oberhalb der gepinnten Version.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ein einfaches 'Import-Module Pester'
        laedt die hoechste installierte Version. Liegt eine neuere 6.x-Version
        neben der Projektversion, wuerde sie die Standardaufloesung bestimmen,
        obwohl das Projekt eine aeltere Version getestet hat. Deshalb entfernt
        diese Funktion alle 6.x-Versionen, die groesser als die gepinnte
        Version sind. Die gepinnte Version und aeltere 6.x-Versionen bleiben
        als Rueckfallebene erhalten. Andere Hauptversionen (z. B. 7.x) werden
        nicht angetastet.

    .PARAMETER Module
        Ergebnis von 'Get-Module -ListAvailable -Name Pester'. Erwartet
        Objekte mit der Eigenschaft Version.

    .PARAMETER RequiredVersion
        Die gepinnte Pester-Version, die erhalten bleiben muss.

    .EXAMPLE
        Remove-HigherPesterVersion -Module (Get-Module -ListAvailable Pester) -RequiredVersion ([version]'6.2.0')

    .OUTPUTS
        PSCustomObject mit Removed (Version[]) und Failed (Objekte mit Version
        und Reason).
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [AllowNull()]
        [object[]]$Module,

        [Parameter(Mandatory = $true)]
        [version]$RequiredVersion
    )

    $removed = New-Object System.Collections.Generic.List[version]
    $failed = New-Object System.Collections.Generic.List[object]

    foreach ($item in @($Module)) {
        if ($null -eq $item) {
            continue
        }

        $version = [version]$item.Version
        if ($version.Major -ne 6 -or $version -le $RequiredVersion) {
            continue
        }

        if (-not $PSCmdlet.ShouldProcess("Pester $version", 'Entfernen (nicht die gepinnte Version)')) {
            continue
        }

        try {
            Uninstall-Module -Name 'Pester' -RequiredVersion $version -Force -ErrorAction Stop
            $removed.Add($version)
        }
        catch {
            $failed.Add([pscustomobject]@{
                    Version = $version
                    Reason = $_.Exception.Message
                })
        }
    }

    return [pscustomobject]@{
        Removed = $removed.ToArray()
        Failed = $failed.ToArray()
    }
}

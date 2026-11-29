function Format-WslBashArgument {
    <#
    .SYNOPSIS
        Baut die wsl.exe-Argumente fuer ein Bash-Skript.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Setzt Distributionsname und
        WSL-Skriptpfad nach den Regeln von CommandLineToArgvW in eine
        Kommandozeile um. Ein Distributionsname kann Anfuehrungszeichen oder
        Leerzeichen enthalten (wsl --import erlaubt beliebige Namen); ohne
        Maskierung wuerde er aus dem Argument ausbrechen.

    .PARAMETER Distribution
        Name der WSL-Distribution.

    .PARAMETER ScriptPath
        Pfad des Skripts in WSL-Schreibweise, z. B. /mnt/c/Temp/update.sh.

    .EXAMPLE
        Format-WslBashArgument -Distribution 'Ubuntu' -ScriptPath '/mnt/c/Temp/update.sh'

    .OUTPUTS
        System.String mit den Argumenten fuer wsl.exe.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Distribution,

        [Parameter(Mandatory = $true)]
        [string]$ScriptPath
    )

    $distributionArgument = ConvertTo-ProcessArgumentString -Argument $Distribution
    $scriptArgument = ConvertTo-ProcessArgumentString -Argument $ScriptPath

    return "-d $distributionArgument -- bash $scriptArgument"
}

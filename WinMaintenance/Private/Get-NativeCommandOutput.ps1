function Get-NativeCommandOutput {
    <#
    .SYNOPSIS
        Fuehrt ein externes Werkzeug aus und liefert seine Ausgabe als Text.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fuehrt das Werkzeug aus und gibt
        Standardausgabe und Standardfehlerausgabe als Textzeilen zurueck.
        Fehlerausgaben (stderr) werden dabei in Text umgewandelt.

        Windows PowerShell 5.1 macht aus einer native stderr-Zeile bei
        $ErrorActionPreference='Stop' eine abbrechende Ausnahme. Waehrend des
        Aufrufs gilt deshalb 'Continue'. Der Exit-Code bleibt nach dem Aufruf
        in $LASTEXITCODE erhalten und ist massgeblich fuer die Bewertung.

        Mit -InputObject wird der Wert zusaetzlich ueber die Standardeingabe
        an das Werkzeug uebergeben (z. B. ein Passwort fuer 'sudo -S').

    .PARAMETER FilePath
        Name oder Pfad des auszufuehrenden Werkzeugs.

    .PARAMETER ArgumentList
        Argumente fuer das Werkzeug.

    .PARAMETER InputObject
        Optionaler Wert fuer die Standardeingabe des Werkzeugs.

    .EXAMPLE
        $output = Get-NativeCommandOutput -FilePath 'VBoxManage.exe' -ArgumentList @('--version')

    .EXAMPLE
        Get-NativeCommandOutput -FilePath 'wsl.exe' -ArgumentList @('-d', 'Ubuntu', '--', 'sudo', '-S', '-v') -InputObject $plain

    .OUTPUTS
        System.Object[]. Fehlerausgaben sind als Text enthalten.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [string[]]$ArgumentList = @(),

        [object]$InputObject
    )

    $previousErrorAction = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'

        if ($PSBoundParameters.ContainsKey('InputObject')) {
            return @($InputObject | & $FilePath @ArgumentList *>&1 | ForEach-Object {
                    if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.ToString() } else { $_ }
                })
        }

        return @(& $FilePath @ArgumentList *>&1 | ForEach-Object {
                if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.ToString() } else { $_ }
            })
    }
    finally {
        $ErrorActionPreference = $previousErrorAction
    }
}

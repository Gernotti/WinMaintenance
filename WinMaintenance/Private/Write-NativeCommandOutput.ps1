function Write-NativeCommandOutput {
    <#
    .SYNOPSIS
        Fuehrt ein externes Werkzeug aus und schreibt seine Ausgabe ins Log.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fuehrt das Werkzeug aus, wandelt
        Fehlerausgaben (stderr) in Text um und schreibt jede Zeile ueber
        Write-MaintenanceLogOutput in die Logdatei. Die Ausgabe wird dabei
        zeilenweise durchgereicht, nicht zwischengespeichert; lange Laeufe
        erscheinen also weiterhin fortlaufend im Log.

        Windows PowerShell 5.1 macht aus einer native stderr-Zeile bei
        $ErrorActionPreference='Stop' eine abbrechende Ausnahme. Waehrend des
        Aufrufs gilt deshalb 'Continue'; bewertet wird der Exit-Code des
        Werkzeugs ($LASTEXITCODE).

    .PARAMETER FilePath
        Name oder Pfad des auszufuehrenden Werkzeugs.

    .PARAMETER ArgumentList
        Argumente fuer das Werkzeug.

    .PARAMETER LogPath
        Zieldatei fuer die Ausgabe. Ohne Angabe die Tageslogdatei.

    .EXAMPLE
        Write-NativeCommandOutput -FilePath 'sfc' -ArgumentList @('/scannow')
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [string[]]$ArgumentList = @(),

        [string]$LogPath = $script:MaintenanceLogFile
    )

    $previousErrorAction = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $FilePath @ArgumentList *>&1 |
            ForEach-Object {
                if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.ToString() } else { $_ }
            } |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
    }
    finally {
        $ErrorActionPreference = $previousErrorAction
    }
}

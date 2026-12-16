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
        Zieldatei fuer die Ausgabe. Ohne Angabe die Logdatei.

    .PARAMETER PassThru
        Gibt die geschriebenen Zeilen zusaetzlich als String-Array zurueck.
        Der Aufrufer kann sie damit auswerten, ohne die Logausgabe zu
        unterdruecken.

    .PARAMETER OutputEncoding
        Optionale Konsolen-Codepage fuer die Dauer des Werkzeugaufrufs, z. B.
        UTF-8 fuer winget unter Windows PowerShell 5.1. Vorher und nach dem
        Aufruf bleibt die urspruengliche Codepage erhalten.

    .EXAMPLE
        Write-NativeCommandOutput -FilePath 'sfc' -ArgumentList @('/scannow')
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [string[]]$ArgumentList = @(),

        [string]$LogPath = $script:MaintenanceLogFile,

        # Gibt die geschriebenen Zeilen zusaetzlich als Objekte zurueck.
        # Die Logausgabe bleibt zeilenweise und fortlaufend.
        [switch]$PassThru,

        [System.Text.Encoding]$OutputEncoding
    )

    $previousErrorAction = $ErrorActionPreference
    $previousOutputEncoding = $null
    $outputEncodingChanged = $false
    if ($null -ne $OutputEncoding) {
        try {
            $previousOutputEncoding = [Console]::OutputEncoding
            [Console]::OutputEncoding = $OutputEncoding
            $outputEncodingChanged = $true
        }
        catch {
            Write-Verbose "Konsolen-Codepage konnte nicht umgestellt werden: $($_.Exception.Message)"
        }
    }

    $captured = New-Object System.Collections.Generic.List[string]
    try {
        $ErrorActionPreference = 'Continue'
        & $FilePath @ArgumentList *>&1 |
            ForEach-Object {
                if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.ToString() } else { $_ }
            } |
            ForEach-Object {
                $line = [string]$_
                $captured.Add($line)
                $line
            } |
            Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
    }
    finally {
        if ($outputEncodingChanged) {
            try {
                [Console]::OutputEncoding = $previousOutputEncoding
            }
            catch {
                Write-Verbose "Konsolen-Codepage konnte nicht wiederhergestellt werden: $($_.Exception.Message)"
            }
        }
        $ErrorActionPreference = $previousErrorAction
    }

    if ($PassThru) {
        return @($captured)
    }
}

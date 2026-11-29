function Get-MaintenanceChildScriptText {
    <#
    .SYNOPSIS
        Baut den Quelltext fuer einen Wartungs-Kindprozess.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Erzeugt das Skript fuer einen
        erhoehten oder de-elevierten Kindprozess: Modul importieren, Aufruf
        ausfuehren, Fehler als Markerzeile auf die Standardfehlerausgabe
        schreiben und mit dem Teil-Exit-Code des Schritts beenden
        ('MaintenanceExitCode' in den Ausnahmedaten, sonst 1).

        Dadurch bleibt die Information erhalten, welcher Teil eines Schritts
        gescheitert ist; der Elternprozess liest die Markerzeile mit
        'Get-MaintenanceFailureSummary'.

    .PARAMETER ManifestPath
        Pfad zum Modulmanifest.

    .PARAMETER Call
        Aufrufzeile(n) im Kindprozess, z. B.
        "Update-CliTool -SkipElevation -LogPath 'C:\...\log.txt'". Der Aufrufer
        muss die Werte selbst quoten; fuer neue Aufrufer ist die
        Parameter-Hashtable besser.

    .PARAMETER CommandName
        Name der aufzurufenden Funktion. Zusammen mit -Parameters wird die
        Aufrufzeile ueber Format-MaintenanceChildCall sicher gebaut.

    .PARAMETER Parameters
        Parameter-Hashtable fuer -CommandName. Zeichenketten, Schalter, Zahlen
        und Arrays werden von Format-MaintenanceChildCall korrekt serialisiert.

    .EXAMPLE
        Get-MaintenanceChildScriptText -ManifestPath 'C:\...\WinMaintenance.psd1' -Call 'Update-CliTool -LogPath ''x'''

    .EXAMPLE
        Get-MaintenanceChildScriptText -ManifestPath 'C:\...\WinMaintenance.psd1' -CommandName 'Update-CliTool' -Parameters @{ LogPath = 'x' }

    .OUTPUTS
        System.String
    #>
    [CmdletBinding(DefaultParameterSetName = 'Call')]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ManifestPath,

        [Parameter(Mandatory = $true, ParameterSetName = 'Call')]
        [string]$Call,

        [Parameter(Mandatory = $true, ParameterSetName = 'Command')]
        [string]$CommandName,

        [Parameter(ParameterSetName = 'Command')]
        [hashtable]$Parameters = @{}
    )

    if ($PSCmdlet.ParameterSetName -eq 'Command') {
        $Call = Format-MaintenanceChildCall -CommandName $CommandName -Parameters $Parameters
    }

    $escapedManifest = $ManifestPath.Replace("'", "''")
    $marker = Get-MaintenanceFailureMarker

    return @"
`$ErrorActionPreference = 'Stop'
Import-Module '$escapedManifest' -Force
try {
$Call
    exit 0
}
catch {
    `$childExitCode = 1
    if (`$null -ne `$_.Exception.Data -and `$_.Exception.Data.Contains('MaintenanceExitCode')) {
        `$childExitCode = [int]`$_.Exception.Data['MaintenanceExitCode']
    }
    [Console]::Error.WriteLine('$marker' + `$_.Exception.Message)
    if (-not [string]::IsNullOrWhiteSpace(`$_.ScriptStackTrace)) {
        [Console]::Error.WriteLine(`$_.ScriptStackTrace.Trim())
    }
    exit `$childExitCode
}
"@
}

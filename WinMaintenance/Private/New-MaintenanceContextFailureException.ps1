function New-MaintenanceContextFailureException {
    <#
    .SYNOPSIS
        Erzeugt die Ausnahme fuer einen gescheiterten Kindprozess.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest aus der Ausgabe des
        Kindprozesses die Markerzeile mit der eigentlichen Fehlermeldung und
        verpackt sie zusammen mit dem Teil-Exit-Code in eine Ausnahme. Fehlt
        die Markerzeile (z. B. Absturz des Kindprozesses), werden die letzten
        Zeilen der Ausgabe als Details angehaengt.

    .PARAMETER FunctionName
        Name des Ablaufs, z. B. 'CLI-Tool-Aktualisierung'.

    .PARAMETER ExitCode
        Exit-Code des Kindprozesses (Teil-Bitmaske).

    .PARAMETER ChildLog
        Ausgabedatei des Kindprozesses.

    .EXAMPLE
        throw (New-MaintenanceContextFailureException -FunctionName 'Conda-Update' -ExitCode $exitCode -ChildLog $childLog)

    .OUTPUTS
        System.Exception
    #>
    [CmdletBinding()]
    [OutputType([System.Exception])]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur ein Ausnahmeobjekt; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FunctionName,

        [Parameter(Mandatory = $true)]
        [int]$ExitCode,

        [string]$ChildLog
    )

    $summary = Get-MaintenanceFailureSummary -Path $ChildLog
    if ([string]::IsNullOrWhiteSpace($summary)) {
        $details = ''
        if (-not [string]::IsNullOrWhiteSpace($ChildLog) -and (Test-Path -LiteralPath $ChildLog)) {
            $details = ((Get-Content -LiteralPath $ChildLog -Tail 20 -ErrorAction SilentlyContinue) -join [Environment]::NewLine)
        }
        $summary = "$FunctionName ist im Benutzerkontext fehlgeschlagen (Exit-Code $ExitCode). $details"
    }

    return New-MaintenanceFailureException -Message $summary -ExitCode $ExitCode
}

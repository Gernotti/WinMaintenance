function Initialize-MaintenanceTempRoot {
    <#
    .SYNOPSIS
        Legt das temporaere Arbeitsverzeichnis des Wartungslaufs an.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Legt parallel zum Hauptskript,
        also neben WinMaintenance.json und WinMaintenance.secrets, das Verzeichnis
        'temp_WinMaintenance' an. Alle temporaeren Dateien des Laufs werden
        darin abgelegt und am Laufende vollstaendig entfernt.

        Laesst sich das Verzeichnis am Skriptort nicht anlegen oder
        beschreiben, wird 'temp_WinMaintenance' im systemeigenen
        Temp-Verzeichnis verwendet. Ist auch das nicht moeglich, bleibt
        das systemeigene Temp-Verzeichnis selbst die Basis (altes
        Verhalten). Der gewaehlte Pfad steht in WINMAINTENANCE_TEMP_ROOT
        und wird an Kindprozesse weitergegeben.

    .PARAMETER ScriptDirectory
        Verzeichnis des Hauptskripts (Scripts bzw. Deploy).

    .PARAMETER SystemTempDirectory
        Systemeigenes Temp-Verzeichnis fuer den Rueckfall; ohne Angabe
        [IO.Path]::GetTempPath(). Nur fuer Tests ueberschreibbar.

    .EXAMPLE
        Initialize-MaintenanceTempRoot -ScriptDirectory 'C:\WinMaintenance\Scripts'

    .OUTPUTS
        System.String (vollstaendiger Pfad des temporaeren Arbeitsverzeichnisses).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ScriptDirectory,

        [string]$SystemTempDirectory = [IO.Path]::GetTempPath()
    )

    $script:MaintenanceTempRootCreated = $false
    $candidates = New-Object System.Collections.Generic.List[string]
    $scriptCandidate = Join-Path $ScriptDirectory 'temp_WinMaintenance'
    $candidates.Add($scriptCandidate)

    $systemTemp = $SystemTempDirectory
    $systemCandidate = Join-Path $systemTemp 'temp_WinMaintenance'
    $duplicate = $false
    try {
        $duplicate = [string]::Equals(
            [IO.Path]::GetFullPath($systemCandidate).TrimEnd('\'),
            [IO.Path]::GetFullPath($scriptCandidate).TrimEnd('\'),
            [StringComparison]::OrdinalIgnoreCase)
    }
    catch {
        $duplicate = $false
    }
    if (-not (Test-Path -LiteralPath $systemTemp -PathType Container)) {
        try {
            New-Item -ItemType Directory -Path $systemTemp -Force -ErrorAction Stop | Out-Null
        }
        catch {
            Write-Verbose "System-Temp-Verzeichnis '$systemTemp' nicht anlegbar: $($_.Exception.Message)"
        }
    }
    if (-not $duplicate) {
        $candidates.Add($systemCandidate)
    }

    foreach ($candidate in $candidates) {
        try {
            $fullPath = [IO.Path]::GetFullPath($candidate)
            if (Test-Path -LiteralPath $fullPath) {
                Remove-Item -LiteralPath $fullPath -Recurse -Force -ErrorAction Stop
            }
            New-Item -ItemType Directory -Path $fullPath -Force -ErrorAction Stop | Out-Null
            $probePath = Join-Path $fullPath ('.schreibtest-' + [guid]::NewGuid().ToString('N'))
            [IO.File]::WriteAllText($probePath, 'ok')
            Remove-Item -LiteralPath $probePath -Force -ErrorAction Stop
            $script:MaintenanceTempRoot = $fullPath
            $script:MaintenanceTempRootCreated = $true
            $env:WINMAINTENANCE_TEMP_ROOT = $fullPath
            return $fullPath
        }
        catch {
            Write-Verbose "Temporaeres Arbeitsverzeichnis '$candidate' nicht verwendbar: $($_.Exception.Message)"
        }
    }

    # Letzter Rueckfall: das systemeigene Temp-Verzeichnis wie bisher.
    $script:MaintenanceTempRoot = $systemTemp
    $env:WINMAINTENANCE_TEMP_ROOT = $systemTemp
    return $systemTemp
}

function Resolve-SystemToolPath {
    <#
    .SYNOPSIS
        Loest ein Windows-Systemwerkzeug auf einen festen System32-Pfad auf.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liefert fuer ein Systemwerkzeug den
        absoluten Pfad unter '%SystemRoot%\System32' und umgeht damit die
        Aufloesung ueber den geerbten PATH. Ein manipulierter PATH kann so
        nicht auf eine fremde Binaerdatei zeigen. Fehlt die Datei unter
        System32, wird der uebergebene Name unveraendert zurueckgegeben; der
        Aufrufer verhaelt sich dann wie bisher.

        Eine Funktion oder ein Alias gleichen Namens hat Vorrang. Test-Harnesse
        shadowen die Werkzeuge als Funktionen und koennen weiterhin greifen,
        waehrend im Produktivlauf die feste Binaerdatei verwendet wird.

        Fehlt die Dateiendung, wird zusaetzlich '<Name>.exe' geprueft. Damit
        funktionieren die bestehenden kurzen Namen ('sfc', 'DISM', 'defrag')
        unveraendert.

    .PARAMETER Name
        Name des Werkzeugs, z. B. 'cleanmgr.exe', 'sfc', 'DISM' oder 'defrag'.

    .OUTPUTS
        System.String

    .EXAMPLE
        Resolve-SystemToolPath -Name 'defrag'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    # Funktion oder Alias gleichen Namens hat Vorrang (Test-Harnesse,
    # Profile). Eine Anwendung aus dem PATH wird dagegen nicht uebernommen.
    # Get-Command liefert bei mehrdeutigen Namen mehrere Treffer; gesucht ist
    # gezielt ein Nicht-Anwendungstreffer, unabhaengig von der Reihenfolge.
    $commands = @(Get-Command -Name $Name -ErrorAction SilentlyContinue)
    $shadow = $commands | Where-Object { $_.CommandType -ne 'Application' } | Select-Object -First 1
    if ($null -ne $shadow) {
        return $shadow.Name
    }

    if (-not [string]::IsNullOrWhiteSpace($env:SystemRoot)) {
        $system32 = Join-Path $env:SystemRoot 'System32'
        $candidates = @(Join-Path $system32 $Name)
        if ([string]::IsNullOrEmpty([IO.Path]::GetExtension($Name))) {
            $candidates += Join-Path $system32 ($Name + '.exe')
        }
        foreach ($candidate in $candidates) {
            if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                return $candidate
            }
        }
    }

    return $Name
}

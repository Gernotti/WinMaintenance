function Get-HeadlessConsoleAction {
    <#
    .SYNOPSIS
        Liefert Programm und Argumente fuer einen fensterlosen Kindprozess.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Bestimmt, wie ein PowerShell-Wrapper
        ohne sichtbares Fenster gestartet wird - unabhaengig davon, ob der
        Kindprozess erhoeht (Start-Process -Verb RunAs) oder im
        Benutzerkontext (temporaere Aufgabe) laeuft.

        'powershell.exe -WindowStyle Hidden' genuegt nicht: Ist Windows
        Terminal als Standardterminal eingerichtet, oeffnet Windows fuer den
        Kindprozess trotzdem ein leeres Terminalfenster und zeigt es im
        Vordergrund (gemessen am 14.11.2026: 44 Sekunden waehrend des
        Store-Schritts). 'conhost.exe --headless' startet die Konsole ohne
        Fenster; die Option gibt es ab Windows 10 Version 1809 (Build 17763).
        Aeltere Systeme erhalten weiterhin '-WindowStyle Hidden'. Dort ist
        Windows Terminal nicht als Standardterminal eingerichtet, sodass der
        Schalter das Fenster verbirgt.

        Der Exit-Code des Kindprozesses wird von conhost nicht weitergegeben
        (gemessen 16.11.2026: immer 0). Aufrufer lesen ihn deshalb aus der
        Markerdatei des Wrappers (siehe New-ContextCommandWrapper).

    .PARAMETER PowerShellPath
        Pfad der PowerShell, die den Wrapper ausfuehrt.

    .PARAMETER WrapperPath
        Pfad des Wrapper-Skripts (siehe New-ContextCommandWrapper).

    .PARAMETER ConHostPath
        Pfad von conhost.exe. Standard: System32 des laufenden Systems.

    .PARAMETER BuildNumber
        Buildnummer von Windows. Standard: laufendes System. Nur fuer Tests
        gedacht.

    .OUTPUTS
        PSCustomObject mit Path und Arguments.

    .EXAMPLE
        Get-HeadlessConsoleAction -PowerShellPath $ps -WrapperPath $wrapper
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$PowerShellPath,

        [Parameter(Mandatory = $true)]
        [string]$WrapperPath,

        [string]$ConHostPath = (Join-Path $env:SystemRoot 'System32\conhost.exe'),

        [int]$BuildNumber = [Environment]::OSVersion.Version.Build
    )

    $conHostAvailable = (
        $BuildNumber -ge 17763 -and
        -not [string]::IsNullOrWhiteSpace($ConHostPath) -and
        (Test-Path -LiteralPath $ConHostPath)
    )

    if ($conHostAvailable) {
        return [pscustomobject]@{
            Path = $ConHostPath
            Arguments = ('--headless "{0}" -NoProfile -ExecutionPolicy Bypass -File "{1}"' -f $PowerShellPath, $WrapperPath)
        }
    }

    return [pscustomobject]@{
        Path = $PowerShellPath
        Arguments = ('-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}"' -f $WrapperPath)
    }
}

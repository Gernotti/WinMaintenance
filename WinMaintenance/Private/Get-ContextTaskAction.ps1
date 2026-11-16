function Get-ContextTaskAction {
    <#
    .SYNOPSIS
        Liefert Programm und Argumente fuer den Kindprozess im Benutzerkontext.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Bestimmt, wie die temporaere Aufgabe
        den Wrapper im Benutzerkontext startet. Die Entscheidung zwischen
        'conhost.exe --headless' und 'powershell.exe -WindowStyle Hidden'
        trifft Get-HeadlessConsoleAction; dieselbe Logik gilt fuer erhoehte
        Kindprozesse (siehe Invoke-ElevatedCommand).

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
        Get-ContextTaskAction -PowerShellPath $ps -WrapperPath $wrapper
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

    return (Get-HeadlessConsoleAction -PowerShellPath $PowerShellPath -WrapperPath $WrapperPath `
            -ConHostPath $ConHostPath -BuildNumber $BuildNumber)
}

function Read-SteamLogDelta {
    <#
    .SYNOPSIS
        Liest neu angehaengte Zeilen einer Steam-Logdatei.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liefert den Text ab der zuletzt
        gelesenen Laenge. Wird die Datei gekuerzt oder ersetzt, wird der
        gesamte Inhalt geliefert. Eine fehlende Datei ergibt leeren Text.

    .PARAMETER Path
        Pfad der Logdatei.

    .PARAMETER Offset
        Anzahl bereits gelesener Zeichen.

    .EXAMPLE
        Read-SteamLogDelta -Path $log -Offset 1024

    .OUTPUTS
        PSCustomObject mit Text und Offset.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [long]$Offset = 0
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return [pscustomobject]@{ Text = ''; Offset = 0 }
    }

    $text = ''
    try {
        $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, $share)
        try {
            $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8, $true)
            try {
                $text = $reader.ReadToEnd()
            }
            finally {
                $reader.Dispose()
            }
        }
        finally {
            $stream.Dispose()
        }
    }
    catch {
        return [pscustomobject]@{ Text = ''; Offset = $Offset }
    }

    if ($text.Length -lt $Offset) {
        return [pscustomobject]@{ Text = $text; Offset = $text.Length }
    }
    if ($text.Length -eq $Offset) {
        return [pscustomobject]@{ Text = ''; Offset = $Offset }
    }

    return [pscustomobject]@{
        Text = $text.Substring([int]$Offset)
        Offset = $text.Length
    }
}

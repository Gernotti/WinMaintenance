function Read-MaintenanceNativeOutput {
    <#
    .SYNOPSIS
        Liest die umgeleitete Ausgabe eines externen Werkzeugs als Text.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Externe Werkzeuge schreiben ihre in
        eine Datei umgeleitete Ausgabe je nach Herkunft als UTF-8 oder in der
        ANSI-Codepage. 'Get-Content' dekodiert dagegen je Engine
        unterschiedlich (Windows PowerShell 5.1: ANSI, PowerShell 7: UTF-8)
        und erzeugt dann Zeichen wie 'f?r' statt 'fuer'.

        Die Datei wird deshalb byteweise gelesen und in dieser Reihenfolge
        dekodiert:

        - UTF-8-BOM, UTF-16-BOM (Little/Big Endian),
        - gueltiges UTF-8 ohne BOM,
        - andernfalls die ANSI-Codepage der aktuellen Kultur (z. B. 1252).

        Damit erhalten beide Engines dasselbe Ergebnis, unabhaengig von der
        Standardcodierung ihres Get-Content.

    .PARAMETER Path
        Pfad der Ausgabedatei. Eine fehlende Datei ergibt ''.

    .EXAMPLE
        Read-MaintenanceNativeOutput -Path 'C:\Users\Michael\AppData\Local\Temp\bleachbit.out'

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        return ''
    }

    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -eq 0) {
        return ''
    }

    if ($bytes.Length -ge 3 -and
        $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        return ([Text.UTF8Encoding]::new($false)).GetString($bytes, 3, $bytes.Length - 3)
    }

    if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
        return [Text.Encoding]::Unicode.GetString($bytes, 2, $bytes.Length - 2)
    }

    if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF) {
        return [Text.Encoding]::BigEndianUnicode.GetString($bytes, 2, $bytes.Length - 2)
    }

    try {
        # Striktes UTF-8: ungueltige Bytefolgen loesen hier eine Ausnahme aus,
        # damit der ANSI-Zweig greifen kann (Standard-UTF-8 wuerde ersetzen).
        return ([Text.UTF8Encoding]::new($false, $true)).GetString($bytes)
    }
    catch {
        $ansiCodePage = [Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage
        if ($ansiCodePage -le 0) {
            $ansiCodePage = 1252
        }
        return [Text.Encoding]::GetEncoding($ansiCodePage).GetString($bytes)
    }
}

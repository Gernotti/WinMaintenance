function Test-UserScriptPath {
    <#
    .SYNOPSIS
        Prueft den Pfad eines benutzereigenen Skripts.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Loest Umgebungsvariablen auf und
        prueft, ob die Datei als benutzereigenes Skript ausgefuehrt werden
        darf. Zulaessig sind absolute lokale Dateipfade mit einer bekannten
        Skriptendung; Verzeichnisse, Verknuepfungen und Platzhalter werden
        abgelehnt.

    .PARAMETER Path
        Zu pruefender Pfad, optional mit Umgebungsvariablen.

    .OUTPUTS
        PSCustomObject mit Valid, Path, Raw, Extension und Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Path = ''
    )

    $result = [pscustomobject]@{
        Valid = $false
        Path = ''
        Raw = ''
        Extension = ''
        Reason = ''
    }

    $rawText = [string]$Path
    if (-not [string]::IsNullOrWhiteSpace($rawText)) {
        $rawText = $rawText.Trim()
        if ($rawText.Length -ge 2 -and $rawText.StartsWith('"') -and $rawText.EndsWith('"')) {
            $rawText = $rawText.Substring(1, $rawText.Length - 2).Trim()
        }
    }
    $result.Raw = $rawText
    if ([string]::IsNullOrWhiteSpace($rawText)) {
        $result.Reason = 'leerer Pfad'
        return $result
    }
    if ($rawText -match '[*?]') {
        $result.Reason = 'Platzhalter sind nicht erlaubt'
        return $result
    }

    $expanded = [Environment]::ExpandEnvironmentVariables($rawText)
    if ($expanded -match '%[^%]+%') {
        $result.Reason = 'unbekannte Umgebungsvariable'
        return $result
    }
    if ($expanded -notmatch '^[A-Za-z]:[\\/]') {
        $result.Reason = 'kein absoluter lokaler Laufwerkspfad'
        return $result
    }
    try {
        $fullPath = [IO.Path]::GetFullPath($expanded)
    }
    catch {
        $result.Reason = 'Pfad nicht aufloesbar'
        return $result
    }

    $extension = [IO.Path]::GetExtension($fullPath).ToLowerInvariant()
    if ($extension -notin @('.ps1', '.cmd', '.bat', '.vbs', '.vbe', '.js', '.jse', '.wsf', '.wsh')) {
        $result.Reason = "nicht unterstuetzte Dateiendung '$extension'"
        return $result
    }

    if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
        $result.Reason = 'Datei nicht vorhanden'
        return $result
    }
    $item = Get-Item -LiteralPath $fullPath -Force -ErrorAction SilentlyContinue
    if ($null -eq $item -or $item -isnot [IO.FileInfo]) {
        $result.Reason = 'keine regulaere Datei'
        return $result
    }
    if ([bool]($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        $result.Reason = 'Verknuepfung ist nicht erlaubt'
        return $result
    }

    $result.Valid = $true
    $result.Path = $fullPath
    $result.Extension = $extension
    return $result
}

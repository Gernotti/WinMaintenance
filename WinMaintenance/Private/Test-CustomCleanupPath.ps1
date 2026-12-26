function Test-CustomCleanupPath {
    <#
    .SYNOPSIS
        Prueft einen benutzerdefinierten Bereinigungspfad.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Loest Umgebungsvariablen auf und
        prueft, ob der Pfad als Ziel fuer die benutzerdefinierte
        Datentraegerbereinigung zulaessig ist.

        Zulaessig sind nur absolute lokale Laufwerkspfade ohne Platzhalter.
        Laufwerkswurzeln, kritische Systembereiche, die Profil- und
        Benutzerordner selbst, das Modulverzeichnis und Pfade, die die
        laufende Logdatei enthalten, werden abgelehnt.

    .PARAMETER Path
        Zu pruefender Pfad, optional mit Umgebungsvariablen.

    .PARAMETER LogPath
        Logdatei des laufenden Laufs, die nicht im Zielbereich liegen darf.

    .OUTPUTS
        PSCustomObject mit Valid, Path, Raw und Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Path = '',

        [string]$LogPath = ''
    )

    $result = [pscustomobject]@{
        Valid = $false
        Path = ''
        Raw = ''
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
        $fullPath = [IO.Path]::GetFullPath($expanded).TrimEnd('\')
    }
    catch {
        $result.Reason = 'Pfad nicht aufloesbar'
        return $result
    }
    if ($fullPath -match '^[A-Za-z]:$' -or $fullPath -match '^[A-Za-z]:\\+$') {
        $result.Reason = 'Laufwerkswurzel ist nicht erlaubt'
        return $result
    }

    $testTarget = {
        param([string]$Candidate, [string]$Root, [switch]$IncludeChildren)
        if ([string]::IsNullOrWhiteSpace($Root)) { return $false }
        $normalizedRoot = ''
        try { $normalizedRoot = [IO.Path]::GetFullPath($Root).TrimEnd('\') } catch { return $false }
        if ([string]::IsNullOrWhiteSpace($normalizedRoot)) { return $false }
        if ([string]::Equals($Candidate, $normalizedRoot, [StringComparison]::OrdinalIgnoreCase)) { return $true }
        $candidatePrefix = $Candidate + '\'
        $rootPrefix = $normalizedRoot + '\'
        if ($Candidate.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            if ($IncludeChildren) { return $true }
            return $false
        }
        if ($normalizedRoot.StartsWith($candidatePrefix, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
        return $false
    }

    $criticalRoots = @(
        $env:SystemRoot,
        $env:ProgramFiles,
        ${env:ProgramFiles(x86)},
        $env:ProgramData,
        (Split-Path -Parent $PSScriptRoot)
    )
    foreach ($root in $criticalRoots) {
        if (& $testTarget $fullPath $root -IncludeChildren) {
            $result.Reason = 'geschuetzter System- oder Programmbereich'
            return $result
        }
    }

    $sensitiveRoots = @(
        $env:USERPROFILE,
        [Environment]::GetFolderPath('MyDocuments'),
        [Environment]::GetFolderPath('Desktop'),
        [Environment]::GetFolderPath('UserProfile'),
        (Join-Path $env:USERPROFILE 'Downloads'),
        (Join-Path $env:USERPROFILE 'Documents'),
        (Join-Path $env:USERPROFILE 'Desktop'),
        $env:APPDATA,
        $env:LOCALAPPDATA,
        $env:TEMP,
        $env:TMP
    )
    try {
        $currentDirectory = (Get-Location).ProviderPath
        if (-not [string]::IsNullOrWhiteSpace($currentDirectory)) { $sensitiveRoots += $currentDirectory }
    }
    catch {
        Write-Verbose "Aktuelles Verzeichnis nicht ermittelbar: $($_.Exception.Message)"
    }
    if (-not [string]::IsNullOrWhiteSpace($LogPath)) {
        $sensitiveRoots += $LogPath
    }
    elseif (-not [string]::IsNullOrWhiteSpace($script:MaintenanceLogFile)) {
        $sensitiveRoots += $script:MaintenanceLogFile
    }

    foreach ($root in $sensitiveRoots) {
        if (& $testTarget $fullPath $root) {
            $result.Reason = 'geschuetzter Benutzer-, Arbeits- oder Protokollbereich'
            return $result
        }
    }

    $result.Valid = $true
    $result.Path = $fullPath
    return $result
}

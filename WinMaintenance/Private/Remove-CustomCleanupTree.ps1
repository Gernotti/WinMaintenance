function Remove-CustomCleanupTree {
    <#
    .SYNOPSIS
        Entfernt einen benutzerdefinierten Bereinigungspfad mit Schutzregeln.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Entfernt Dateien und Verzeichnisse
        unterhalb des angegebenen Pfads sowie den Pfad selbst. Eintraege, die
        in den letzten zehn Minuten geaendert wurden, bleiben samt Inhalt
        erhalten. Gesperrte Eintraege und Verknuepfungen werden uebersprungen;
        Verknuepfungen werden nicht betreten und nicht entfernt.

        Mit -EmptyOnly wird der Pfad nur entfernt, wenn er leer ist oder nur
        Verzeichnisverwaltungsdateien (siehe Get-CustomCleanupMetadataFileName)
        enthaelt. Andernfalls bleibt er unveraendert und wird als nicht leer
        gezaehlt.

    .PARAMETER Path
        Aufgeloester, absoluter Pfad.

    .PARAMETER RecentCutoff
        Zeitgrenze fuer die 10-Minuten-Regel. Eintraege ab diesem Zeitpunkt
        gelten als frisch und bleiben erhalten.

    .PARAMETER EmptyOnly
        Entfernt den Pfad nur, wenn er leer ist oder ausschliesslich
        Verzeichnisverwaltungsdateien enthaelt.

    .OUTPUTS
        PSCustomObject mit RemovedFiles, RemovedDirectories, SkippedRecent,
        SkippedInUse, SkippedLinks, SkippedNotEmpty, Failed und FreedBytes.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [datetime]$RecentCutoff,

        [switch]$EmptyOnly
    )

    $stats = [pscustomobject]@{
        RemovedFiles = 0
        RemovedDirectories = 0
        SkippedRecent = 0
        SkippedInUse = 0
        SkippedLinks = 0
        SkippedNotEmpty = 0
        Failed = 0
        FreedBytes = [long]0
    }

    $cutoff = $RecentCutoff
    $removeEntry = $null
    $removeEntry = {
        param([IO.FileSystemInfo]$Entry)

        if ([bool]($Entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $stats.SkippedLinks++
            return $false
        }

        if ($Entry.LastWriteTime -ge $cutoff) {
            $stats.SkippedRecent++
            return $false
        }

        if ($Entry -is [IO.DirectoryInfo]) {
            $children = $null
            try {
                $children = @(Get-ChildItem -LiteralPath $Entry.FullName -Force -ErrorAction Stop)
            }
            catch {
                $stats.Failed++
                Write-Verbose "Verzeichnis '$($Entry.FullName)' nicht lesbar: $($_.Exception.Message)"
                return $false
            }

            $allRemoved = $true
            foreach ($child in $children) {
                if (-not (& $removeEntry $child)) {
                    $allRemoved = $false
                }
            }
            if (-not $allRemoved) {
                return $false
            }

            try {
                [IO.File]::SetAttributes($Entry.FullName, [IO.FileAttributes]::Normal)
                [IO.Directory]::Delete($Entry.FullName, $false)
                $stats.RemovedDirectories++
                return $true
            }
            catch {
                $stats.SkippedInUse++
                Write-Verbose "Verzeichnis '$($Entry.FullName)' bleibt erhalten: $($_.Exception.Message)"
                return $false
            }
        }

        try {
            $size = [long]$Entry.Length
            [IO.File]::SetAttributes($Entry.FullName, [IO.FileAttributes]::Normal)
            [IO.File]::Delete($Entry.FullName)
            $stats.RemovedFiles++
            $stats.FreedBytes += $size
            return $true
        }
        catch {
            $stats.SkippedInUse++
            Write-Verbose "Datei '$($Entry.FullName)' bleibt erhalten: $($_.Exception.Message)"
            return $false
        }
    }

    $rootItem = $null
    try {
        $rootItem = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    }
    catch {
        $stats.Failed++
        Write-Verbose "Pfad '$Path' nicht lesbar: $($_.Exception.Message)"
        return $stats
    }

    if ($EmptyOnly) {
        if ($rootItem -isnot [IO.DirectoryInfo]) {
            $stats.Failed++
            return $stats
        }
        if ([bool]($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $stats.SkippedLinks++
            return $stats
        }
        if ($rootItem.LastWriteTime -ge $cutoff) {
            $stats.SkippedRecent++
            return $stats
        }

        $children = $null
        try {
            $children = @(Get-ChildItem -LiteralPath $rootItem.FullName -Force -ErrorAction Stop)
        }
        catch {
            $stats.Failed++
            Write-Verbose "Verzeichnis '$($rootItem.FullName)' nicht lesbar: $($_.Exception.Message)"
            return $stats
        }

        $metadataNames = @(Get-CustomCleanupMetadataFileName)
        $metadataFiles = @()
        foreach ($child in $children) {
            if ($child -isnot [IO.FileInfo]) {
                $stats.SkippedNotEmpty++
                return $stats
            }
            if ([bool]($child.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                $stats.SkippedNotEmpty++
                return $stats
            }
            $allowed = $false
            foreach ($name in $metadataNames) {
                if ([string]::Equals($child.Name, $name, [StringComparison]::OrdinalIgnoreCase)) {
                    $allowed = $true
                    break
                }
            }
            if (-not $allowed) {
                $stats.SkippedNotEmpty++
                return $stats
            }
            $metadataFiles += $child
        }

        foreach ($file in $metadataFiles) {
            if ($file.LastWriteTime -ge $cutoff) {
                $stats.SkippedRecent++
                return $stats
            }
        }

        foreach ($file in $metadataFiles) {
            try {
                $size = [long]$file.Length
                [IO.File]::SetAttributes($file.FullName, [IO.FileAttributes]::Normal)
                [IO.File]::Delete($file.FullName)
                $stats.RemovedFiles++
                $stats.FreedBytes += $size
            }
            catch {
                $stats.SkippedInUse++
                Write-Verbose "Datei '$($file.FullName)' bleibt erhalten: $($_.Exception.Message)"
                return $stats
            }
        }

        try {
            [IO.File]::SetAttributes($rootItem.FullName, [IO.FileAttributes]::Normal)
            [IO.Directory]::Delete($rootItem.FullName, $false)
            $stats.RemovedDirectories++
        }
        catch {
            $stats.SkippedInUse++
            Write-Verbose "Verzeichnis '$($rootItem.FullName)' bleibt erhalten: $($_.Exception.Message)"
        }
        return $stats
    }

    $null = & $removeEntry $rootItem
    return $stats
}

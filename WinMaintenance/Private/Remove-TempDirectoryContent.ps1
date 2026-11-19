function Remove-TempDirectoryContent {
    <#
    .SYNOPSIS
        Loescht den Inhalt eines Verzeichnisses oder eine einzelne Datei.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Entfernt rekursiv alle Dateien und
        Unterverzeichnisse unterhalb des angegebenen Pfads; das Verzeichnis
        selbst bleibt bestehen. Wird ein Dateipfad uebergeben (z. B.
        MEMORY.DMP), wird nur diese Datei geloescht.

        Gesperrte oder gerade verwendete Eintraege werden uebersprungen und
        gezaehlt. Die Funktion wirft deshalb keine Ausnahme, wenn einzelne
        Eintraege nicht geloescht werden koennen.

        Verknuepfungen (Junctions, Symlinks) werden nur als Verknuepfung
        entfernt, nicht deren Ziel.

    .PARAMETER Path
        Verzeichnis, dessen Inhalt geleert wird, oder zu loeschende Datei.

    .PARAMETER ExcludeName
        Optionale Namensmuster (Platzhalter wie remoteIpMoProxy_* sind
        erlaubt). Passende Dateien und Verzeichnisse bleiben samt Inhalt
        erhalten und werden nicht gezaehlt. Damit bleiben temporaere Ordner
        des laufenden Prozesses unangetastet.

    .EXAMPLE
        Remove-TempDirectoryContent -Path 'C:\Windows\Temp'

    .EXAMPLE
        Remove-TempDirectoryContent -Path $env:TEMP -ExcludeName 'remoteIpMoProxy_*'

    .OUTPUTS
        PSCustomObject mit DeletedFiles, DeletedDirectories, SkippedItems und
        FreedBytes.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [string[]]$ExcludeName = @()
    )

    $stats = [pscustomobject]@{
        DeletedFiles = 0
        DeletedDirectories = 0
        SkippedItems = 0
        FreedBytes = [long]0
    }

    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $leafName = Split-Path -Path $Path -Leaf
        foreach ($pattern in $ExcludeName) {
            if ($leafName -like $pattern) {
                return $stats
            }
        }

        try {
            $size = [long](Get-Item -LiteralPath $Path -Force -ErrorAction Stop).Length
            [IO.File]::SetAttributes($Path, [IO.FileAttributes]::Normal)
            [IO.File]::Delete($Path)
            $stats.DeletedFiles++
            $stats.FreedBytes += $size
        }
        catch {
            $stats.SkippedItems++
        }

        return $stats
    }

    $removeTree = {
        param([string]$Root)

        $children = @(Get-ChildItem -LiteralPath $Root -Force -ErrorAction SilentlyContinue)
        foreach ($child in $children) {
            $excluded = $false
            foreach ($pattern in $ExcludeName) {
                if ($child.Name -like $pattern) {
                    $excluded = $true
                    break
                }
            }
            if ($excluded) {
                continue
            }

            if ($child.PSIsContainer) {
                $isReparsePoint = [bool]($child.Attributes -band [IO.FileAttributes]::ReparsePoint)
                if (-not $isReparsePoint) {
                    & $removeTree $child.FullName
                }

                try {
                    [IO.Directory]::Delete($child.FullName, $false)
                    $stats.DeletedDirectories++
                }
                catch {
                    $stats.SkippedItems++
                }
            }
            else {
                try {
                    $size = [long]$child.Length
                    [IO.File]::SetAttributes($child.FullName, [IO.FileAttributes]::Normal)
                    [IO.File]::Delete($child.FullName)
                    $stats.DeletedFiles++
                    $stats.FreedBytes += $size
                }
                catch {
                    $stats.SkippedItems++
                }
            }
        }
    }

    & $removeTree $Path

    return $stats
}

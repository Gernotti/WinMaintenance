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

    .EXAMPLE
        Remove-TempDirectoryContent -Path 'C:\Windows\Temp'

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
        [string]$Path
    )

    $stats = [pscustomobject]@{
        DeletedFiles = 0
        DeletedDirectories = 0
        SkippedItems = 0
        FreedBytes = [long]0
    }

    if (Test-Path -LiteralPath $Path -PathType Leaf) {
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

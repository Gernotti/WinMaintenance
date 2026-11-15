function Get-ArtCraftDefinition {
    <#
    .SYNOPSIS
        Liefert die bekannten Anwendungen des ArtCraft-Launchers.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Jeder Eintrag verbindet den
        Anzeigenamen aus der Windows-Deinstallationsliste mit dem
        GitHub-Repository, aus dem der Launcher die MSI-Pakete bezieht.
        'Update-ArtCraftApplication' aktualisiert nur Eintraege, die auf dem
        System installiert sind.

        Erweiterung: Fuer eine weitere Launcher-Anwendung genuegt ein
        zusaetzlicher Eintrag in der Liste unten. Die Namen entsprechen den
        Anzeigenamen der Deinstallationseintraege (DisplayName). Ohne Angabe
        von 'Installer' wird ein Windows-Installer-Paket (MSI) erwartet;
        'Installer = Nsis' kennzeichnet das NSIS-Setup einer
        Benutzerinstallation (ArtCraft selbst).

    .EXAMPLE
        Get-ArtCraftDefinition

    .OUTPUTS
        PSCustomObject[] mit den Eigenschaften Name, Id, Repo, ProcessName,
        Kind und Installer (optional; ohne Angabe MSI).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    @(
        [pscustomobject]@{ Name = 'CADCraft'; Id = 'cadcraft'; Repo = 'storytold/cadcraft'; ProcessName = 'cadcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'Craft Anything'; Id = 'craft-anything'; Repo = 'storytold/craft-anything'; ProcessName = 'craft-anything'; Kind = 'App' },
        [pscustomobject]@{ Name = 'EffectCraft'; Id = 'effectcraft'; Repo = 'storytold/effectcraft'; ProcessName = 'effectcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'FigCraft'; Id = 'figcraft'; Repo = 'storytold/figcraft'; ProcessName = 'figcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'FilmCraft'; Id = 'filmcraft'; Repo = 'storytold/filmcraft'; ProcessName = 'filmcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'PdfCraft'; Id = 'pdfcraft'; Repo = 'storytold/pdfcraft'; ProcessName = 'pdfcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'SolidCraft'; Id = 'solidcraft'; Repo = 'tangency-labs/solidcraft'; ProcessName = 'solidcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'SoundCraft'; Id = 'soundcraft'; Repo = 'storytold/soundcraft'; ProcessName = 'soundcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'VectorCraft'; Id = 'vectorcraft'; Repo = 'storytold/vectorcraft'; ProcessName = 'vectorcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'LightCraft'; Id = 'lightcraft'; Repo = 'storytold/lightcraft'; ProcessName = 'lightcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'AniCraft'; Id = 'anicraft'; Repo = 'storytold/anicraft'; ProcessName = 'anicraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'DesignCraft'; Id = 'designcraft'; Repo = 'storytold/designcraft'; ProcessName = 'designcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'WordCraft'; Id = 'wordcraft'; Repo = 'storytold/wordcraft'; ProcessName = 'wordcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'DeckCraft'; Id = 'deckcraft'; Repo = 'storytold/deckcraft'; ProcessName = 'deckcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'GridCraft'; Id = 'gridcraft'; Repo = 'storytold/gridcraft'; ProcessName = 'gridcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'TextureCraft'; Id = 'texturecraft'; Repo = 'storytold/texturecraft'; ProcessName = 'texturecraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'MaterialCraft'; Id = 'materialcraft'; Repo = 'storytold/materialcraft'; ProcessName = 'materialcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'PhotoCraft'; Id = 'photocraft'; Repo = 'storytold/photocraft'; ProcessName = 'photocraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'MailCraft'; Id = 'mailcraft'; Repo = 'UCS-Care-Group/mailcraft'; ProcessName = 'mailcraft'; Kind = 'App' },
        [pscustomobject]@{ Name = 'ArtCraft'; Id = 'artcraft'; Repo = 'storytold/artcraft'; ProcessName = 'artcraft'; Kind = 'App'; Installer = 'Nsis' },
        [pscustomobject]@{ Name = 'ArtCraft Launcher'; Id = 'artcraft-launcher'; Repo = 'storytold/craft-launcher'; ProcessName = 'artcraft-launcher'; Kind = 'Launcher' }
    )
}

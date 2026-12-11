function Format-MaintenanceProgressStatus {
    <#
    .SYNOPSIS
        Setzt den Text im Fortschrittsbalken linksbuendig und die Beschreibung rechtsbuendig.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Bildet den Statustext, den
        'Write-Progress' im ANSI-Balken (PowerShell 7, Ansicht 'Minimal')
        anzeigt: Der linke Teil (Prozent, Schritt- oder Unterpunktnummer)
        beginnt am linken Balkenrand, die Beschreibung endet am rechten
        Balkenrand. Zwischen beiden steht eine Auffuellung aus Leerzeichen.

        Ist die Beschreibung zu lang, wird sie mit '...' gekuerzt; der linke
        Teil bleibt vollstaendig. Bei Width 0 entfaellt die Auffuellung, dann
        werden beide Teile nur aneinandergehaengt (klassische Ansicht).

    .PARAMETER Label
        Linker Teil des Statustexts, z. B. ' ca. 31%  |  Schritt 6/19: '.

    .PARAMETER Description
        Rechtsbuendiger Teil, z. B. 'Bloatware deinstallieren '.

    .PARAMETER Width
        Verfuegbare Breite in Zeichen. 0 oder kleiner schaltet die
        Rechtsausrichtung ab.

    .EXAMPLE
        Format-MaintenanceProgressStatus -Label ' ca. 31%  |  Schritt 6/19: ' -Description 'Bloatware deinstallieren ' -Width 60

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$Label = '',

        [string]$Description = '',

        [int]$Width = 0
    )

    if ($Width -le 0) {
        return ($Label + $Description)
    }

    $availableForDescription = $Width - $Label.Length
    if ($availableForDescription -le 0) {
        if ($Label.Length -gt $Width) {
            return $Label.Substring(0, $Width)
        }
        return $Label
    }

    if ($Description.Length -gt $availableForDescription) {
        if ($availableForDescription -le 3) {
            $Description = ''
        }
        else {
            $Description = $Description.Substring(0, $availableForDescription - 3) + '...'
        }
    }

    $padding = $Width - $Label.Length - $Description.Length
    if ($padding -lt 0) {
        $padding = 0
    }
    return ($Label + (' ' * $padding) + $Description)
}

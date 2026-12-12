function Update-MaintenanceProgressSubStep {
    <#
    .SYNOPSIS
        Zieht abgeschlossene Unterabschnitte aus der laufenden Logdatei nach.

    .DESCRIPTION
        Interne Hilfsfunktion. Liest die seit dem Schrittstart neu
        geschriebenen Zeilen der Tageslogdatei und erkennt Abschlussmarker
        der Form '=== <Name> erledigt|gescheitert|uebersprungen|abgebrochen ... ==='.
        Ist der Name ein bekannter Unterabschnitt des aktuellen Schritts,
        erhoeht sich dessen erreichter Zeitanteil um den historischen Anteil.
        Der Anteil bleibt monoton und wird auf 0,99 begrenzt.

        Die Funktion arbeitet mit einem fortgeschriebenen Byte-Offset und
        puffert eine angebrochene letzte Zeile, bis sie vollstaendig ist.

    .PARAMETER State
        Fortschrittszustand mit StepSubSteps, CompletedSubSteps,
        StepCompletedShare, StepLogOffset und StepPartialLine.

    .PARAMETER LogPath
        Tageslogdatei des laufenden Laufs.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Reine Aktualisierung des Fortschrittszustands im Speicher; keine Systemaenderung.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [psobject]$State,

        [string]$LogPath
    )

    if ($null -eq $State.StepSubSteps -or $State.StepSubSteps.Count -eq 0) {
        return
    }
    if ([string]::IsNullOrWhiteSpace($LogPath) -or -not (Test-Path -LiteralPath $LogPath)) {
        return
    }

    $offset = [long]$State.StepLogOffset
    if ($offset -lt 0) {
        $offset = 0
    }
    $partial = [string]$State.StepPartialLine

    $stream = $null
    $reader = $null
    $text = ''
    try {
        $stream = [IO.File]::Open($LogPath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        if ($offset -gt $stream.Length) {
            $offset = 0
        }
        $null = $stream.Seek($offset, [IO.SeekOrigin]::Begin)
        $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8, $true, 4096, $true)
        $text = $reader.ReadToEnd()
    }
    catch {
        return
    }
    finally {
        if ($null -ne $reader) {
            $reader.Dispose()
        }
        if ($null -ne $stream) {
            $stream.Dispose()
        }
    }

    if ([string]::IsNullOrEmpty($text)) {
        return
    }

    # Offset auf den Anfang der letzten, eventuell angebrochenen Zeile setzen.
    $readBytes = [Text.Encoding]::UTF8.GetByteCount($text)
    $combined = $partial + $text
    $parts = $combined -split "`r?`n"
    if ($parts.Count -le 1) {
        $State.StepPartialLine = $combined
        $State.StepLogOffset = [long]$offset + $readBytes
        return
    }

    $completeLines = @($parts[0..($parts.Count - 2)])
    $State.StepPartialLine = [string]$parts[-1]
    $partialBytes = [Text.Encoding]::UTF8.GetByteCount($State.StepPartialLine)
    $State.StepLogOffset = [long]$offset + $readBytes - $partialBytes
    if ($State.StepLogOffset -lt 0) {
        $State.StepLogOffset = 0
    }

    # Alle Statusarten duerfen eine Dauer tragen. Frueher akzeptierte das
    # Muster 'nach <Dauer>' nur bei 'erledigt'; dadurch blieben
    # '=== NVIDIA App uebersprungen nach 00:00:00.9 | ... ===' und
    # 'gescheitert nach ...' unerkannt und der Unterpunktbalken hing fest.
    $endPattern = '^=== (?<name>.+?) (?:erledigt|uebersprungen|gescheitert|abgebrochen)(?: nach \d+:\d{2}:\d{2}(?:[.,]\d+)?)? \| '
    foreach ($line in $completeLines) {
        $match = [regex]::Match([string]$line, $endPattern)
        if (-not $match.Success) {
            continue
        }
        $name = $match.Groups['name'].Value

        # Abschluss des Hauptschritts beendet alle noch offenen Unterpunkte.
        # Das ist der Rueckfall fuer Funktionen, die einzelne Teilschritte
        # nicht protokollieren (z. B. frueher Abbruch oder Skip); der Balken
        # bleibt so nicht auf einem offenen Eintrag stehen.
        if ($name -eq $State.StepName) {
            foreach ($subStepKey in @($State.StepSubSteps.Keys)) {
                $State.CompletedSubSteps[$subStepKey] = $true
            }
            $State.StepCompletedShare = 0.99
            continue
        }

        if (-not $State.StepSubSteps.Contains($name)) {
            continue
        }
        if ($State.CompletedSubSteps.ContainsKey($name)) {
            continue
        }

        $State.CompletedSubSteps[$name] = $true
        $sum = 0.0
        foreach ($key in @($State.StepSubSteps.Keys)) {
            if ($State.CompletedSubSteps.ContainsKey($key)) {
                $sum += [double]$State.StepSubSteps[$key]
            }
        }
        $State.StepCompletedShare = [math]::Min([math]::Max($sum, 0), 0.99)
    }
}

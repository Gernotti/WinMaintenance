function Write-MaintenanceLogOutput {
    <#
    .SYNOPSIS
        Haengt Pipeline-Ausgaben bereinigt als UTF-8 an die Logdatei an.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Schreibt jedes Pipeline-Objekt als
        Textzeile in die Logdatei und reicht das Objekt unveraendert weiter.
        Die Datei wird als UTF-8 mit BOM angelegt; weitere Ausgaben werden
        ohne erneutes BOM angehaengt.

        Vor dem Schreiben werden ANSI-Steuersequenzen (Farben/Formatierung),
        NUL-Zeichen und Fortschrittsbalken (z. B. von DISM) entfernt sowie
        aufeinanderfolgende Leerzeilen zusammengefasst.

        Fortschrittszeilen werden zusaetzlich an 'Write-MaintenanceProgress'
        gemeldet, damit die Anzeige waehrend des Laufs mitwandert; in die
        Logdatei kommt nur der hoechste Wert (bzw. nichts, wenn 100 % erreicht
        wurde). Fortschrittszeilen von Chocolatey ('Progress: ...') treten in
        Bloecken auf; je Block bleibt nur die letzte Zeile (hoechster Stand).

        Spinner-/Fortschritts-Frames, die dieselbe Zeile per Wagenruecklauf
        oder ANSI-Cursorsteuerung (Spalte 1, Zeile loeschen) ueberschreiben,
        werden getrennt. Je physischer Zeile bleibt nur der letzte sichtbare
        Stand; Zwischenstaende landen nicht im Log.

    .PARAMETER InputObject
        Das zu protokollierende Pipeline-Objekt.

    .PARAMETER LogPath
        Zieldatei. Ohne Angabe wird die Tageslogdatei des Moduls verwendet.

    .PARAMETER CollapseConsecutiveDuplicates
        Schreibt aufeinanderfolgende inhaltsgleiche Zeilen nur einmal. Das
        betrifft Werkzeugausgaben, die dieselbe Meldung doppelt liefern (z. B.
        PSWindowsUpdate mit zwei identischen BITS-Warnungen). Zeilen, die
        durch anderen Text getrennt sind, bleiben unangetastet - zwei
        gleichlautende Funde mit unterschiedlicher Bedeutung gehen also
        nicht verloren.

    .EXAMPLE
        'Meldung' | Write-MaintenanceLogOutput
    #>
    [CmdletBinding()]
    param(
        [Parameter(ValueFromPipeline = $true)]
        $InputObject,

        [string]$LogPath = $script:MaintenanceLogFile,

        [switch]$CollapseConsecutiveDuplicates
    )

    begin {
        $encoding = New-Object Text.UTF8Encoding($true)
        $hasWrittenLine = $false
        $pendingBlank = $false
        # Zuletzt geschriebene inhaltstragende Zeile (nur fuer
        # -CollapseConsecutiveDuplicates).
        $lastWrittenLine = $null
        $maxPercent = -1
        $hasPercentLine = $false
        # Letzte Zeile eines laufenden 'Progress:'-Blocks (Chocolatey).
        $pendingProgressLine = $null
        # ANSI-Steuersequenzen: CSI (ESC [ Parameter ... Endzeichen) und
        # OSC (ESC ] ... BEL bzw. ESC \), z. B. Hyperlinks von CLI-Tools.
        $csiPattern = [string][char]27 + '\[[0-9;?]*[ -/]*[@-~]'
        $oscPattern = [string][char]27 + '\][^\x07\x1b]*(?:\x07|\x1b\\)'
        # Cursorsteuerung, die dieselbe Zeile ueberschreibt (Spalte 1, Zeile
        # loeschen). Sie wirkt wie ein Wagenruecklauf: Die Frames eines
        # Fortschritts-Spinners stehen sonst aneinandergeklebt in einer Zeile.
        $cursorPattern = [string][char]27 + '\[[0-9;?]*[GdK]'
        $frameSeparator = [string][char]31
        $frameSplitPattern = [regex]::Escape($frameSeparator) + '|\r'
    }

    process {
        if ($null -eq $InputObject) {
            return
        }

        if ($InputObject -is [string]) {
            $rawText = $InputObject
        }
        else {
            $rawText = ($InputObject | Out-String -Width 4096)
        }

        $rawText = $rawText.Replace(([char]0).ToString(), '')
        $rawText = $rawText -replace $cursorPattern, $frameSeparator

        # Fortschritts-Frames: Ein Wagenruecklauf oder eine Cursorsteuerung
        # ueberschreibt die Zeile. Fuer das Log zaehlt nur der letzte
        # sichtbare Stand; Zwischenstaende wuerden die Datei fluten.
        $physicalLines = $rawText -split "`r`n|`n"
        $lines = foreach ($physicalLine in $physicalLines) {
            if ($physicalLine.IndexOf($frameSeparator) -ge 0 -or $physicalLine.IndexOf([char]13) -ge 0) {
                $lastFrame = $physicalLine -split $frameSplitPattern |
                    Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
                    Select-Object -Last 1
                if ($null -eq $lastFrame) { '' } else { $lastFrame }
            }
            else {
                $physicalLine
            }
        }

        foreach ($line in $lines) {
            # Farb-/Formatierungssequenzen entfernen (z. B. "[90m" vor "T").
            $line = $line -replace $csiPattern, '' -replace $oscPattern, ''

            # Chocolatey-Fortschritt: zusammenhaengende 'Progress:'-Zeilen zu
            # einer Zeile zusammenfassen; es bleibt die letzte (= hoechster Stand).
            if ($line -match '^\s*Progress:') {
                $pendingProgressLine = $line
                continue
            }

            if ($null -ne $pendingProgressLine) {
                if ($pendingBlank) {
                    [IO.File]::AppendAllText($LogPath, [Environment]::NewLine, $encoding)
                    $pendingBlank = $false
                }
                [IO.File]::AppendAllText($LogPath, $pendingProgressLine + [Environment]::NewLine, $encoding)
                $hasWrittenLine = $true
                $lastWrittenLine = $pendingProgressLine
                $pendingProgressLine = $null
            }

            # Fortschrittszeilen erkennen: Balken von DISM ("[===  10.0%  ]")
            # sowie Textzeilen wie "Ueberpruefung 31 % abgeschlossen." von SFC.
            $percent = -1
            if ($line -match '^\s*\[[=\s]*(\d+(?:[.,]\d+)?)\s*%') {
                $percent = [int][math]::Round([double]::Parse($Matches[1].Replace(',', '.'), [Globalization.CultureInfo]::InvariantCulture))
            }
            elseif ($line -match '(\d+)\s*%\s*(?:abgeschlossen|complete)\b') {
                $percent = [int]$Matches[1]
            }

            if ($percent -ge 0) {
                if ($percent -gt $maxPercent) {
                    $maxPercent = $percent
                }
                $hasPercentLine = $true
                # Live-Anzeige aktualisieren, aber nur mit dem hoechsten Stand.
                Write-MaintenanceProgress -StepPercent $percent
                continue
            }

            if ([string]::IsNullOrWhiteSpace($line)) {
                if ($hasWrittenLine) {
                    $pendingBlank = $true
                }
                continue
            }

            if ($pendingBlank) {
                [IO.File]::AppendAllText($LogPath, [Environment]::NewLine, $encoding)
                $pendingBlank = $false
            }

            # Doppelte Werkzeugmeldung direkt hintereinander nur einmal
            # protokollieren (z. B. zweimal dieselbe BITS-Warnung).
            if ($CollapseConsecutiveDuplicates -and $line -ceq $lastWrittenLine) {
                continue
            }

            [IO.File]::AppendAllText($LogPath, $line + [Environment]::NewLine, $encoding)
            $hasWrittenLine = $true
            $lastWrittenLine = $line
        }

        $InputObject
    }

    end {
        if ($null -ne $pendingProgressLine) {
            if ($pendingBlank) {
                [IO.File]::AppendAllText($LogPath, [Environment]::NewLine, $encoding)
                $pendingBlank = $false
            }
            [IO.File]::AppendAllText($LogPath, $pendingProgressLine + [Environment]::NewLine, $encoding)
            $hasWrittenLine = $true
            $pendingProgressLine = $null
        }

        if ($hasPercentLine -and $maxPercent -ge 0 -and $maxPercent -lt 100) {
            $percentLine = "Überprüfung $maxPercent % abgeschlossen."
            if ($pendingBlank) {
                [IO.File]::AppendAllText($LogPath, [Environment]::NewLine, $encoding)
                $pendingBlank = $false
            }
            [IO.File]::AppendAllText($LogPath, $percentLine + [Environment]::NewLine, $encoding)
            $hasWrittenLine = $true
        }
    }
}

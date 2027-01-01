# Pester-Tests fuer die Zeichenbausteine und den Bildaufbau der TUI.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Anlass: Beim Auslagern der Zustandslogik nach TUI.State.ps1 waren die
# Zeichenfunktionen (New-Seg, New-Row, New-SegmentRow, Write-TuiScreen) verloren
# gegangen. Die TUI lief weiter, zeichnete aber nichts. Diese Tests sichern
# den Bildaufbau ohne Terminal und pruefen, dass TUI.ps1 nur Funktionen
# aufruft, die auch wirklich definiert sind.

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    . (Join-Path $repoRoot 'TUI\TUI.State.ps1')

    . (Join-Path $repoRoot 'TUI\TUI.Render.ps1')

    function global:Get-RowText {
        param($Row)
        return (@($Row.segments) | ForEach-Object { $_.text }) -join ''
    }

    function global:Get-ScreenText {
        param([object[]]$Rows)
        return (@($Rows) | ForEach-Object { Get-RowText $_ }) -join "`n"
    }
}

Describe 'TUI-Rendering: Bausteine' {

    It 'erzeugt ein Segment mit Text, Farben und Signatur' {
        $seg = New-Seg 'abc' 'Red' 'Blue'
        $seg.text | Should -Be 'abc'
        $seg.fg | Should -Be 'Red'
        $seg.bg | Should -Be 'Blue'
        $seg.sig | Should -Be 'Red|Blue|abc'
    }

    It 'setzt Weiss als Vordergrundfarbe' {
        $seg = New-Seg 'abc'
        $seg.fg | Should -Be 'White'
        $seg.bg | Should -BeNullOrEmpty
    }

    It 'erzeugt eine Zeile aus einem Segment' {
        $row = New-Row 'Zeile' 'Green'
        $row.segments.Count | Should -Be 1
        (Get-RowText $row) | Should -Be 'Zeile'
        $row.sig | Should -Be 'Green||Zeile'
    }

    It 'erzeugt eine Zeile aus mehreren Segmenten' {
        $row = New-SegmentRow @((New-Seg 'a' 'Red'), (New-Seg 'b' 'Blue'))
        $row.segments.Count | Should -Be 2
        (Get-RowText $row) | Should -Be 'ab'
        $row.sig | Should -Be 'Red||a||Blue||b'
    }
}

Describe 'TUI-Rendering: Bildaufbau' {

    It 'zeichnet alle 18 Schritte mit Nummer, Haken und Timeout' {
        $state = New-TuiState
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40 -Title 'Titel'
        $stepRows = @($rows | Where-Object { (Get-RowText $_) -match '^\s*\d{1,2} \|  \[[x ]\]' })

        $state.steps.Count | Should -Be 18
        $stepRows.Count | Should -Be 18
        (Get-RowText $stepRows[0]).Contains(' 1 |  [x]  | SFC ScanNow') | Should -Be $true
        (Get-RowText $stepRows[0]).Contains('6m') | Should -Be $true
        (Get-RowText $stepRows[2]).Contains(' 3 |  [x]  | Zusatzprogramme aktualisieren') | Should -Be $true
        (Get-RowText $stepRows[4]).Contains(' 5 |  [x]  | Java-Updates') | Should -Be $true
        (Get-RowText $stepRows[5]).Contains(' 6 |  [x]  | MiKTeX/LaTeX Update') | Should -Be $true
        (Get-RowText $stepRows[8]).Contains(' 9 |  [x]  | Conda Update (Python)') | Should -Be $true
        (Get-RowText $stepRows[9]).Contains('10 |  [x]  | CLI-Tools aktualisieren') | Should -Be $true
        (Get-RowText $stepRows[10]).Contains('11 |  [x]  | Datentraegerbereinigung') | Should -Be $true
        (Get-RowText $stepRows[11]).Contains('12 |  [ ]  | DISM WinSxS-Bereinigung') | Should -Be $true
        (Get-RowText $stepRows[12]).Contains('13 |  [x]  | Linux-Systeme aktualisieren') | Should -Be $true
        (Get-RowText $stepRows[12]).Contains('33m') | Should -Be $true
        (Get-RowText $stepRows[13]).Contains('14 |  [x]  | Defragmentierung') | Should -Be $true
        (Get-RowText $stepRows[14]).Contains('15 |  [x]  | AV- und Spyware-Definitionen') | Should -Be $true
        (Get-RowText $stepRows[14]).Contains('11m') | Should -Be $true
        (Get-RowText $stepRows[15]).Contains('16 |  [x]  | Microsoft Store Updates') | Should -Be $true
        (Get-RowText $stepRows[16]).Contains('17 |  [x]  | Windows Update') | Should -Be $true
        (Get-RowText $stepRows[17]).Contains('18 |  [ ]  | Benutzereigene Skripte') | Should -Be $true
    }

    It 'zeichnet Entwickler-Caches ohne eigenen TUI-Eintrag' {
        $state = New-TuiState
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40
        $text = Get-ScreenText $rows

        $text.Contains('[ ] Alte WinMaintenance-Logs löschen') | Should -Be $true
        $text.Contains('Entwickler-Caches leeren') | Should -Be $false
        $text.Contains('devCache') | Should -Be $false
        @($rows | Where-Object { (Get-RowText $_) -match '^\s*\d{1,2} \| ' }).Count | Should -Be 18
    }

    It 'zeigt "kein" bei deaktiviertem Timeout' {
        $state = New-TuiState
        $index = Find-TuiStepIndex -State $state -Id 'Bloatware'
        $state.steps[$index].timeout = 0
        $text = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40)

        $text.Contains('Bloatware deinstallieren') | Should -Be $true
        $text.Contains('kein') | Should -Be $true
    }

    It 'zeichnet die Unteroptionen genau einmal an ihrer Zeile' {
        $state = New-TuiState
        $text = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40)

        ([regex]::Matches($text, [regex]::Escape('Systemscan durchführen'))).Count | Should -Be 1
        ([regex]::Matches($text, [regex]::Escape('Store-fremde Apps'))).Count | Should -Be 1
        ([regex]::Matches($text, [regex]::Escape('Bloatware-Autostarts deaktivieren'))).Count | Should -Be 1
        ([regex]::Matches($text, [regex]::Escape('Java zum Updaten forciert beenden'))).Count | Should -Be 1
        ([regex]::Matches($text, [regex]::Escape('Update-Cache vorher sicher leeren'))).Count | Should -Be 1
        ([regex]::Matches($text, [regex]::Escape('Alle Environments vollstaendig aktualisieren'))).Count | Should -Be 1
        ([regex]::Matches($text, [regex]::Escape('Alte WinMaintenance-Logs löschen'))).Count | Should -Be 1
        ([regex]::Matches($text, [regex]::Escape('Neustart Remote-Geräte'))).Count | Should -Be 1
        ([regex]::Matches($text, [regex]::Escape('Entwickler-Caches leeren'))).Count | Should -Be 0
    }

    It 'zeigt den Zustand der Unteroptionen' {
        $state = New-TuiState
        $av = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        $state.avSystemScan = $true
        $state.defenderQuickScan = $true
        $state.spybotScan = $true
        $text = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40)
        $text.Contains('[x] Systemscan durchführen') | Should -Be $true

        $state.spybotScan = $false
        $text = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40)
        $text.Contains('[·] Systemscan durchführen') | Should -Be $true

        $state.defenderQuickScan = $false
        $text = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40)
        $text.Contains('[ ] Systemscan durchführen') | Should -Be $true

        $state.avSystemScan = $false
        $state.defenderQuickScan = $true
        $text = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40)
        $text.Contains('[ ] Systemscan durchführen') | Should -Be $true

        $av | Should -Be 14
    }

    It 'zeigt abgewaehlte Hauptpunkte trotz eigenstaendiger Unteroption als [ ]' {
        $state = New-TuiState
        $state.winUpdateCache = $true
        $state.steps[(Find-TuiStepIndex -State $state -Id 'WinUpdate')].enabled = $false
        $mainText = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40)
        $mainText | Should -Match '17 \|  \[ \]  \| Windows Update'
        $mainText | Should -Match '\[x\] Update-Cache vorher sicher leeren'

        $state = New-TuiState
        $state.bloatwareJavaAutoUpdater = $false
        $state.bloatwareJackettService = $true
        $state.steps[(Find-TuiStepIndex -State $state -Id 'Bloatware')].enabled = $false
        $mainText = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40)
        $mainText | Should -Match '4 \|  \[ \]  \| Bloatware deinstallieren'
    }

    It 'zeigt die Datentraegerbereinigung bei nur alten Logs als [ ] und die Logs als [x]' {
        $state = New-TuiState
        $state.steps[(Find-TuiStepIndex -State $state -Id 'DiskCleanup')].enabled = $false
        $state.cleanupOldLogs = $true
        $mainText = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40)
        $mainText | Should -Match '11 \|  \[ \]  \| Datentraegerbereinigung'
        $mainText | Should -Match '\[x\] Alte WinMaintenance-Logs löschen'
    }

    It 'zeigt die summierende Autostart-Option bei Teilbelegung als [·] und hell' {
        $state = New-TuiState
        $state.bloatwareJavaAutoUpdater = $true
        $state.bloatwareJackettService = $false
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40
        $stepRows = @($rows | Where-Object { (Get-RowText $_) -match '^\s*\d{1,2} \| ' })
        $bloatRow = @($stepRows | Where-Object { (Get-RowText $_).Contains('Bloatware deinstallieren') })[0]

        (Get-RowText $bloatRow).Contains('[·] Bloatware-Autostarts deaktivieren') | Should -Be $true
        $markSegment = @($bloatRow.segments | Where-Object { $_.text.Contains('[·]') })[0]
        $markSegment.fg | Should -Be 'White'

        $state.bloatwareJavaAutoUpdater = $false
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40
        $stepRows = @($rows | Where-Object { (Get-RowText $_) -match '^\s*\d{1,2} \| ' })
        $bloatRow = @($stepRows | Where-Object { (Get-RowText $_).Contains('Bloatware deinstallieren') })[0]
        (Get-RowText $bloatRow).Contains('[ ] Bloatware-Autostarts deaktivieren') | Should -Be $true
        $markSegment = @($bloatRow.segments | Where-Object { $_.text.Contains('Bloatware-Autostarts deaktivieren') })[0]
        $markSegment.fg | Should -Be 'DarkGray'
    }

    It 'hebt die Cursorzeile in der linken Spalte hervor' {
        $state = New-TuiState
        $state.cursor = 5
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40
        $stepRows = @($rows | Where-Object { (Get-RowText $_) -match '^\s*\d{1,2} \| ' })

        $stepRows[5].segments[0].bg | Should -Be 'Cyan'
        $stepRows[0].segments[0].bg | Should -BeNullOrEmpty
    }

    It 'hebt in der rechten Spalte nur die Unteroption hervor' {
        $state = New-TuiState
        $state.pane = 1
        $state.prevCursor = 0
        $state.cursor = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40
        $stepRows = @($rows | Where-Object { (Get-RowText $_) -match '^\s*\d{1,2} \| ' })

        $stepRows[14].segments.Count | Should -Be 4
        $stepRows[14].segments[0].bg | Should -BeNullOrEmpty
        $stepRows[14].segments[1].bg | Should -Be 'Cyan'
    }

    It 'blendet die Zeile ohne Unteroption in der rechten Spalte nicht hervor' {
        $state = New-TuiState
        $state.pane = 1
        $state.cursor = 1
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40
        $stepRows = @($rows | Where-Object { (Get-RowText $_) -match '^\s*\d{1,2} \| ' })

        $stepRows[1].segments.Count | Should -Be 1
        $stepRows[1].segments[0].bg | Should -BeNullOrEmpty
    }

    It 'zeigt ohne UAC den Hinweis und abgewaehlte erhoehte Schritte' {
        $state = New-TuiState -ElevationAvailable $false
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40
        $text = Get-ScreenText $rows

        $text.Contains('Ohne UAC (Admin-Freigabe) sind manche Wartungsschritte nicht zugänglich.') | Should -Be $true

        $stepRows = @($rows | Where-Object { (Get-RowText $_) -match '^\s*\d{1,2} \| ' })
        (Get-RowText $stepRows[0]).Contains(' [ ]') | Should -Be $true
        (Get-RowText $stepRows[7]).Contains(' [x]') | Should -Be $true
    }

    It 'blendet den UAC-Hinweis bei vorhandener Erhoehung aus' {
        $state = New-TuiState
        $text = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40)

        $text.Contains('Ohne UAC (Admin-Freigabe)') | Should -Be $false
    }

    It 'zeigt den Countdown nur bei aktiver Wartezeit' {
        $state = New-TuiState
        $mitCountdown = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40 -CountdownSeconds 7)
        $ohneCountdown = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40)

        $mitCountdown.Contains('Start der Wartung in 7 Sekunden ...') | Should -Be $true
        $ohneCountdown.Contains('Start der Wartung in') | Should -Be $false
    }

    It 'zeigt Speicher- und Abbruchhinweis' {
        $state = New-TuiState
        $gespeichert = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40 -ShowSaved)
        $abgebrochen = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40 -ShowCancelled)

        $gespeichert.Contains('Konfiguration gespeichert (F2).') | Should -Be $true
        $abgebrochen.Contains('Countdown abgebrochen.') | Should -Be $true
    }

    It 'zeigt die JSON-Vorschau statt der Schrittliste' {
        $state = New-TuiState
        $text = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40 -JsonLines @('{', '  "a": 1', '}'))

        $text.Contains('JSON-Vorschau') | Should -Be $true
        $text.Contains('Datentraegerbereinigung') | Should -Be $false
    }

    It 'begrenzt die Breite der Trennlinie auf das Fenster' {
        $state = New-TuiState
        $rows = ConvertTo-TuiScreen -State $state -Width 60 -Height 40
        (Get-RowText $rows[0]).Length | Should -Be 59

        $schmal = ConvertTo-TuiScreen -State $state -Width 10 -Height 40
        (Get-RowText $schmal[0]).Length | Should -Be 19
    }

    It 'behaelt die Legende am unteren Rand' {
        $state = New-TuiState
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40
        $legendRows = @($rows[($rows.Count - 4)..($rows.Count - 1)] | ForEach-Object { Get-RowText $_ })
        $legende = $legendRows -join "`n"

        $legende.Contains('Enter=Start') | Should -Be $true
        $legende.Contains('Esc/C=Abbruch') | Should -Be $true
        $legende.Contains('↑/↓/Tab + Leer = Auswahl') | Should -Be $true
        $legende.Contains('←/→ = Timeout') | Should -Be $true
        $legende.Contains('J=JSON-Vorschau') | Should -Be $true
        $legende.Contains('Bild↓=Detaileinstellungen') | Should -Be $true
        foreach ($zeile in $legendRows) { $zeile.Length | Should -Be 119 }
    }

    It 'graut bei deaktiviertem Watchdog die Timeouts aus und entfernt die Pfeil-Legende' {
        $state = New-TuiState -DisableWatchdog $true
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40
        $text = Get-ScreenText $rows
        $stepRows = @($rows | Where-Object { (Get-RowText $_) -match '^\s*\d{1,2} \| ' })

        $text.Contains('←/→ = Timeout') | Should -Be $false
        # Chocolatey (Zeile 2) hat keine Unteroption: Prefix und Timeout sind getrennt.
        $stepRows[1].segments.Count | Should -Be 2
        $stepRows[1].segments[1].text.Trim() | Should -Be '11m'
        $stepRows[1].segments[1].fg | Should -Be 'DarkGray'

        $legende = Get-RowText $rows[$rows.Count - 2]
        $legende.Contains('↑/↓/Tab + Leer = Auswahl') | Should -Be $true
        $legende.Contains('J=JSON-Vorschau') | Should -Be $true
        $legende.Length | Should -Be 119
    }

    It 'zeigt die Legende im breiten Fenster in einer Zeile' {
        $state = New-TuiState
        $rows = ConvertTo-TuiScreen -State $state -Width 160 -Height 40
        $legend = Get-RowText $rows[$rows.Count - 2]

        $legend.StartsWith('| Enter=Start Esc/C=Abbruch F2=Sichern F5=Standard | ↑/↓/Tab + Leer = Auswahl, ←/→ = Timeout | J=JSON-Vorschau | Bild↓=Detaileinstellungen') | Should -Be $true
        $legend.EndsWith('|') | Should -Be $true
        $legend.Length | Should -Be 159
    }

    It 'teilt die Legende im 120-Spalten-Fenster mit Detailhinweis in zwei Zeilen' {
        $state = New-TuiState
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40
        $boxZeilen = @($rows | ForEach-Object { Get-RowText $_ } | Where-Object { $_ -like '|*' })

        $boxZeilen.Count | Should -Be 4
        $boxZeilen[1].StartsWith('| Enter=Start Esc/C=Abbruch F2=Sichern F5=Standard') | Should -Be $true
        $boxZeilen[2] | Should -Match 'Bild↓=Detaileinstellungen'
        foreach ($zeile in $boxZeilen) { $zeile.Length | Should -Be 119 }
    }

    It 'teilt die Legende im 100-Spalten-Fenster ohne Abschneiden' {
        $state = New-TuiState
        $rows = ConvertTo-TuiScreen -State $state -Width 100 -Height 40
        $boxZeilen = @($rows | ForEach-Object { Get-RowText $_ } | Where-Object { $_ -like '|*' })

        # Rahmen oben, zwei Legendenzeilen, Rahmen unten - alle 99 Zeichen breit.
        $boxZeilen.Count | Should -Be 4
        $boxZeilen[0] | Should -Be ('|' + ('=' * 97) + '|')
        $boxZeilen[1].StartsWith('| Enter=Start Esc/C=Abbruch F2=Sichern F5=Standard') | Should -Be $true
        $boxZeilen[2].StartsWith('| ↑/↓/Tab + Leer = Auswahl, ←/→ = Timeout | J=JSON-Vorschau | Bild↓=Detaileinstellungen') | Should -Be $true
        foreach ($zeile in $boxZeilen) {
            $zeile.Length | Should -Be 99
        }
    }

    It 'richtet die rechten Raender der Legendenbox aus' {
        $state = New-TuiState
        foreach ($breite in @(100, 120, 160)) {
            $rows = ConvertTo-TuiScreen -State $state -Width $breite -Height 40
            $boxZeilen = @($rows | ForEach-Object { Get-RowText $_ } | Where-Object { $_ -like '|*' })

            $boxZeilen.Count | Should -BeGreaterThan 2
            foreach ($zeile in $boxZeilen) {
                $zeile.Length | Should -Be ($breite - 1)
                $zeile.EndsWith('|') | Should -Be $true
            }
        }
    }

    It 'setzt nur eine Leerzeile zwischen Liste und Legende' {
        $state = New-TuiState
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40
        $texte = @($rows | ForEach-Object { Get-RowText $_ })

        $letzterSchritt = -1
        for ($i = 0; $i -lt $texte.Count; $i++) {
            if ($texte[$i] -match 'Benutzereigene Skripte') { $letzterSchritt = $i; break }
        }
        $letzterSchritt | Should -BeGreaterThan 0

        $texte[$letzterSchritt + 1] | Should -BeNullOrEmpty
        $texte[$letzterSchritt + 2] | Should -Match '^\|=+\|$'
        $texte[$texte.Count - 1] | Should -Match '^\|=+\|$'
    }

    It 'haelt das Bild in der Fensterhoehe' {
        $state = New-TuiState
        foreach ($hoehe in @(40, 50)) {
            (ConvertTo-TuiScreen -State $state -Width 120 -Height $hoehe).Count | Should -BeLessThan $hoehe
        }
        { ConvertTo-TuiScreen -State $state -Width 120 -Height 30 | Out-Null } | Should -Not -Throw
        { ConvertTo-TuiScreen -State $state -Width 120 -Height 30 -CountdownSeconds 5 | Out-Null } | Should -Not -Throw
    }

    It 'haelt jede Zeile innerhalb der Fensterbreite' {
        $state = New-TuiState
        foreach ($breite in @(120, 100, 80, 60)) {
            $rows = ConvertTo-TuiScreen -State $state -Width $breite -Height 40
            foreach ($row in $rows) {
                (Get-RowText $row).Length | Should -BeLessThan $breite
            }
        }
    }

    It 'kuerzt zu lange Texte mit Auslassungszeichen' {
        (Limit-TuiText -Text 'Store-fremde Apps' -MaxLength 10) | Should -Be 'Store-f...'
        (Limit-TuiText -Text 'kurz' -MaxLength 10) | Should -Be 'kurz'
        (Limit-TuiText -Text 'kurz' -MaxLength 0) | Should -BeNullOrEmpty
        (Limit-TuiText -Text 'abc' -MaxLength 2) | Should -Be 'ab'
    }

    It 'kuerzt ueberlange Zeilen segmentweise' {
        $row = Limit-TuiRow -Segments @((New-Seg 'aaaa' 'Red'), (New-Seg 'bbbbbbbb' 'Blue')) -MaxLength 8
        (Get-RowText $row) | Should -Be 'aaaab...'
        $row.segments[1].fg | Should -Be 'Blue'
    }

    It 'liefert Rueckfallwerte fuer die Konsolengroesse' {
        $size = Get-TuiConsoleSize -DefaultWidth 111 -DefaultHeight 44
        $size.Width | Should -BeGreaterThan 0
        $size.Height | Should -BeGreaterThan 0
    }
}

Describe 'TUI-Rendering: Detaileinstellungen' {

    It 'zeigt die Details-Spalte und Linkmarker nur bei den 14 feinkonfigurierbaren Punkten' {
        $state = New-TuiState
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40
        $stepRows = @($rows | Where-Object { (Get-RowText $_) -match '^\s*\d{1,2} \| ' })

        (Get-RowText $rows[3]).Contains('Details') | Should -Be $true
        @($stepRows | Where-Object { (Get-RowText $_) -match '›\s*$' }).Count | Should -Be 14
        (Get-RowText $stepRows[1]) | Should -Not -Match '›'
        (Get-RowText $stepRows[0]) | Should -Match '›\s*$'

        $selectedMarkers = @($rows | Where-Object {
                @($_.segments | Where-Object { $_.text -eq '›' -and $_.underline }).Count -gt 0
            })
        $selectedMarkers.Count | Should -Be 1
        (Get-RowText $selectedMarkers[0]) | Should -Match 'SFC ScanNow'
        @($rows | Where-Object {
                @($_.segments | Where-Object { $_.text -eq '›' -and -not $_.underline }).Count -gt 0
            }).Count | Should -Be 13
    }

    It 'zeigt die Detaileinstellungen mit Kontextspalte und vollbreiten Hinweisen' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'AvDefinitions'
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40 -Title 'Titel'
        $text = Get-ScreenText $rows

        $text.Contains('Detaileinstellungen') | Should -Be $true
        $text.Contains('#15 AV- und Spyware-Definitionen') | Should -Be $true
        $text.Contains('Hinweis / Kontext') | Should -Be $true
        $text.Contains('Definitions-Update') | Should -Be $true
        $text.Contains('Definitionen- und Programmupdate') | Should -Be $true
        $text.Contains('Spybot-Systemscan') | Should -Be $true
        $text.Contains('Bild↓ führt zum nächsten feinkonfigurierbaren Punkt.') | Should -Be $true
        $text.Contains('Ende halten blendet rechts den Detailblock zur markierten Unteroption ein.') | Should -Be $true
        foreach ($row in $rows) {
            (Get-RowText $row).Length | Should -BeLessThan 120
        }
        $noteRows = @($rows | ForEach-Object { Get-RowText $_ } | Where-Object { $_ -match '^\s+Hinweis:' })
        $noteRows.Count | Should -BeGreaterThan 0
        $noteRows[0].Length | Should -BeGreaterThan 58
    }

    It 'zeigt den Detailblock eine Zeile unter der Ueberschrift Hinweis / Kontext' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'AvDefinitions'
        $state.detailCursor = 1
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40 -ShowDetailBlock
        $rowTexts = @($rows | ForEach-Object { Get-RowText $_ })
        $headerIndex = -1
        for ($i = 0; $i -lt $rowTexts.Count; $i++) {
            if ($rowTexts[$i].Contains('Hinweis / Kontext')) { $headerIndex = $i; break }
        }
        $headerIndex | Should -BeGreaterThan 0
        $rowTexts[$headerIndex].Contains('+-- Detail:') | Should -Be $false
        $rowTexts[$headerIndex + 1].Contains('+-- Detail: Definitionen- und Programmupdate') | Should -Be $true

        $text = $rowTexts -join "`n"
        $text.Contains('Unteroption: Definitionen- und Programmupdate') | Should -Be $true
        $text.Contains('Hauptpunkt : #15 AV- und Spyware-Definitionen (aktiv') | Should -Be $true
        $text.Contains('11m)') | Should -Be $true
        $text.Contains('Konfig     : spybotUpdate') | Should -Be $true
        $text.Contains('Abhängig   : ja · nur bei aktivem Hauptpunkt') | Should -Be $true
        $text.Contains('Wirkung    :') | Should -Be $true
        foreach ($row in $rows) {
            (Get-RowText $row).Length | Should -BeLessThan 120
        }
    }

    It 'haelt die lange Bloatware-Detailseite in der Fensterhoehe und scrollt zum Cursor' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'Bloatware'
        $state.detailCursor = 17
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 30 -ShowDetailBlock
        $text = Get-ScreenText $rows

        $rows.Count | Should -BeLessOrEqual 30
        $text.Contains('Windows PowerShell 2.0') | Should -Be $true
        $text.Contains('+-- Detail: Windows PowerShell 2.0') | Should -Be $true
        foreach ($row in $rows) {
            (Get-RowText $row).Length | Should -BeLessThan 120
        }
    }

    It 'zeigt den Hinweis auf die naechsten Detaileinstellungen auch im schmalen Fenster ohne Ueberlauf' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'MikTex'
        foreach ($breite in @(120, 100, 80)) {
            $rows = ConvertTo-TuiScreen -State $state -Width $breite -Height 40 -ShowDetailBlock
            foreach ($row in $rows) {
                (Get-RowText $row).Length | Should -BeLessThan $breite
            }
        }
    }
}

Describe 'TUI-Rendering: Vollstaendigkeit der Dateien' {

    It 'bindet Zustands- und Renderinglogik ein' {
        $tuiPath = Join-Path $repoRoot 'TUI\TUI.ps1'
        $inhalt = Get-Content -LiteralPath $tuiPath -Raw

        $inhalt.Contains("TUI.State.ps1") | Should -Be $true
        $inhalt.Contains("TUI.Render.ps1") | Should -Be $true
    }

    It 'bezieht die Versionsanzeige aus dem Modulmanifest' {
        # Sonst driftet die Titelzeile beim Versionsbump (0.32.0 statt 0.36.0).
        $inhalt = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw

        $inhalt.Contains('Import-PowerShellDataFile') | Should -Be $true
        ([regex]::Matches($inhalt, 'TUI v\d+\.\d+\.\d+')).Count | Should -Be 0
    }

    It 'nennt die Version in der Startzeile der Konsole' {
        # "Konfiguration gespeichert. Wartung wird gestartet. WinMaintenance v0.38.1"
        $inhalt = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw

        $inhalt.Contains('Konfiguration gespeichert. Wartung wird gestartet. WinMaintenance v$scriptVersion') | Should -Be $true
    }

    It 'zeigt nach dem Start die Bedienhinweise' {
        $inhalt = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw

        $inhalt.Contains('Das laufende Wartungsskript kann weiterhin manuell beeinflusst werden:') | Should -Be $true
        $inhalt.Contains("Die Taste 't' schaltet den Watchdog (Zeitbegrenzung je Schritt) aus- und wieder ein.") | Should -Be $true
        $inhalt.Contains("Die Taste 'n' ueberspringt den aktuellen Wartungsabschnitt und setzt beim naechsten fort.") | Should -Be $true
        $inhalt.Contains("1 x 'n' bewirkt einen") | Should -Be $true
        $inhalt.Contains("2 x 'n' einen harten Abbruch.") | Should -Be $true
        $inhalt.Contains("Die Taste 'c' beendet den aktuellen Wartungsschritt und im Anschluss das gesamte Wartungsskript.") | Should -Be $true
        $inhalt.Contains("Esc nimmt ein Ueberspringen bzw. Beenden zurueck, solange dies noch moeglich ist.") | Should -Be $true
        $inhalt.Contains("Das Verhalten des Rechners nach Abschluss der Wartung wird mit den Tasten 'r' (Reboot/Neustart) und 's' (Shutdown/Herunterfahren) gesteuert.") | Should -Be $true
    }

    It 'schiebt die Steuerungshinweise unter PS5 unter den klassischen Fortschrittsbereich' {
        $inhalt = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw

        $configIndex = $inhalt.IndexOf('Write-Host "Config: $ConfigPath"')
        $paddingIndex = $inhalt.IndexOf('if ($PSVersionTable.PSEdition -eq ''Desktop'')')
        $introIndex = $inhalt.IndexOf('Write-Host "Das laufende Wartungsskript kann weiterhin manuell beeinflusst werden:"')
        $configIndex | Should -BeGreaterThan 0
        $paddingIndex | Should -BeGreaterThan $configIndex
        $introIndex | Should -BeGreaterThan $paddingIndex
        $inhalt.Contains('for ($blankLine = 0; $blankLine -lt 8; $blankLine++)') | Should -BeTrue
    }

    It 'unterscheidet die Abbruchmeldung nach einem vorherigen F2' {
        $inhalt = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw

        $inhalt.Contains('$configSaved = $true') | Should -Be $true
        $inhalt.Contains('WinMaintenance v$scriptVersion abgebrochen (Konfiguration wurde gespeichert, kein Start).') | Should -Be $true
        $inhalt.Contains('WinMaintenance v$scriptVersion abgebrochen (keine Aenderungen gespeichert, kein Start).') | Should -Be $true
    }

    It 'loescht den Bildschirm vor dem ersten Bild' {
        # Sonst bleiben Zeilen des vorherigen Konsoleninhalts zwischen den
        # TUI-Zeilen stehen (Reste der Engine- und Passwortmeldungen).
        $inhalt = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw

        $inhalt.Contains('[Console]::Clear()') | Should -Be $true
    }

    It 'laesst den Countdown im normalen Modus laufen und im aktiven Konfigurationsmodus aus' {
        # Eine fehlende WSL-Freigabe haelt den Countdown nicht an; nur ein
        # aktiver paralleler Lauf startet ohne Countdown.
        $inhalt = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw

        ([regex]::Matches($inhalt, '\$countdownActive = -not \$ActiveRun')).Count | Should -Be 1
        $inhalt.Contains('Test-TuiCountdownActive') | Should -Be $false
    }

    It 'ruft keine Funktion auf, die nirgends definiert ist' {
        $tuiPath = Join-Path $repoRoot 'TUI\TUI.ps1'
        $defined = @()
        foreach ($datei in @('TUI\TUI.State.ps1', 'TUI\TUI.Render.ps1')) {
            $tokens = $null
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $repoRoot $datei), [ref]$tokens, [ref]$errors)
            $defined += @($ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) |
                    ForEach-Object { $_.Name })
        }

        $tokens = $null
        $errors = $null
        $tuiAst = [System.Management.Automation.Language.Parser]::ParseFile($tuiPath, [ref]$tokens, [ref]$errors)
        $aufrufe = @($tuiAst.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.CommandAst] }, $true) |
                ForEach-Object { $_.GetCommandName() } |
                Where-Object { $_ } |
                Select-Object -Unique)

        # Ausnahmen: Funktionen aus dem WinMaintenance-Modul, das TUI.ps1 selbst laedt.
        $ausnahmen = @('Confirm-WslSudoCredential', 'Get-AdditionalProgramCatalog')

        $fehlend = @()
        foreach ($name in $aufrufe) {
            if ($defined -contains $name) { continue }
            if ($ausnahmen -contains $name) { continue }
            if ($null -ne (Get-Command -Name $name -ErrorAction SilentlyContinue)) { continue }
            $fehlend += $name
        }

        ($fehlend -join ', ') | Should -BeNullOrEmpty
    }

    It 'holt das Fenster vor und nach dem ersten Bild in den Vordergrund und bestaetigt den Fokus' {
        $inhalt = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw

        # Vor dem Zeichnen, unmittelbar nach dem ersten Bild und in der
        # Warteschleife, solange der Fokus nicht bestaetigt ist.
        ([regex]::Matches($inhalt, 'Set-TuiWindowActive')).Count | Should -Be 3
        ([regex]::Matches($inhalt, '\$focusConfirmed = Test-TuiWindowActive')).Count | Should -Be 2
    }

    It 'fordert den Fokus nur waehrend des Countdowns erneut an' {
        $inhalt = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw

        $inhalt.Contains('elseif (-not $focusConfirmed -and $now -ge $focusRetryAt') | Should -Be $true
        $inhalt.Contains('$focusRetryDeadline') | Should -Be $true
    }

    It 'definiert die Fensteraktivierung in TUI.Render.ps1' {
        (Get-Command -Name 'Set-TuiWindowActive' -CommandType Function -ErrorAction SilentlyContinue) | Should -Not -BeNullOrEmpty
        (Get-Command -Name 'Test-TuiWindowActive' -CommandType Function -ErrorAction SilentlyContinue) | Should -Not -BeNullOrEmpty
        (Get-Command -Name 'Initialize-TuiWindowType' -CommandType Function -ErrorAction SilentlyContinue) | Should -Not -BeNullOrEmpty
    }

    It 'liefert fuer den Fensterfokus immer einen Wahrheitswert' {
        { Set-TuiWindowActive } | Should -Not -Throw
        $aktiv = Test-TuiWindowActive
        ($aktiv -eq $true -or $aktiv -eq $false) | Should -Be $true
    }

    It 'reicht -SkipElevation an die TUI weiter und meldet den eingeschraenkten Modus' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains("'-SkipElevation'") | Should -Be $true
        $scriptText.Contains('Das Wartungsskript laeuft im eingeschraenkten Benutzermodus ohne UAC-Freigabe.') | Should -Be $true
        $scriptText.Contains('$restrictedMode = $true') | Should -Be $true
        ([regex]::Matches($scriptText, 'exit 99')).Count | Should -Be 0

        $tuiText = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw
        $tuiText.Contains('[switch]$SkipElevation') | Should -Be $true
        $tuiText.Contains('New-TuiState -ElevationAvailable:(-not $SkipElevation)') | Should -Be $true
    }

    It 'reicht den Neustart-Status an die TUI weiter' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        # Die Pruefung laeuft vor dem TUI und vor dem Sitzungsstart.
        $pruefung = $scriptText.IndexOf('$pendingRebootState = & $maintenanceModule { Test-PendingReboot }')
        $tuiStart = $scriptText.IndexOf("`$tuiScript = Join-Path `$PSScriptRoot '..\TUI\TUI.ps1'")
        $sitzung = $scriptText.IndexOf('$session = Start-WindowsMaintenance')
        $pruefung | Should -BeGreaterThan -1
        $pruefung | Should -BeLessThan $tuiStart
        $pruefung | Should -BeLessThan $sitzung

        $scriptText.Contains("'-PendingRebootReason'") | Should -Be $true

        $tuiText = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw
        $tuiText.Contains('[string]$PendingRebootReason') | Should -Be $true
        $tuiText.Contains('-NoticeLines $noticeLines') | Should -Be $true
    }

    It 'reicht den Servicing-Status an die TUI weiter und sperrt die Reparaturschritte' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $pruefung = $scriptText.IndexOf('$servicingState = & $maintenanceModule { Get-ServicingState }')
        $tuiStart = $scriptText.IndexOf("`$tuiScript = Join-Path `$PSScriptRoot '..\TUI\TUI.ps1'")
        $sitzung = $scriptText.IndexOf('$session = Start-WindowsMaintenance')
        $pruefung | Should -BeGreaterThan -1
        $pruefung | Should -BeLessThan $tuiStart
        $pruefung | Should -BeLessThan $sitzung

        $scriptText.Contains("'-ServicingActiveReason'") | Should -Be $true
        $scriptText.Contains("foreach (`$stepId in @('Sfc1', 'Dism', 'Sfc2', 'ComponentCleanup'))") | Should -Be $true

        $tuiText = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw
        $tuiText.Contains('[switch]$ServicingActive') | Should -Be $true
        $tuiText.Contains('[string]$ServicingActiveReason') | Should -Be $true
        $tuiText.Contains('Windows-Servicing ist aktiv: SFC ScanNow und DISM sind deaktiviert, ebenso die WinSxS-Bereinigung.') | Should -Be $true
        $tuiText.Contains("-BlockedSteps `$blockedSteps") | Should -Be $true
        $tuiText.Contains("`$blockedSteps[`$blockedStepId] = `$ServicingActiveReason") | Should -Be $true
    }

    It 'zeigt bei aktivem Windows-Servicing genau zwei Hinweiszeilen und sperrt die Reparaturschritte' {
        $state = New-TuiState -BlockedSteps @{
            Sfc1 = 'TiWorker.exe laeuft'
            ComponentCleanup = 'TiWorker.exe laeuft'
        }
        $notice = @(
            'Windows-Servicing ist aktiv: SFC ScanNow und DISM sind deaktiviert, ebenso die WinSxS-Bereinigung.'
            'Grund: TiWorker.exe laeuft. Nach einem Neustart stehen sie wieder zur Verfuegung.'
        )
        $text = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40 `
                -CountdownSeconds 5 -NoticeLines $notice)

        $text.Contains('Windows-Servicing ist aktiv: SFC ScanNow und DISM sind deaktiviert, ebenso die WinSxS-Bereinigung.') | Should -Be $true
        $text.Contains('Grund: TiWorker.exe laeuft. Nach einem Neustart stehen sie wieder zur Verfuegung.') | Should -Be $true
        $text.Contains('Auch die DISM WinSxS-Bereinigung') | Should -Be $false
        $text.Contains('Start der Wartung in') | Should -Be $true
        foreach ($id in @('Sfc1', 'ComponentCleanup')) {
            (Test-TuiStepAvailable -State $state -Index (Find-TuiStepIndex -State $state -Id $id)) | Should -Be $false
        }
    }

    It 'zeigt aktiven Parallellauf mit Startblockade, F2-Hinweis und Sperrlegende' {
        $state = New-TuiState -StartBlocked $true -StartBlockedReason 'Die vor 3 Minuten gestartete Vollwartung ist noch aktiv.'
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40 -NoticeLines @(
            'Die vor 3 Minuten gestartete Vollwartung ist noch aktiv.'
            'Konfigurationsaenderungen sind moeglich (F2); ein neuer Lauf ist waehrenddessen gesperrt.'
        )
        $text = Get-ScreenText $rows
        $text.Contains('Die vor 3 Minuten gestartete Vollwartung ist noch aktiv.') | Should -Be $true
        $text.Contains('Konfigurationsaenderungen sind moeglich (F2); ein neuer Lauf ist waehrenddessen gesperrt.') | Should -Be $true
        $text.Contains('Enter=Start gesperrt') | Should -Be $true
        $text.Contains('F2=Sichern') | Should -Be $true
    }

    It 'definiert alle Zeichenfunktionen in TUI.Render.ps1' {
        foreach ($name in @('New-Seg', 'New-Row', 'New-SegmentRow', 'ConvertTo-TuiScreen', 'Limit-TuiText', 'Limit-TuiRow', 'Write-TuiScreen', 'Get-TuiConsoleSize')) {
            (Get-Command -Name $name -CommandType Function -ErrorAction SilentlyContinue) | Should -Not -BeNullOrEmpty
        }
    }
}

Describe 'TUI-Statuszeile' {

    It 'zeigt eine Statusmeldung statt des Countdowns' {
        $state = New-TuiState
        $text = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40 `
                -CountdownSeconds 5 -StatusMessage 'Ubuntu-Update deaktiviert: kein Passwort.' -StatusColor 'Yellow')

        $text.Contains('Ubuntu-Update deaktiviert: kein Passwort.') | Should -Be $true
        $text.Contains('Start der Wartung in') | Should -Be $false
    }

    It 'zeigt einen ausstehenden Neustart als dauerhaften Hinweis' {
        $state = New-TuiState
        $notice = @(
            'Neustart ausstehend: PendingFileRenameOperations.'
            'Ein Neustart vor dem Lauf wird empfohlen (Installer-Updates: 1618/3010).'
        )
        $text = Get-ScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40 `
                -CountdownSeconds 5 -NoticeLines $notice)

        $text.Contains('Neustart ausstehend: PendingFileRenameOperations.') | Should -Be $true
        $text.Contains('Installer-Updates: 1618/3010') | Should -Be $true
        # Der Hinweis steht ueber der Statuszeile und verdeckt den Countdown nicht.
        $text.Contains('Start der Wartung in') | Should -Be $true
    }

    It 'zeigt ohne ausstehenden Neustart keinen Neustart-Hinweis' {
        $text = Get-ScreenText (ConvertTo-TuiScreen -State (New-TuiState) -Width 120 -Height 40)

        $text.Contains('Neustart ausstehend') | Should -Be $false
    }
}

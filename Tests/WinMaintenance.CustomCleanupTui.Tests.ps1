# Pester-Tests fuer die TUI der benutzerdefinierten Verzeichnisse.

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $repoRoot 'TUI\TUI.State.ps1')
    . (Join-Path $repoRoot 'TUI\TUI.Render.ps1')

    function global:New-CustomUiKey {
        param([string]$Name, [char]$Character = [char]0, [switch]$Control)
        return [System.ConsoleKeyInfo]::new($Character, [ConsoleKey]$Name, $false, $false, $Control.IsPresent)
    }

    function Get-DiskCleanupCustomIndex {
        param($State)
        $options = @(Get-TuiDetailOptionList -State $State -StepId 'DiskCleanup')
        for ($i = 0; $i -lt $options.Count; $i++) {
            if ($options[$i].Flag -eq 'cleanupCustomDirectoriesEnabled') { return $i }
        }
        return -1
    }

    function global:Get-CustomScreenText {
        param([object[]]$Rows)
        return (@($Rows) | ForEach-Object { (@($_.segments) | ForEach-Object { $_.text }) -join '' }) -join "`n"
    }
}

Describe 'TUI: Benutzerdefinierte Verzeichnisse' {

    It 'startet mit dem initialen Eintrag und aktivierter Option' {
        $state = New-TuiState
        @($state.cleanupCustomDirectories).Count | Should -Be 1
        $state.cleanupCustomDirectories[0].path | Should -Be '%USERPROFILE%\Documents\temp\'
        $state.cleanupCustomDirectories[0].emptyOnly | Should -BeFalse
        $state.cleanupCustomDirectoriesEnabled | Should -BeTrue

        $index = Get-DiskCleanupCustomIndex -State $state
        $descriptor = Get-TuiDetailOptionDescriptor -State $state -StepId 'DiskCleanup' -Index $index
        $descriptor.Label | Should -Be 'Benutzerdefinierte Verzeichnisse'
        $descriptor.Editor | Should -Be 'DirectoryList'
        $descriptor.ListFlag | Should -Be 'cleanupCustomDirectories'
        $descriptor.ListCount | Should -Be 1
        $descriptor.Effective | Should -BeTrue
        $descriptor.Hint | Should -Match 'EINFÜGEN = bearbeiten'
    }

    It 'oeffnet den Editor mit EINFUEGEN, startet mit Enter und deaktiviert den Punkt bei leerer Liste' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'DiskCleanup'
        $state.detailCursor = Get-DiskCleanupCustomIndex -State $state

        Invoke-TuiKey -State $state -Key (New-CustomUiKey 'Enter' ([char]13)) | Should -Be 'start'
        Invoke-TuiKey -State $state -Key (New-CustomUiKey 'Insert') | Should -Be 'detail-edit'
        Open-TuiDirectoryEditor -State $state | Should -BeTrue
        $state.editor.Lines[0] | Should -Be '%USERPROFILE%\Documents\temp\'
        $state.editor.EmptyOnly[0] | Should -BeFalse

        $state.editor.Lines = @('')
        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'F2') | Should -Be 'editor-apply'
        $null -eq $state.editor | Should -BeTrue
        @($state.cleanupCustomDirectories).Count | Should -Be 0
        $state.cleanupCustomDirectoriesEnabled | Should -BeFalse

        $descriptor = Get-TuiDetailOptionDescriptor -State $state -StepId 'DiskCleanup' -Index $state.detailCursor
        $descriptor.Effective | Should -BeFalse
        $descriptor.CanToggle | Should -BeFalse
        Invoke-TuiKey -State $state -Key (New-CustomUiKey 'Spacebar' ([char]32)) | Should -Be 'weiter'
        $state.cleanupCustomDirectoriesEnabled | Should -BeFalse

        Open-TuiDirectoryEditor -State $state | Should -BeTrue
        $state.editor.Lines = @('%USERPROFILE%\Documents\temp\', '%USERPROFILE%\Documents\temp2\')
        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'F2') | Should -Be 'editor-apply'
        @($state.cleanupCustomDirectories).Count | Should -Be 2
        $state.cleanupCustomDirectories[0].path | Should -Be '%USERPROFILE%\Documents\temp\'
        $state.cleanupCustomDirectories[0].emptyOnly | Should -BeFalse
        $state.cleanupCustomDirectories[1].path | Should -Be '%USERPROFILE%\Documents\temp2\'
        $state.cleanupCustomDirectories[1].emptyOnly | Should -BeFalse
        $state.cleanupCustomDirectoriesEnabled | Should -BeTrue
    }

    It 'behaelt manuelles Abwaehlen bei nicht leerer Liste bei' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'DiskCleanup'
        $state.detailCursor = Get-DiskCleanupCustomIndex -State $state

        Invoke-TuiKey -State $state -Key (New-CustomUiKey 'Spacebar' ([char]32)) | Should -Be 'weiter'
        $state.cleanupCustomDirectoriesEnabled | Should -BeFalse

        Open-TuiDirectoryEditor -State $state | Should -BeTrue
        $state.editor.Lines = @('%USERPROFILE%\Documents\temp\', '%USERPROFILE%\Documents\temp2\')
        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'F2') | Should -Be 'editor-apply'
        $state.cleanupCustomDirectoriesEnabled | Should -BeFalse
    }

    It 'meldet ungueltige Zeilen mit Zeilennummer und verwirft mit Escape' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'DiskCleanup'
        $state.detailCursor = Get-DiskCleanupCustomIndex -State $state
        $previous = @($state.cleanupCustomDirectories)

        Open-TuiDirectoryEditor -State $state | Should -BeTrue
        $state.editor.Lines = @('%USERPROFILE%\Documents\temp\', 'relativ\pfad')
        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'F2') | Should -Be 'weiter'
        $null -eq $state.editor | Should -BeFalse
        $state.editor.Error | Should -Match 'Zeile 2'
        @($state.cleanupCustomDirectories) | Should -Be $previous

        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'Escape' ([char]27)) | Should -Be 'editor-cancel'
        $null -eq $state.editor | Should -BeTrue
        @($state.cleanupCustomDirectories) | Should -Be $previous
    }

    It 'entfernt Dubletten und beherrscht neue Zeilen sowie Ruecktaste' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'DiskCleanup'
        $state.detailCursor = Get-DiskCleanupCustomIndex -State $state
        Open-TuiDirectoryEditor -State $state | Out-Null
        $state.editor.Lines = @('abc')
        $state.editor.CursorColumn = 3

        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'Enter' ([char]13)) | Out-Null
        @($state.editor.Lines).Count | Should -Be 2
        $state.editor.CursorLine | Should -Be 1
        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'X' ([char]88)) | Out-Null
        $state.editor.Lines[1] | Should -Be 'x'
        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'Backspace' ([char]8)) | Out-Null
        $state.editor.Lines[1] | Should -Be ''
        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'Backspace' ([char]8)) | Out-Null
        @($state.editor.Lines).Count | Should -Be 1
        $state.editor.Lines[0] | Should -Be 'abc'

        $state.editor.Lines = @('%USERPROFILE%\Documents\temp\', '%userprofile%\documents\TEMP\')
        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'F2') | Should -Be 'editor-apply'
        @($state.cleanupCustomDirectories).Count | Should -Be 1
    }

    It 'schaltet mit F3 je Eintrag zwischen samt Inhalt und falls leer um' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'DiskCleanup'
        $state.detailCursor = Get-DiskCleanupCustomIndex -State $state
        Open-TuiDirectoryEditor -State $state | Should -BeTrue
        $state.editor.Lines = @('%USERPROFILE%\Documents\temp\', '%USERPROFILE%\Documents\temp2\')
        $state.editor.EmptyOnly = @($false, $false)
        $state.editor.CursorLine = 1

        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'F3') | Should -Be 'weiter'
        $state.editor.EmptyOnly[0] | Should -BeFalse
        $state.editor.EmptyOnly[1] | Should -BeTrue

        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'F2') | Should -Be 'editor-apply'
        @($state.cleanupCustomDirectories).Count | Should -Be 2
        $state.cleanupCustomDirectories[0].emptyOnly | Should -BeFalse
        $state.cleanupCustomDirectories[1].emptyOnly | Should -BeTrue

        Open-TuiDirectoryEditor -State $state | Should -BeTrue
        $state.editor.EmptyOnly[0] | Should -BeFalse
        $state.editor.EmptyOnly[1] | Should -BeTrue
        $text = Get-CustomScreenText (ConvertTo-TuiScreen -State $state -Width 100 -Height 30 -Title 'Titel')
        $text | Should -Match 'Modus'
        $text | Should -Match 'samt Inhalt'
        $text | Should -Match 'falls leer'
        $text | Should -Match 'F3 = Modus'
    }

    It 'behaelt die Modi beim Hinzufuegen und Zusammenfuehren von Zeilen bei' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'DiskCleanup'
        $state.detailCursor = Get-DiskCleanupCustomIndex -State $state
        Open-TuiDirectoryEditor -State $state | Should -BeTrue
        $state.editor.EmptyOnly = @($true)
        $state.editor.Lines = @('%USERPROFILE%\Documents\temp\')
        $state.editor.CursorLine = 0
        $state.editor.CursorColumn = $state.editor.Lines[0].Length

        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'Enter' ([char]13)) | Out-Null
        @($state.editor.Lines).Count | Should -Be 2
        $state.editor.EmptyOnly[0] | Should -BeTrue
        $state.editor.EmptyOnly[1] | Should -BeTrue

        Invoke-TuiEditorKey -State $state -Key (New-CustomUiKey 'Backspace' ([char]8)) | Out-Null
        @($state.editor.Lines).Count | Should -Be 1
        $state.editor.EmptyOnly[0] | Should -BeTrue
    }

    It 'speichert die Liste als JSON-Array mit Pfad und Schalter und liest sie zurueck' {
        $state = New-TuiState
        $state.cleanupCustomDirectories = @(
            (New-TuiCustomDirectoryEntry -Path '%USERPROFILE%\Documents\temp\' -EmptyOnly $false)
            (New-TuiCustomDirectoryEntry -Path '%USERPROFILE%\Documents\temp2\' -EmptyOnly $true)
        )
        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_custom_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            Export-TuiConfig -State $state -Path $path
            $raw = Get-Content -LiteralPath $path -Raw
            $raw | Should -Match '"cleanupCustomDirectories"\s*:\s*\['
            $exported = @(($raw | ConvertFrom-Json).cleanupCustomDirectories)
            $exported.Count | Should -Be 2
            $exported[0].path | Should -Be '%USERPROFILE%\Documents\temp\'
            $exported[0].emptyOnly | Should -BeFalse
            $exported[1].path | Should -Be '%USERPROFILE%\Documents\temp2\'
            $exported[1].emptyOnly | Should -BeTrue

            $loaded = New-TuiState
            Import-TuiConfig -State $loaded -Path $path
            @($loaded.cleanupCustomDirectories).Count | Should -Be 2
            $loaded.cleanupCustomDirectories[0].path | Should -Be '%USERPROFILE%\Documents\temp\'
            $loaded.cleanupCustomDirectories[0].emptyOnly | Should -BeFalse
            $loaded.cleanupCustomDirectories[1].path | Should -Be '%USERPROFILE%\Documents\temp2\'
            $loaded.cleanupCustomDirectories[1].emptyOnly | Should -BeTrue
            $loaded.cleanupCustomDirectoriesEnabled | Should -BeTrue

            $loaded.cleanupCustomDirectories = @()
            $loaded.cleanupCustomDirectoriesEnabled = $false
            Export-TuiConfig -State $loaded -Path $path
            $emptyLoaded = New-TuiState
            $emptyLoaded.cleanupCustomDirectoriesEnabled = $true
            Import-TuiConfig -State $emptyLoaded -Path $path
            @($emptyLoaded.cleanupCustomDirectories).Count | Should -Be 0
            $emptyLoaded.cleanupCustomDirectoriesEnabled | Should -BeFalse
        }
        finally {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }

    It 'verwirft ein Schema ohne oder mit ungueltiger Verzeichnisliste' {
        $config = ConvertTo-TuiConfigObject -State (New-TuiState)
        $config.PSObject.Properties.Remove('cleanupCustomDirectories')
        Test-TuiConfigObject -Config $config | Should -BeFalse

        $config = ConvertTo-TuiConfigObject -State (New-TuiState)
        $config.cleanupCustomDirectories = '%USERPROFILE%\Documents\temp\'
        Test-TuiConfigObject -Config $config | Should -BeFalse

        $config = ConvertTo-TuiConfigObject -State (New-TuiState)
        $config.cleanupCustomDirectories = @('%USERPROFILE%\Documents\temp\')
        Test-TuiConfigObject -Config $config | Should -BeFalse

        $config = ConvertTo-TuiConfigObject -State (New-TuiState)
        $config.cleanupCustomDirectories = @([pscustomobject]@{ path = '%USERPROFILE%\Documents\temp\'; emptyOnly = 'nein' })
        Test-TuiConfigObject -Config $config | Should -BeFalse

        $config = ConvertTo-TuiConfigObject -State (New-TuiState)
        $config.cleanupCustomDirectories = @([pscustomobject]@{ path = '%USERPROFILE%\Documents\temp\'; emptyOnly = $true; extra = 1 })
        Test-TuiConfigObject -Config $config | Should -BeFalse
    }

    It 'setzt mit F5 den initialen Eintrag und die Aktivierung zurueck' {
        $state = New-TuiState
        $state.cleanupCustomDirectories = @()
        $state.cleanupCustomDirectoriesEnabled = $false
        Reset-TuiState -State $state
        @($state.cleanupCustomDirectories).Count | Should -Be 1
        $state.cleanupCustomDirectories[0].path | Should -Be '%USERPROFILE%\Documents\temp\'
        $state.cleanupCustomDirectories[0].emptyOnly | Should -BeFalse
        $state.cleanupCustomDirectoriesEnabled | Should -BeTrue
    }

    It 'bleibt bei abgewaehltem Hauptpunkt auf der Detailseite aktivierbar und zeigt [·]' {
        $state = New-TuiState
        $diskIndex = Find-TuiStepIndex -State $state -Id 'DiskCleanup'
        $state.cursor = $diskIndex
        $state.pane = 0

        # Abwaehlen des Hauptpunkts waehlt die Unteroption mit ab.
        Invoke-TuiKey -State $state -Key (New-CustomUiKey 'Spacebar' ([char]32)) | Should -Be 'weiter'
        $state.steps[$diskIndex].enabled | Should -BeFalse
        $state.cleanupCustomDirectoriesEnabled | Should -BeFalse

        $customIndex = Get-DiskCleanupCustomIndex -State $state
        $descriptor = Get-TuiDetailOptionDescriptor -State $state -StepId 'DiskCleanup' -Index $customIndex
        $descriptor.Usable | Should -BeTrue
        $descriptor.Effective | Should -BeFalse
        $descriptor.ToggleWhenParentOff | Should -BeTrue
        $descriptor.StatusText | Should -Be 'aus · schaltbar'
        $descriptor.DependencyText | Should -Match 'einzeln aktivierbar'

        $mainText = Get-CustomScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40)
        $mainText | Should -Match '11 \|  \[ \]  \| Datentraegerbereinigung'

        # Auf der Detailseite manuell aktivieren: Hauptpunkt bleibt aus,
        # zeigt aber [·] und die Option ist wirksam.
        $state.page = 'detail'
        $state.detailStep = 'DiskCleanup'
        $state.detailCursor = $customIndex
        Invoke-TuiKey -State $state -Key (New-CustomUiKey 'Spacebar' ([char]32)) | Should -Be 'weiter'
        $state.steps[$diskIndex].enabled | Should -BeFalse
        $state.cleanupCustomDirectoriesEnabled | Should -BeTrue
        $descriptor = Get-TuiDetailOptionDescriptor -State $state -StepId 'DiskCleanup' -Index $customIndex
        $descriptor.Effective | Should -BeTrue
        $descriptor.StatusText | Should -Be 'an · schaltbar'

        # Abhaengigkeiten (z.B. nach Konfigurationsimport) duerfen die
        # manuelle Aktivierung nicht wieder entfernen.
        Update-TuiDependency -State $state
        $state.cleanupCustomDirectoriesEnabled | Should -BeTrue

        $detailText = Get-CustomScreenText (ConvertTo-TuiScreen -State $state -Width 160 -Height 40)
        $detailText | Should -Match '\[·\] teilweise'
        $detailText | Should -Match 'EINFÜGEN = bearbeiten'
        $detailText | Should -Match 'EINFÜGEN=Liste bearbeiten'

        $state.page = 'main'
        $state.cursor = 0
        $mainRows = ConvertTo-TuiScreen -State $state -Width 120 -Height 40
        $mainText = Get-CustomScreenText $mainRows
        $mainText | Should -Match '11 \|  \[·\]  \| Datentraegerbereinigung'
        $partialRow = @($mainRows | Where-Object { (Get-CustomScreenText @($_)).Contains('Datentraegerbereinigung') })[0]
        @($partialRow.segments | Where-Object { $_.text -like '*[·]*' })[0].fg | Should -Be 'White'

        # Auf der Detailseite wieder abwaehlen (Hauptpunkt weiter aus).
        $state.page = 'detail'
        $state.detailCursor = $customIndex
        Invoke-TuiKey -State $state -Key (New-CustomUiKey 'Spacebar' ([char]32)) | Should -Be 'weiter'
        $state.cleanupCustomDirectoriesEnabled | Should -BeFalse
        $state.page = 'main'
        Get-CustomScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40) |
            Should -Match '11 \|  \[ \]  \| Datentraegerbereinigung'
    }

    It 'waehlt die Option beim erneuten Abwaehlen des Hauptpunkts wieder ab' {
        $state = New-TuiState
        $diskIndex = Find-TuiStepIndex -State $state -Id 'DiskCleanup'
        $state.cursor = $diskIndex
        $state.pane = 0

        # Hauptpunkt aus, auf der Detailseite manuell aktivieren, Hauptpunkt
        # wieder an und erneut abwaehlen -> Option wird mit abgewaehlt.
        Invoke-TuiKey -State $state -Key (New-CustomUiKey 'Spacebar' ([char]32)) | Out-Null
        $state.page = 'detail'
        $state.detailStep = 'DiskCleanup'
        $state.detailCursor = Get-DiskCleanupCustomIndex -State $state
        Invoke-TuiKey -State $state -Key (New-CustomUiKey 'Spacebar' ([char]32)) | Out-Null
        $state.cleanupCustomDirectoriesEnabled | Should -BeTrue

        $state.page = 'main'
        $state.cursor = $diskIndex
        $state.pane = 0
        Invoke-TuiKey -State $state -Key (New-CustomUiKey 'Spacebar' ([char]32)) | Out-Null
        $state.steps[$diskIndex].enabled | Should -BeTrue
        $state.cleanupCustomDirectoriesEnabled | Should -BeTrue
        Invoke-TuiKey -State $state -Key (New-CustomUiKey 'Spacebar' ([char]32)) | Out-Null
        $state.steps[$diskIndex].enabled | Should -BeFalse
        $state.cleanupCustomDirectoriesEnabled | Should -BeFalse
    }

    It 'laesst eine leere Liste oder fehlende Erhoehung nicht aktivieren' {
        $state = New-TuiState
        $state.cleanupCustomDirectories = @()
        $state.cleanupCustomDirectoriesEnabled = $false
        $diskIndex = Find-TuiStepIndex -State $state -Id 'DiskCleanup'
        $state.steps[$diskIndex].enabled = $false
        $state.page = 'detail'
        $state.detailStep = 'DiskCleanup'
        $state.detailCursor = Get-DiskCleanupCustomIndex -State $state

        $descriptor = Get-TuiDetailOptionDescriptor -State $state -StepId 'DiskCleanup' -Index $state.detailCursor
        $descriptor.Usable | Should -BeTrue
        $descriptor.CanToggle | Should -BeFalse
        $descriptor.StatusText | Should -Be 'aus · Liste leer'
        Invoke-TuiKey -State $state -Key (New-CustomUiKey 'Spacebar' ([char]32)) | Out-Null
        $state.cleanupCustomDirectoriesEnabled | Should -BeFalse

        $state.page = 'main'
        $mainText = Get-CustomScreenText (ConvertTo-TuiScreen -State $state -Width 120 -Height 40)
        $mainText | Should -Match '11 \|  \[ \]  \| Datentraegerbereinigung'

        $locked = New-TuiState -ElevationAvailable $false
        $locked.cleanupCustomDirectoriesEnabled = $false
        $lockedDisk = Find-TuiStepIndex -State $locked -Id 'DiskCleanup'
        $locked.steps[$lockedDisk].enabled = $false
        $locked.page = 'detail'
        $locked.detailStep = 'DiskCleanup'
        $locked.detailCursor = Get-DiskCleanupCustomIndex -State $locked
        $lockedDescriptor = Get-TuiDetailOptionDescriptor -State $locked -StepId 'DiskCleanup' -Index $locked.detailCursor
        $lockedDescriptor.Usable | Should -BeFalse
        $lockedDescriptor.Effective | Should -BeFalse
        $lockedDescriptor.StatusText | Should -Match 'gesperrt'
        Invoke-TuiKey -State $locked -Key (New-CustomUiKey 'Spacebar' ([char]32)) | Out-Null
        $locked.cleanupCustomDirectoriesEnabled | Should -BeFalse
        $locked.page = 'main'
        Get-CustomScreenText (ConvertTo-TuiScreen -State $locked -Width 120 -Height 40) |
            Should -Match '11 \|  \[ \]  \| Datentraegerbereinigung'
    }

    It 'fuehrt die Option unabhaengig vom Hauptpunkt, aber nicht ohne UAC aus' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw
        $scriptText.Contains("`$script:stepEnabled['CustomCleanup'] = [bool]`$script:cleanupCustomDirectoriesEnabled -and (@(`$script:cleanupCustomDirectories).Count -gt 0) -and -not [bool]`$restrictedMode") | Should -Be $true
        $scriptText.Contains("`$script:stepEnabled['CustomCleanup'] = [bool]`$script:stepEnabled['DiskCleanup']") | Should -Be $false
    }

    It 'zeichnet das Eingabefenster mit Hinweisen, Legende und Listeneintraegen' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'DiskCleanup'
        $state.detailCursor = Get-DiskCleanupCustomIndex -State $state
        Open-TuiDirectoryEditor -State $state | Out-Null

        foreach ($height in @(30, 50)) {
            $rows = ConvertTo-TuiScreen -State $state -Width 100 -Height $height -Title 'Titel'
            $rows.Count | Should -BeLessOrEqual ($height - 1)
            $text = Get-CustomScreenText $rows
            $text | Should -Match 'Benutzerdefinierte Verzeichnisse bearbeiten'
            $text | Should -Match ([regex]::Escape('%USERPROFILE%\Documents\temp\'))
            $text | Should -Match 'Enter = neue Zeile'
            $text | Should -Match 'F2 = übernehmen'
            $text | Should -Match 'Esc = verwerfen'
            $text | Should -Match 'F3 = Modus'
            $text | Should -Match 'samt Inhalt'
            $text | Should -Match 'falls leer'
        }

        $state.editor.Error = 'Zeile 1: ungültiger Pfad'
        foreach ($height in @(30, 50)) {
            $rows = ConvertTo-TuiScreen -State $state -Width 100 -Height $height -Title 'Titel'
            $rows.Count | Should -BeLessOrEqual ($height - 1)
            $text = Get-CustomScreenText $rows
            $text | Should -Match 'Zeile 1: ungültiger Pfad'
            $text | Should -Match 'F2 = übernehmen'
            $text | Should -Match 'Esc = verwerfen'
        }
    }
}

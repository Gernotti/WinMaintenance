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
}

Describe 'TUI: Benutzerdefinierte Verzeichnisse' {

    It 'startet mit dem initialen Eintrag und aktivierter Option' {
        $state = New-TuiState
        @($state.cleanupCustomDirectories).Count | Should -Be 1
        $state.cleanupCustomDirectories[0] | Should -Be '%USERPROFILE%\Documents\temp\'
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

    It 'speichert die Liste als JSON-Array und liest sie in beiden Faellen zurueck' {
        $state = New-TuiState
        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_custom_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            Export-TuiConfig -State $state -Path $path
            $raw = Get-Content -LiteralPath $path -Raw
            $raw | Should -Match '"cleanupCustomDirectories"\s*:\s*\['
            @(($raw | ConvertFrom-Json).cleanupCustomDirectories).Count | Should -Be 1

            $loaded = New-TuiState
            Import-TuiConfig -State $loaded -Path $path
            @($loaded.cleanupCustomDirectories).Count | Should -Be 1
            $loaded.cleanupCustomDirectories[0] | Should -Be '%USERPROFILE%\Documents\temp\'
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
    }

    It 'setzt mit F5 den initialen Eintrag und die Aktivierung zurueck' {
        $state = New-TuiState
        $state.cleanupCustomDirectories = @()
        $state.cleanupCustomDirectoriesEnabled = $false
        Reset-TuiState -State $state
        @($state.cleanupCustomDirectories).Count | Should -Be 1
        $state.cleanupCustomDirectories[0] | Should -Be '%USERPROFILE%\Documents\temp\'
        $state.cleanupCustomDirectoriesEnabled | Should -BeTrue
    }

    It 'zeichnet das Eingabefenster mit Hinweisen und Listeneintraegen' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'DiskCleanup'
        $state.detailCursor = Get-DiskCleanupCustomIndex -State $state
        Open-TuiDirectoryEditor -State $state | Out-Null

        $rows = ConvertTo-TuiScreen -State $state -Width 100 -Height 30 -Title 'Titel'
        $text = ($rows | ForEach-Object { ($_.segments | ForEach-Object { $_.text }) -join '' }) -join "`n"
        $text | Should -Match 'Benutzerdefinierte Verzeichnisse bearbeiten'
        $text | Should -Match ([regex]::Escape('%USERPROFILE%\Documents\temp\'))
        $text | Should -Match 'F2 = übernehmen'
    }
}

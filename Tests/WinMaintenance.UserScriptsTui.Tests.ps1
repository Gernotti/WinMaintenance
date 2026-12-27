# Pester-Tests fuer die TUI der benutzereigenen Skripte.

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $repoRoot 'TUI\TUI.State.ps1')
    . (Join-Path $repoRoot 'TUI\TUI.Render.ps1')

    function global:New-UserScriptUiKey {
        param([string]$Name, [char]$Character = [char]0, [switch]$Control)
        return [System.ConsoleKeyInfo]::new($Character, [ConsoleKey]$Name, $false, $false, $Control.IsPresent)
    }
}

Describe 'TUI: Benutzereigene Skripte' {

    It 'enthaelt den Hauptpunkt als letzten Wartungsschritt und ist standardmaessig aus' {
        $state = New-TuiState
        @($state.steps).Count | Should -Be 18
        $ids = @($state.steps | ForEach-Object { $_.id })
        [Array]::IndexOf($ids, 'UserScripts') | Should -Be 17
        [Array]::IndexOf($ids, 'Defrag') | Should -Be 13
        [Array]::IndexOf($ids, 'AvDefinitions') | Should -Be 14
        [Array]::IndexOf($ids, 'WinUpdate') | Should -Be 16
        $state.steps[17].name | Should -Be 'Benutzereigene Skripte'
        $state.steps[17].enabled | Should -BeFalse
        @($state.userScripts).Count | Should -Be 1
        $state.userScripts[0].name | Should -Be 'StartMenüCleaner'
        $state.userScripts[0].admin | Should -BeTrue
        $state.userScripts[0].enabled | Should -BeTrue
        $state.userScripts[0].parameters | Should -Be '-Repair -Backup'
        Test-TuiDetailStep -StepId 'UserScripts' | Should -BeTrue
    }

    It 'zeigt jedes Skript einzeln mit Admin-Hinweis und schaltet es nur bei aktivem Hauptpunkt' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'UserScripts'
        $state.detailCursor = 0

        $descriptor = Get-TuiDetailOptionDescriptor -State $state -StepId 'UserScripts' -Index 0
        $descriptor.Label | Should -Be 'StartMenüCleaner'
        $descriptor.ScriptIndex | Should -Be 0
        $descriptor.ScriptAdmin | Should -BeTrue
        $descriptor.Hint | Should -Match '^Admin · '
        $descriptor.Effective | Should -BeFalse

        Invoke-TuiKey -State $state -Key (New-UserScriptUiKey 'Spacebar' ([char]32)) | Should -Be 'weiter'
        $state.userScripts[0].enabled | Should -BeTrue

        $state.steps[(Find-TuiStepIndex -State $state -Id 'UserScripts')].enabled = $true
        $descriptor = Get-TuiDetailOptionDescriptor -State $state -StepId 'UserScripts' -Index 0
        $descriptor.Effective | Should -BeTrue
        Invoke-TuiKey -State $state -Key (New-UserScriptUiKey 'Spacebar' ([char]32)) | Should -Be 'weiter'
        $state.userScripts[0].enabled | Should -BeFalse
    }

    It 'oeffnet den Listeneditor mit Name, Pfad und Admin und uebernimmt gueltige Eintraege' {
        $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_ustui_' + [guid]::NewGuid().ToString('N'))
        $cmd = Join-Path $base 'aufraeumen.cmd'
        try {
            New-Item -ItemType Directory -Path $base -Force | Out-Null
            Set-Content -LiteralPath $cmd -Value '@echo off' -Encoding Ascii
            $state = New-TuiState
            $state.page = 'detail'
            $state.detailStep = 'UserScripts'
            $state.detailCursor = 0

            Invoke-TuiKey -State $state -Key (New-UserScriptUiKey 'Enter' ([char]13)) | Should -Be 'start'
            Invoke-TuiKey -State $state -Key (New-UserScriptUiKey 'Insert') | Should -Be 'detail-edit'
            Open-TuiDirectoryEditor -State $state | Should -BeTrue
            $state.editor.Kind | Should -Be 'UserScriptList'
            $state.editor.Lines[0] | Should -Be 'StartMenüCleaner | %USERPROFILE%\Documents\QuellCode\OpenCode_default\StartMenüCleaner\Skripte\startmenu.ps1 | ja | -Repair -Backup'

            $state.editor.Lines = @("Aufraeumen | $cmd | nein | -Still `"Wert mit Leerzeichen`"")
            Invoke-TuiEditorKey -State $state -Key (New-UserScriptUiKey 'F2') | Should -Be 'editor-apply'
            @($state.userScripts).Count | Should -Be 1
            $state.userScripts[0].name | Should -Be 'Aufraeumen'
            $state.userScripts[0].admin | Should -BeFalse
            $state.userScripts[0].enabled | Should -BeTrue
            $state.userScripts[0].parameters | Should -Be '-Still "Wert mit Leerzeichen"'
        }
        finally {
            Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'meldet fehlerhafte Zeilen und verwirft mit Escape' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'UserScripts'
        $state.detailCursor = 0
        $previous = @($state.userScripts)

        Open-TuiDirectoryEditor -State $state | Should -BeTrue
        $state.editor.Lines = @('Start | %USERPROFILE%\fehlt.ps1 | ja')
        Invoke-TuiEditorKey -State $state -Key (New-UserScriptUiKey 'F2') | Should -Be 'weiter'
        $state.editor.Error | Should -Match 'Zeile 1'
        $state.editor.Error | Should -Match 'nicht vorhanden'

        $state.editor.Lines = @('Start | C:\temp\x.ps1 | vielleicht')
        Invoke-TuiEditorKey -State $state -Key (New-UserScriptUiKey 'F2') | Should -Be 'weiter'
        $state.editor.Error | Should -Match 'ja oder nein'

        $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_ustui_' + [guid]::NewGuid().ToString('N'))
        $cmd = Join-Path $base 'x.cmd'
        try {
            New-Item -ItemType Directory -Path $base -Force | Out-Null
            Set-Content -LiteralPath $cmd -Value '@echo off' -Encoding Ascii
            $state.editor.Lines = @("Start | $cmd | nein | -Ort `"C:\offen")
            Invoke-TuiEditorKey -State $state -Key (New-UserScriptUiKey 'F2') | Should -Be 'weiter'
            $state.editor.Error | Should -Match 'Anfuehrungszeichen'
        }
        finally {
            Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
        }

        Invoke-TuiEditorKey -State $state -Key (New-UserScriptUiKey 'Escape' ([char]27)) | Should -Be 'editor-cancel'
        $null -eq $state.editor | Should -BeTrue
        @($state.userScripts).Count | Should -Be @($previous).Count
    }

    It 'speichert die Skriptliste als JSON-Array und liest sie zurueck' {
        $state = New-TuiState
        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_ustui_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            Export-TuiConfig -State $state -Path $path
            $raw = Get-Content -LiteralPath $path -Raw
            $raw | Should -Match '"userScripts"\s*:\s*\['
            $config = $raw | ConvertFrom-Json
            @($config.userScripts).Count | Should -Be 1
            $config.userScripts[0].admin | Should -BeTrue
            $config.userScripts[0].enabled | Should -BeTrue
            $config.userScripts[0].parameters | Should -Be '-Repair -Backup'

            $loaded = New-TuiState
            $loaded.userScripts = @()
            Import-TuiConfig -State $loaded -Path $path
            @($loaded.userScripts).Count | Should -Be 1
            $loaded.userScripts[0].name | Should -Be 'StartMenüCleaner'
            $loaded.userScripts[0].admin | Should -BeTrue

            $loaded.userScripts = @()
            Export-TuiConfig -State $loaded -Path $path
            $empty = New-TuiState
            Import-TuiConfig -State $empty -Path $path
            @($empty.userScripts).Count | Should -Be 0
        }
        finally {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }

    It 'verwirft ein Schema mit fehlender oder ungueltiger Skriptliste' {
        $config = ConvertTo-TuiConfigObject -State (New-TuiState)
        $config.PSObject.Properties.Remove('userScripts')
        Test-TuiConfigObject -Config $config | Should -BeFalse

        $config = ConvertTo-TuiConfigObject -State (New-TuiState)
        $config.userScripts = 'kein-array'
        Test-TuiConfigObject -Config $config | Should -BeFalse

        $config = ConvertTo-TuiConfigObject -State (New-TuiState)
        $config.userScripts[0].admin = 'ja'
        Test-TuiConfigObject -Config $config | Should -BeFalse

        $config = ConvertTo-TuiConfigObject -State (New-TuiState)
        $config.userScripts[0].PSObject.Properties.Remove('parameters')
        Test-TuiConfigObject -Config $config | Should -BeFalse
    }

    It 'zeichnet den Skripteditor mit Format-, Tasten- und Ausweghinweis' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'UserScripts'
        $state.detailCursor = 0
        Open-TuiDirectoryEditor -State $state | Out-Null
        foreach ($height in @(30, 50)) {
            $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height $height -Title 'Titel'
            $rows.Count | Should -BeLessOrEqual ($height - 1)
            $text = ($rows | ForEach-Object { ($_.segments | ForEach-Object { $_.text }) -join '' }) -join "`n"
            $text | Should -Match 'Benutzereigene Skripte bearbeiten'
            $text | Should -Match 'Name \| Pfad \| Admin \| Parameter'
            $text | Should -Match 'StartMenüCleaner'
            $text | Should -Match 'Enter = neue Zeile'
            $text | Should -Match 'F2 = übernehmen'
            $text | Should -Match 'Esc = verwerfen'
        }
    }
}

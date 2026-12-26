# Pester-Tests fuer die TUI-Auswahl der Zusatzprogramme.

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $repoRoot 'TUI\TUI.State.ps1')
    . (Join-Path $repoRoot 'TUI\TUI.Render.ps1')

    function global:New-AdditionalProgramUiKey {
        param([string]$Name, [char]$Character = [char]0)
        return [System.ConsoleKeyInfo]::new($Character, [ConsoleKey]$Name, $false, $false, $false)
    }

    function global:Get-AdditionalProgramTestCatalog {
        return @(
            [pscustomobject]@{ Id = 'winget:Test.App'; Name = 'TestApp'; Source = 'winget'; Reference = 'Test.App'; Hint = 'winget · Test.App' },
            [pscustomobject]@{ Id = 'libreoffice'; Name = 'LibreOffice'; Source = 'libreoffice'; Reference = 'Hersteller-MSIs'; Hint = 'Herstellerweg · MSI' }
        )
    }
}

Describe 'TUI: Zusatzprogramme aktualisieren' {

    It 'zeigt jedes Programm einzeln und standardmaessig ausgewaehlt' {
        $state = New-TuiState -AdditionalProgramCatalog (Get-AdditionalProgramTestCatalog)
        $state.page = 'detail'
        $state.detailStep = 'AdditionalPrograms'

        Test-TuiDetailStep -StepId 'AdditionalPrograms' | Should -BeTrue
        @($state.additionalProgramsDisabled).Count | Should -Be 0
        $options = @(Get-TuiDetailOptionList -State $state -StepId 'AdditionalPrograms')
        $options.Count | Should -Be 2
        $options[0].Label | Should -Be 'TestApp'
        $options[0].ProgramId | Should -Be 'winget:Test.App'
        $options[0].Effective | Should -BeTrue
        $options[0].CanToggle | Should -BeTrue
        $options[1].Label | Should -Be 'LibreOffice'
        $options[1].Hint | Should -Match 'MSI'
    }

    It 'schaltet nur das markierte Programm und nur bei aktivem Hauptpunkt' {
        $state = New-TuiState -AdditionalProgramCatalog (Get-AdditionalProgramTestCatalog)
        $state.page = 'detail'
        $state.detailStep = 'AdditionalPrograms'
        $state.detailCursor = 0
        $stepIndex = Find-TuiStepIndex -State $state -Id 'AdditionalPrograms'

        $state.steps[$stepIndex].enabled = $false
        Invoke-TuiKey -State $state -Key (New-AdditionalProgramUiKey 'Spacebar' ([char]32)) | Should -Be 'weiter'
        @($state.additionalProgramsDisabled).Count | Should -Be 0

        $state.steps[$stepIndex].enabled = $true
        Invoke-TuiKey -State $state -Key (New-AdditionalProgramUiKey 'Spacebar' ([char]32)) | Should -Be 'weiter'
        @($state.additionalProgramsDisabled) | Should -Be @('winget:Test.App')
        (Get-TuiDetailOptionDescriptor -State $state -StepId 'AdditionalPrograms' -Index 0).Enabled | Should -BeFalse
        (Get-TuiDetailOptionDescriptor -State $state -StepId 'AdditionalPrograms' -Index 1).Enabled | Should -BeTrue

        Invoke-TuiKey -State $state -Key (New-AdditionalProgramUiKey 'Spacebar' ([char]32)) | Should -Be 'weiter'
        @($state.additionalProgramsDisabled).Count | Should -Be 0
    }

    It 'speichert die Abwahl als JSON-Liste und liest sie zurueck' {
        $state = New-TuiState -AdditionalProgramCatalog (Get-AdditionalProgramTestCatalog)
        $state.additionalProgramsDisabled = @('libreoffice')
        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_additional_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            Export-TuiConfig -State $state -Path $path
            $raw = Get-Content -LiteralPath $path -Raw
            $raw | Should -Match '"additionalProgramsDisabled"\s*:\s*\['
            @(($raw | ConvertFrom-Json).additionalProgramsDisabled) | Should -Be @('libreoffice')

            $loaded = New-TuiState -AdditionalProgramCatalog (Get-AdditionalProgramTestCatalog)
            Import-TuiConfig -State $loaded -Path $path
            @($loaded.additionalProgramsDisabled) | Should -Be @('libreoffice')

            Reset-TuiState -State $loaded
            @($loaded.additionalProgramsDisabled).Count | Should -Be 0
            @($loaded.additionalProgramCatalog).Count | Should -Be 2
        }
        finally {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }

    It 'verwirft ein Schema mit fehlender oder ungueltiger Programmliste' {
        $config = ConvertTo-TuiConfigObject -State (New-TuiState)
        $config.PSObject.Properties.Remove('additionalProgramsDisabled')
        Test-TuiConfigObject -Config $config | Should -BeFalse

        $config = ConvertTo-TuiConfigObject -State (New-TuiState)
        $config.additionalProgramsDisabled = 'winget:Test.App'
        Test-TuiConfigObject -Config $config | Should -BeFalse

        $config = ConvertTo-TuiConfigObject -State (New-TuiState)
        $config.additionalProgramsDisabled = @('')
        Test-TuiConfigObject -Config $config | Should -BeFalse
    }

    It 'zeichnet die Detailseite ohne Listeneditor' {
        $state = New-TuiState -AdditionalProgramCatalog (Get-AdditionalProgramTestCatalog)
        $state.page = 'detail'
        $state.detailStep = 'AdditionalPrograms'
        $state.detailCursor = 0
        $rows = ConvertTo-TuiScreen -State $state -Width 120 -Height 35 -Title 'Titel'
        $text = ($rows | ForEach-Object { ($_.segments | ForEach-Object { $_.text }) -join '' }) -join "`n"

        $text | Should -Match 'Zusatzprogramme aktualisieren'
        $text | Should -Match 'TestApp'
        $text | Should -Match 'LibreOffice'
        (Get-TuiDetailOptionDescriptor -State $state -StepId 'AdditionalPrograms' -Index 0).Editor | Should -Be ''
        Invoke-TuiKey -State $state -Key (New-AdditionalProgramUiKey 'Insert') | Should -Be 'unbehandelt'
    }
}

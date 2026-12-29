# Pester-Tests fuer das Modul WinMaintenance.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Ausfuehren:  Invoke-Pester -Path .\Tests

BeforeAll {

    # Eigenstaendig definieren: Der parallele Pester-Lauf startet jede Datei in
    # einem eigenen Runspace, in dem kein $repoRoot des Aufrufers sichtbar ist.
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $script:manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'
}

Describe 'Modulmanifest WinMaintenance' {

    It 'ist ein gueltiges Manifest' {
        { Test-ModuleManifest -Path $manifest -ErrorAction Stop } | Should -Not -Throw
    }

    It 'hat eine gueltige Version' {
        $m = Test-ModuleManifest -Path $manifest
        $m.Version | Should -Not -BeNullOrEmpty
    }

    It 'exportiert jede Public-Funktion' {
        $m = Test-ModuleManifest -Path $manifest
        $publicFiles = Get-ChildItem (Join-Path $moduleRoot 'Public') -Filter '*.ps1' -ErrorAction SilentlyContinue
        foreach ($f in $publicFiles) {
            $m.ExportedFunctions.Keys -contains $f.BaseName | Should -Be $true
        }
    }
}

Describe 'Modulimport WinMaintenance' {

    It 'laesst sich ohne Fehler importieren' {
        { Import-Module $manifest -Force -ErrorAction Stop } | Should -Not -Throw
    }

    It 'laedt gebuendelt und behaelt die PSScriptRoot-Pfade der Einzeldateien' {
        Import-Module $manifest -Force -ErrorAction Stop
        $expectedVersion = [string](Test-ModuleManifest -Path $manifest).Version
        $values = & (Get-Module WinMaintenance) {
            [pscustomobject]@{
                ModuleVersion = Get-MaintenanceModuleVersion
                PesterVersion = (Get-RequiredPesterVersion).ToString()
                Exported = @(Get-Command -Module WinMaintenance).Count
            }
        }
        $values.ModuleVersion | Should -Be $expectedVersion
        $values.PesterVersion | Should -Be '6.3.0'
        $values.Exported | Should -BeGreaterThan 0
    }

    AfterAll {
        Remove-Module WinMaintenance -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Skripte in Scripts\' {

    BeforeDiscovery {
        $scriptsRoot = Join-Path (Split-Path -Parent $PSScriptRoot) 'Scripts'
        $script:scripts = @(Get-ChildItem $scriptsRoot -Filter '*.ps1')
    }

    It '<Name> ist syntaktisch gueltig' -ForEach @($scripts | ForEach-Object { @{ Name = $_.Name; FullName = $_.FullName } }) {
        $errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($FullName, [ref]$null, [ref]$errors) | Out-Null
        $errors.Count | Should -Be 0
    }
}

Describe 'Zusammenfassung nach Watchdog-Abbruch' {

    It 'nimmt watchdog-abgebrochene Schritte in die Liste der gescheiterten Schritte auf' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        # Im killed-Zweig wird der Schritt nach der Diagnose vermerkt, aber nur
        # wenn kein Benutzerabbruch vorliegt (dann gilt Exit-Code 97).
        $killedStart = $scriptText.IndexOf('        if ($killed) {')
        $killedEnd = $scriptText.IndexOf('if ($null -eq $processExitCode)', $killedStart)
        $killedStart | Should -BeGreaterThan -1
        $killedEnd | Should -BeGreaterThan $killedStart

        $block = $scriptText.Substring($killedStart, $killedEnd - $killedStart)
        $block | Should -Match 'IsNullOrWhiteSpace\(\$abortMessage\)'
        $block | Should -Match 'Add-MaintenanceFailedStep -Name \$DisplayName -Code \$StepExitCode'
    }
}

Describe 'Gescheitertes Schritt-Ereignis im Elternprozess' {

    It 'schreibt bei Exit-Code ungleich 0 ein Failed-Ereignis mit der EventID des Schritts' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $branchStart = $scriptText.IndexOf("        if (`$processExitCode -ne 0) {")
        $branchEnd = $scriptText.IndexOf('        Write-Host "', $scriptText.IndexOf('Add-MaintenanceFailedStep', $branchStart))
        $branchStart | Should -BeGreaterThan -1
        $branchEnd | Should -BeGreaterThan $branchStart

        $block = $scriptText.Substring($branchStart, $branchEnd - $branchStart)
        $block | Should -Match 'Write-MaintenanceStepEvent'
        $block | Should -Match 'Get-StepEventId -StepId \$StepExitCode -Kind Failed'
        $block | Should -Match '-Type Error'
    }
}

Describe 'Zusammenfassung: Store-Fehler' {

    It 'nimmt den Store-Schritt in die Liste der gescheiterten Schritte auf' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText | Should -Match '(?s)if \(\$storeExitCode -ne 0.*?Add-MaintenanceFailedStep -Name ''Microsoft Store Updates'' -Code 16'
    }
}

Describe 'Kontext-Aufgaben' {

    It 'begrenzt die Bereinigung auf die Lauf-Kennung' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw
        $moduleText = Get-Content -LiteralPath (Join-Path $repoRoot 'WinMaintenance\Private\Invoke-UnelevatedCommand.ps1') -Raw

        $scriptText | Should -Match 'maintenanceRunId'
        $scriptText | Should -Match 'WinMaintenance_Context_.*maintenanceRunId'
        $moduleText | Should -Match 'WINMAINTENANCE_RUN_ID'
    }
}

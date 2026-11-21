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

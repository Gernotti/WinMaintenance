# Pester-Tests fuer das Modul WinMaintenance.
# Geschrieben fuer Pester 3.4 (im System vorinstalliert). Bei Umstieg auf Pester 5
# muss die Assertion-Syntax auf "Should -Be" angepasst werden.
#
# Ausfuehren:  Invoke-Pester -Path .\Tests

$repoRoot   = Split-Path -Parent $PSScriptRoot
$moduleRoot = Join-Path $repoRoot 'WinMaintenance'
$manifest   = Join-Path $moduleRoot 'WinMaintenance.psd1'

Describe 'Modulmanifest WinMaintenance' {

    It 'ist ein gueltiges Manifest' {
        { Test-ModuleManifest -Path $manifest -ErrorAction Stop } | Should Not Throw
    }

    It 'hat eine gueltige Version' {
        $m = Test-ModuleManifest -Path $manifest
        $m.Version | Should Not BeNullOrEmpty
    }

    It 'exportiert jede Public-Funktion' {
        $m = Test-ModuleManifest -Path $manifest
        $publicFiles = Get-ChildItem (Join-Path $moduleRoot 'Public') -Filter '*.ps1' -ErrorAction SilentlyContinue
        foreach ($f in $publicFiles) {
            $m.ExportedFunctions.Keys -contains $f.BaseName | Should Be $true
        }
    }
}

Describe 'Modulimport WinMaintenance' {

    It 'laesst sich ohne Fehler importieren' {
        { Import-Module $manifest -Force -ErrorAction Stop } | Should Not Throw
    }

    AfterAll {
        Remove-Module WinMaintenance -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Skripte in Scripts\' {

    $scripts = Get-ChildItem (Join-Path $repoRoot 'Scripts') -Filter '*.ps1'

    foreach ($script in $scripts) {
        It "$($script.Name) ist syntaktisch gueltig" {
            $errors = $null
            [System.Management.Automation.Language.Parser]::ParseFile($script.FullName, [ref]$null, [ref]$errors) | Out-Null
            $errors.Count | Should Be 0
        }
    }
}

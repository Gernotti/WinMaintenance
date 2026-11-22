# Pester-Tests fuer Tools/ToolEnvironment.ps1 (Werkzeug-Caches).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Die Tests arbeiten ausschliesslich unter TestDrive und veraendern keine
# echten Benutzerordner.

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $repoRoot 'Tools\ToolEnvironment.ps1')
}

Describe 'Resolve-ToolLocalAppData' {

    It 'uebernimmt einen absoluten LOCALAPPDATA-Wert' {
        $expected = [IO.Path]::GetFullPath((Join-Path $TestDrive 'LocalAppData'))

        Resolve-ToolLocalAppData -Value $expected -Fallback 'C:\Fallback' -UserProfile 'C:\User' |
            Should -Be $expected
    }

    It 'verwirft einen relativen Wert und nimmt den Fallback' {
        $fallback = [IO.Path]::GetFullPath((Join-Path $TestDrive 'Fallback'))

        Resolve-ToolLocalAppData -Value 'rel\AppData' -Fallback $fallback -UserProfile 'C:\User' |
            Should -Be $fallback
    }

    It 'weicht ohne brauchbaren Fallback auf das Benutzerprofil aus' {
        $profileRoot = [IO.Path]::GetFullPath((Join-Path $TestDrive 'User'))
        $expected = [IO.Path]::GetFullPath((Join-Path $profileRoot 'AppData\Local'))

        Resolve-ToolLocalAppData -Value '' -Fallback 'rel\AppData' -UserProfile $profileRoot |
            Should -Be $expected
    }

    It 'weicht ohne Profil auf den Temp-Ordner aus' {
        $tempRoot = [IO.Path]::GetFullPath((Join-Path $TestDrive 'Temp'))
        $expected = [IO.Path]::GetFullPath((Join-Path $tempRoot 'WinMaintenance\localappdata'))

        Resolve-ToolLocalAppData -Value '' -Fallback '' -UserProfile 'rel\User' -TempPath $tempRoot |
            Should -Be $expected
    }
}

Describe 'Remove-ToolCacheLeftover' {

    It 'entfernt Cache-Rest und leere Elternordner' {
        $repository = Join-Path $TestDrive 'repo'
        $cache = Join-Path $repository 'Microsoft\Windows\PowerShell\ModuleAnalysisCache'
        New-Item -ItemType Directory -Path (Split-Path -Parent $cache) -Force | Out-Null
        Set-Content -LiteralPath $cache -Value 'cache'

        Remove-ToolCacheLeftover -RepositoryRoot $repository

        Test-Path -LiteralPath $cache | Should -Be $false
        Test-Path -LiteralPath (Join-Path $repository 'Microsoft') | Should -Be $false
    }

    It 'laesst fremde Inhalte im Microsoft-Ordner stehen' {
        $repository = Join-Path $TestDrive 'repo-fremd'
        $cacheDirectory = Join-Path $repository 'Microsoft\Windows\PowerShell'
        New-Item -ItemType Directory -Path $cacheDirectory -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $cacheDirectory 'ModuleAnalysisCache') -Value 'cache'
        Set-Content -LiteralPath (Join-Path (Join-Path $repository 'Microsoft') 'hinweis.txt') -Value 'bleibt'

        Remove-ToolCacheLeftover -RepositoryRoot $repository

        Test-Path -LiteralPath (Join-Path $cacheDirectory 'ModuleAnalysisCache') | Should -Be $false
        Test-Path -LiteralPath (Join-Path (Join-Path $repository 'Microsoft') 'hinweis.txt') | Should -Be $true
    }
}

Describe 'Initialize-ToolEnvironment' {

    It 'setzt einen absoluten LOCALAPPDATA-Pfad' {
        $previousLocalAppData = $env:LOCALAPPDATA
        $previousCachePath = $env:PSModuleAnalysisCachePath

        try {
            $env:LOCALAPPDATA = 'rel\AppData'

            Initialize-ToolEnvironment -RepositoryRoot $TestDrive

            [IO.Path]::IsPathRooted($env:LOCALAPPDATA) | Should -Be $true
        }
        finally {
            $env:LOCALAPPDATA = $previousLocalAppData
            $env:PSModuleAnalysisCachePath = $previousCachePath
        }
    }
}

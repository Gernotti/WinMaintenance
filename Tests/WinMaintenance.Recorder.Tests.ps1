# Pester-Tests fuer Tools\Start-RecordedRun.ps1.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

BeforeAll {
    $script:repoRoot = Split-Path -Parent $PSScriptRoot
    $script:starterPath = Join-Path $script:repoRoot 'Tools\Start-RecordedRun.ps1'
    $script:powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
}

Describe 'Start-RecordedRun' {

    It 'erzwingt in einer nicht erhoehten Shell -SkipElevation fuer WinMaintenance' {
        $sourceText = Get-Content -LiteralPath $script:starterPath -Raw

        $sourceText.Contains('if (-not $isAdmin -and ($ScriptArgument -notcontains ''-SkipElevation''))') | Should -Be $true
        $sourceText.Contains("`$maintenanceArguments += '-SkipElevation'") | Should -Be $true
    }

    It 'zeigt im DryRun einer nicht erhoehten Shell den erzwungenen Schalter' {
        $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
            [Security.Principal.WindowsBuiltInRole]::Administrator)
        $output = (& $script:powerShellPath -NoProfile -ExecutionPolicy Bypass -File $script:starterPath -PS5 -DryRun 2>&1 | Out-String)
        $exitCode = $LASTEXITCODE

        $exitCode | Should -Be 0
        if ($isAdmin) {
            $output | Should -Not -Match ' -SkipElevation'
        }
        else {
            $output | Should -Match ' -SkipElevation'
        }
    }

    It 'fuegt -SkipElevation nicht doppelt ein, wenn es bereits uebergeben wird' {
        $output = (& $script:powerShellPath -NoProfile -ExecutionPolicy Bypass -File $script:starterPath -PS5 -DryRun -ScriptArgument @('-SkipElevation') 2>&1 | Out-String)

        $LASTEXITCODE | Should -Be 0
        ([regex]::Matches($output, '-SkipElevation')).Count | Should -Be 1
    }

    It 'waehlt im DryRun standardmaessig die Repo-Quelle' {
        $output = (& $script:powerShellPath -NoProfile -ExecutionPolicy Bypass -File $script:starterPath -PS5 -DryRun 2>&1 | Out-String)

        $LASTEXITCODE | Should -Be 0
        $output | Should -Match 'Quelle\s+:\s+Repo'
        $output | Should -Match ([regex]::Escape('Scripts\WinMaintenance.ps1'))
    }

    It 'nutzt mit -Source Deploy die Einzeldatei-Fassung aus Deploy' {
        $output = (& $script:powerShellPath -NoProfile -ExecutionPolicy Bypass -File $script:starterPath -PS5 -DryRun -Source Deploy 2>&1 | Out-String)

        $LASTEXITCODE | Should -Be 0
        $output | Should -Match 'Quelle\s+:\s+Deploy'
        $output | Should -Match ([regex]::Escape('Deploy\WinMaintenance.ps1'))
        $output | Should -Match ([regex]::Escape('--cwd'))
    }
}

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
    $candidate = 'C:\ProgramData\anaconda3\envs\OpenCode\python.exe'
    $script:recorderPython = if (Test-Path -LiteralPath $candidate) { $candidate } else { $null }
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

    It 'nutzt im DryRun ohne Groessenangabe die automatische Fenstergroesse' {
        $output = (& $script:powerShellPath -NoProfile -ExecutionPolicy Bypass -File $script:starterPath -PS5 -DryRun 2>&1 | Out-String)

        $LASTEXITCODE | Should -Be 0
        $output | Should -Match 'Groesse\s+:\s+automatisch'
        $output | Should -Not -Match '--cols'
        $output | Should -Not -Match '--rows'
    }

    It 'reicht eine explizite Startgroesse an den ConPTY-Recorder durch' {
        $output = (& $script:powerShellPath -NoProfile -ExecutionPolicy Bypass -File $script:starterPath -PS5 -DryRun -Columns 140 -Rows 40 2>&1 | Out-String)

        $LASTEXITCODE | Should -Be 0
        $output | Should -Match 'Groesse\s+:\s+140x40 Spalten x Zeilen \(Startgroesse; Fenster-Resize folgt weiter\)'
        $output | Should -Match '--cols 140 --rows 40'
    }

    It 'zieht mit -RandomSize eine Startgroesse im vorgegebenen Bereich' {
        $output = (& $script:powerShellPath -NoProfile -ExecutionPolicy Bypass -File $script:starterPath -PS5 -DryRun -RandomSize 2>&1 | Out-String)

        $LASTEXITCODE | Should -Be 0
        $output | Should -Match 'Groesse\s+:\s+(\d+)x(\d+) Spalten x Zeilen \(zufaellig, Startgroesse; Fenster-Resize folgt weiter\)'
        $match = [regex]::Match($output, 'Groesse\s+:\s+(\d+)x(\d+) Spalten x Zeilen \(zufaellig')
        $match.Success | Should -Be $true
        $randomColumns = [int]$match.Groups[1].Value
        $randomRows = [int]$match.Groups[2].Value
        ($randomColumns -ge 100 -and $randomColumns -le 140) | Should -Be $true
        ($randomRows -ge 25 -and $randomRows -le 39) | Should -Be $true
        $output | Should -Match ("--cols {0} --rows {1}" -f $randomColumns, $randomRows)
    }

    It 'bricht bei widerspruechlichen Groessenangaben ab' {
        $cases = @(
            @('-Columns', '140'),
            @('-Rows', '40'),
            @('-Columns', '140', '-Rows', '40', '-RandomSize'),
            @('-Columns', '30', '-Rows', '30'),
            @('-Columns', '140', '-Rows', '5')
        )
        foreach ($case in $cases) {
            $output = (& $script:powerShellPath -NoProfile -ExecutionPolicy Bypass -File $script:starterPath -PS5 -DryRun @case 2>&1 | Out-String)
            $LASTEXITCODE | Should -Not -Be 0
            $output | Should -Not -Match '--cols'
        }
    }

    It 'ignoriert die Startgroesse im DryRun bei Plain-Aufzeichnung' {
        $output = (& $script:powerShellPath -NoProfile -ExecutionPolicy Bypass -File $script:starterPath -PS5 -DryRun -Recorder Plain -Columns 140 -Rows 40 2>&1 | Out-String)

        $LASTEXITCODE | Should -Be 0
        $output | Should -Match 'Groesse\s+:\s+entfaellt'
        $output | Should -Not -Match '--cols'
        $output | Should -Not -Match '--rows'
    }

    It 'blendet TUI-Fortschrittsframes aus der Timeline aus, laesst RawANSI aber vollstaendig' -Skip:(-not (Test-Path -LiteralPath 'C:\ProgramData\anaconda3\envs\OpenCode\python.exe')) {
        $root = Join-Path ([IO.Path]::GetTempPath()) ('wm_rec_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $childPath = Join-Path $root 'child.ps1'
        $childText = @'
$esc = [char]27
[Console]::Write('Vorher sichtbar' + "`r`n")
[Console]::Write("${esc}[?25l${esc}[2J${esc}[1;1HTUI-Frame alt")
[Console]::Write("${esc}[?25h")
[Console]::Write("${esc}7${esc}[5;1H Fortschritt 10%${esc}8")
[Console]::Write("${esc}7${esc}[5;1H Fortschritt 90%${esc}8")
[Console]::Write((' ' * 20) + "`r`n" + (' ' * 20) + "${esc}[28;1H" + 'Nachher sichtbar' + "`r`n")
exit 0
'@
        Set-Content -LiteralPath $childPath -Value $childText -Encoding UTF8
        try {
            & $script:recorderPython (Join-Path $script:repoRoot 'Tools\ConPTY-Recorder.py') --log-dir $root --cwd $root --no-input -- powershell.exe -NoProfile -ExecutionPolicy Bypass -File $childPath | Out-Null
            $LASTEXITCODE | Should -Be 0

            $timelinePath = Get-ChildItem -LiteralPath $root -Filter 'WinMaintenance-ConPTY_*.log' | Select-Object -First 1
            $rawPath = Get-ChildItem -LiteralPath $root -Filter 'WinMaintenance-ConPTY-RawANSI_*.log' | Select-Object -First 1
            $timeline = Get-Content -LiteralPath $timelinePath.FullName -Raw -Encoding UTF8
            $raw = Get-Content -LiteralPath $rawPath.FullName -Raw -Encoding UTF8

            $timeline | Should -Match 'Vorher sichtbar'
            $timeline | Should -Match '\] Nachher sichtbar'
            $timeline | Should -Not -Match '\] {2,}Nachher sichtbar'
            $timeline | Should -Match '=== ConPTY-Start:'
            $timeline | Should -Match '=== ConPTY-Ende: .*ExitCode=0 ==='
            $timeline | Should -Not -Match 'Fortschritt 10%'
            $timeline | Should -Not -Match 'TUI-Frame alt'
            $raw | Should -Match 'Fortschritt 10%'
            $raw | Should -Match 'Fortschritt 90%'
            $raw | Should -Match 'TUI-Frame alt'
            ($timeline.Length -lt 2000) | Should -Be $true
        }
        finally {
            Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

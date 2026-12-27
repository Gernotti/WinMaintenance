# Pester-Tests fuer das Deploy-Bundle und den Drift-Check.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).

Describe 'Deploy-Bundle' {

    It 'ist aktuell (Drift-Check)' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $buildScript = Join-Path $repoRoot 'Build\Build-Deploy.ps1'
        # Start-Process aus PowerShell 7 gibt den PS7-PSModulePath an
        # Windows PowerShell 5.1 weiter; Build-Deploy muss das selbst
        # ausgleichen koennen (sonst fehlt Import-PowerShellDataFile).
        $outPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_build_out_' + [guid]::NewGuid().ToString('N') + '.txt')
        $errPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_build_err_' + [guid]::NewGuid().ToString('N') + '.txt')
        try {
            $process = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $buildScript, '-Check') `
                -WorkingDirectory $repoRoot -WindowStyle Hidden -Wait -PassThru -RedirectStandardOutput $outPath -RedirectStandardError $errPath
            $stderr = if (Test-Path -LiteralPath $errPath) { [IO.File]::ReadAllText($errPath) } else { '' }
            $process.ExitCode | Should -Be 0 -Because $stderr
        }
        finally {
            Remove-Item -LiteralPath $outPath, $errPath -Force -ErrorAction SilentlyContinue
        }
    }

    It 'uebernimmt den Parameterblock in das Bundle' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $bundle = Join-Path $repoRoot 'Deploy\WinMaintenance.ps1'
        $tokens = $null
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($bundle, [ref]$tokens, [ref]$errors)

        $errors.Count | Should -Be 0
        $ast.ParamBlock | Should -Not -BeNullOrEmpty
        $names = @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
        foreach ($expected in @('UseSavedConfig', 'AllSteps', 'IncludeAllOptions', 'SkipElevation',
                'SkipWslUpdate', 'SkipRemoteLinuxUpdate', 'NoPasswordPrompt', 'ConfigAction', 'Help')) {
            $names | Should -Contain $expected
        }
    }

    It 'uebernimmt die kommentarbasierte Hilfe an den Anfang des Bundles' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $bundle = Join-Path $repoRoot 'Deploy\WinMaintenance.ps1'
        $text = Get-Content -LiteralPath $bundle -Raw

        # Die Hilfe muss die erste Anweisung sein, sonst findet Get-Help sie nicht.
        $text.TrimStart().StartsWith('<#') | Should -Be $true
        $text.Contains('Vollautomatisches Windows-Wartungsframework.') | Should -Be $true
        $text.Contains('.PARAMETER Help') | Should -Be $true
        $text.Contains('WinMaintenance Deploy-Bundle') | Should -Be $true
        $text.Contains('Quell-Hash: ') | Should -Be $true
    }

    It 'startet als Bundle, extrahiert das Modul und findet die TUI' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $bundle = Join-Path $repoRoot 'Deploy\WinMaintenance.ps1'
        $testDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bundle_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $testDir -Force | Out-Null
        $bundleCopy = Join-Path $testDir 'WinMaintenance.ps1'
        Copy-Item -LiteralPath $bundle -Destination $bundleCopy -Force

        try {
            $engine = (Get-Process -Id $PID).Path

            # Die Smoke-Variable nur im Kindprozess setzen. Ein prozessweites
            # Setzen wuerde bei paralleler Ausfuehrung auch die Kindprozesse
            # anderer Testdateien treffen; diese beenden sich dann sofort mit 0.
            $smokeWrapper = Join-Path $testDir 'smoke.ps1'
            $engineLiteral = $engine.Replace("'", "''")
            $bundleLiteral = $bundleCopy.Replace("'", "''")
            $smokeText = @"
`$env:WINMAINTENANCE_TEST_BUNDLE_SMOKE = '1'
& '$engineLiteral' -NoProfile -ExecutionPolicy Bypass -File '$bundleLiteral'
exit `$LASTEXITCODE
"@
            Set-Content -LiteralPath $smokeWrapper -Value $smokeText -Encoding UTF8
            & $engine -NoProfile -ExecutionPolicy Bypass -File $smokeWrapper
            $LASTEXITCODE | Should -Be 0
            $manifestPath = Join-Path $testDir '.module\WinMaintenance.psd1'
            (Test-Path -LiteralPath $manifestPath) | Should -Be $true
            (Test-Path -LiteralPath (Join-Path $testDir '.module\bundle-source-hash.txt')) | Should -Be $true
            $tuiRoot = Join-Path $testDir '.module\TUI'
            (Test-Path -LiteralPath (Join-Path $tuiRoot 'TUI.ps1')) | Should -Be $true

            # Im Bundle muss die TUI die echte Version finden, nicht 0.0.0.
            $sourceVersion = [string](Import-PowerShellDataFile -LiteralPath (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1')).ModuleVersion
            $bundleVersion = [string](Import-PowerShellDataFile -LiteralPath $manifestPath).ModuleVersion
            $bundleVersion | Should -Be $sourceVersion

            $tuiState = Join-Path $tuiRoot 'TUI.State.ps1'
            # Alle drei Bundle-Pruefungen in einem Kindprozess: Resolver,
            # TUI-Suffix und Modul-Suffix. Drei einzelne Engine-Starts waeren
            # nur zusaetzlicher Prozess- und Importaufwand.
            $command = "& { . '$tuiState'; `$resolved = Resolve-TuiModuleManifest -TuiRoot '$tuiRoot'; `$tuiSuffix = Get-TuiBuildSuffix -ModuleManifest '$manifestPath'; Import-Module '$manifestPath' -Force; `$moduleSuffix = & (Get-Module WinMaintenance) { Get-MaintenanceBuildSuffix }; '{0}|{1}|{2}' -f `$resolved, `$tuiSuffix, `$moduleSuffix }"
            $bundleInfo = @((& $engine -NoProfile -ExecutionPolicy Bypass -Command $command | Out-String).Trim() -split '\|')
            $bundleInfo[0] | Should -Be $manifestPath
            $bundleInfo[1] | Should -Be 'sf'
            $bundleInfo[2] | Should -Be 'sf'
        }
        finally {
            Remove-Item -LiteralPath $testDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'entfernt das extrahierte Modul nach dem Lauf' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $bundle = Join-Path $repoRoot 'Deploy\WinMaintenance.ps1'
        $testDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bundle_cleanup_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $testDir -Force | Out-Null
        $bundleCopy = Join-Path $testDir 'WinMaintenance.ps1'
        Copy-Item -LiteralPath $bundle -Destination $bundleCopy -Force

        try {
            $engine = (Get-Process -Id $PID).Path
            $engineLiteral = $engine.Replace("'", "''")
            $bundleLiteral = $bundleCopy.Replace("'", "''")
            $wrapper = Join-Path $testDir 'cleanup.ps1'
            $wrapperText = @"
`$env:WINMAINTENANCE_TEST_BUNDLE_CLEANUP = '1'
& '$engineLiteral' -NoProfile -ExecutionPolicy Bypass -File '$bundleLiteral'
exit `$LASTEXITCODE
"@
            Set-Content -LiteralPath $wrapper -Value $wrapperText -Encoding UTF8
            & $engine -NoProfile -ExecutionPolicy Bypass -File $wrapper

            $LASTEXITCODE | Should -Be 0
            (Test-Path -LiteralPath (Join-Path $testDir '.module')) | Should -Be $false
        }
        finally {
            Remove-Item -LiteralPath $testDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'behaelt das extrahierte Modul, solange eine andere Bundle-Sitzung aktiv ist' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $bundle = Join-Path $repoRoot 'Deploy\WinMaintenance.ps1'
        $testDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bundle_shared_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $testDir -Force | Out-Null
        $bundleCopy = Join-Path $testDir 'WinMaintenance.ps1'
        Copy-Item -LiteralPath $bundle -Destination $bundleCopy -Force

        try {
            $engine = (Get-Process -Id $PID).Path
            $engineLiteral = $engine.Replace("'", "''")
            $bundleLiteral = $bundleCopy.Replace("'", "''")

            # Modul per Smoke-Lauf extrahieren und liegen lassen.
            $smokeWrapper = Join-Path $testDir 'smoke.ps1'
            $smokeText = @"
`$env:WINMAINTENANCE_TEST_BUNDLE_SMOKE = '1'
& '$engineLiteral' -NoProfile -ExecutionPolicy Bypass -File '$bundleLiteral'
exit `$LASTEXITCODE
"@
            Set-Content -LiteralPath $smokeWrapper -Value $smokeText -Encoding UTF8
            & $engine -NoProfile -ExecutionPolicy Bypass -File $smokeWrapper
            $LASTEXITCODE | Should -Be 0
            $moduleRoot = Join-Path $testDir '.module'
            (Test-Path -LiteralPath (Join-Path $moduleRoot 'WinMaintenance.psd1')) | Should -Be $true

            # Eine weitere aktive Sitzung simulieren (PID des lebenden Testprozesses).
            $foreignSession = Join-Path $moduleRoot 'bundle-session-test.lock'
            Set-Content -LiteralPath $foreignSession -Value ([string]$PID) -Encoding Ascii

            $cleanupWrapper = Join-Path $testDir 'cleanup.ps1'
            $cleanupText = @"
`$env:WINMAINTENANCE_TEST_BUNDLE_CLEANUP = '1'
& '$engineLiteral' -NoProfile -ExecutionPolicy Bypass -File '$bundleLiteral'
exit `$LASTEXITCODE
"@
            Set-Content -LiteralPath $cleanupWrapper -Value $cleanupText -Encoding UTF8
            & $engine -NoProfile -ExecutionPolicy Bypass -File $cleanupWrapper
            $LASTEXITCODE | Should -Be 0
            (Test-Path -LiteralPath $moduleRoot) | Should -Be $true
            (Test-Path -LiteralPath $foreignSession) | Should -Be $true

            # Nach Ende der fremden Sitzung entfernt der naechste Lauf das Modul.
            Remove-Item -LiteralPath $foreignSession -Force
            & $engine -NoProfile -ExecutionPolicy Bypass -File $cleanupWrapper
            $LASTEXITCODE | Should -Be 0
            (Test-Path -LiteralPath $moduleRoot) | Should -Be $false
        }
        finally {
            Remove-Item -LiteralPath $testDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'enthaelt die Modul- und TUI-Pfade' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $bundle = Join-Path $repoRoot 'Deploy\WinMaintenance.ps1'
        $text = Get-Content -LiteralPath $bundle -Raw

        $text.Contains('.module\WinMaintenance.psd1') | Should -Be $true
        $text.Contains('.module\TUI\TUI.ps1') | Should -Be $true
        $text.Contains('.module\TUI\TUI.Abort.ps1') | Should -Be $true
        $text.Contains('Join-Path $PSScriptRoot ''..\WinMaintenance') | Should -Be $false
        $text.Contains('Join-Path $PSScriptRoot ''..\TUI') | Should -Be $false

        # Vor dem Entpacken wird der alte Modulordner entfernt, damit keine
        # Dateien einer frueheren Fassung liegen bleiben.
        $text.Contains('Remove-Item -LiteralPath $deployModuleRoot -Recurse -Force') | Should -Be $true

        # Die Anzeigeversion des Single-File-Builds traegt die Endung 'sf'.
        $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'
        $version = [string](Import-PowerShellDataFile -LiteralPath $manifest).ModuleVersion
        $text.Contains("Version: $version`sf (Single-File)") | Should -Be $true
    }

    It 'hat eine ZIP mit Bundle, README und Lizenzen' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'
        $version = [string](Import-PowerShellDataFile -LiteralPath $manifest).ModuleVersion
        $zipPath = Join-Path $repoRoot ("Deploy\WinMaintenance-{0}.zip" -f $version)
        (Test-Path -LiteralPath $zipPath) | Should -Be $true

        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
        try {
            $names = @($zip.Entries | ForEach-Object { $_.FullName })
            $names | Should -Contain 'WinMaintenance.ps1'
            $names | Should -Contain 'README.md'
            $names | Should -Contain 'LICENSE-MIT'
            $names | Should -Contain 'LICENSE-APACHE'
            $names | Should -Contain 'SHA256SUMS.txt'
        }
        finally {
            $zip.Dispose()
        }
    }
}

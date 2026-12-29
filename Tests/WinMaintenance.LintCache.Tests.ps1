# Pester-Tests fuer den Lint-Cache in Tools/Invoke-Lint.ps1.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Der Test legt eine temporaere PowerShell-Datei mit einem absichtlichen
# PSScriptAnalyzer-Befund an und prueft Cache-Treffer, Cache-Invalidierung
# nach einer Aenderung sowie -NoCache.

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $script:lintScript = Join-Path $repoRoot 'Tools\Invoke-Lint.ps1'
    $script:testRoot = Join-Path ([IO.Path]::GetTempPath()) ('wmint_lintcache_' + [guid]::NewGuid().ToString('N'))
    $script:cacheRoot = Join-Path $script:testRoot 'cache'
    $script:sourceRoot = Join-Path $script:testRoot 'src'
    New-Item -ItemType Directory -Path $script:sourceRoot -Force | Out-Null
    $script:samplePath = Join-Path $script:sourceRoot 'sample.ps1'
}

AfterAll {
    if (Test-Path -LiteralPath $script:testRoot) {
        Remove-Item -LiteralPath $script:testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Lint-Cache (Invoke-Lint.ps1)' {

    It 'liefert denselben Befund aus dem Cache und invalidiert nach einer Aenderung' -Skip:(-not (Get-Command Invoke-ScriptAnalyzer -ErrorAction SilentlyContinue)) {
        $bad = "function Test-Foo {`r`n    `$unused = 1`r`n}"
        Set-Content -LiteralPath $script:samplePath -Value $bad -Encoding UTF8

        $first = @(& $script:lintScript -Path $script:sourceRoot -CacheDirectory $script:cacheRoot -PassThru)
        $first.Count | Should -Be 1
        $first[0].RuleName | Should -Be 'PSUseDeclaredVarsMoreThanAssignments'

        $cacheFiles = @(Get-ChildItem -LiteralPath $script:cacheRoot -Recurse -File -ErrorAction SilentlyContinue)
        $cacheFiles.Count | Should -BeGreaterThan 0

        $second = @(& $script:lintScript -Path $script:sourceRoot -CacheDirectory $script:cacheRoot -PassThru)
        $second.Count | Should -Be 1
        $second[0].RuleName | Should -Be 'PSUseDeclaredVarsMoreThanAssignments'

        # Datei reparieren: Der Cache muss den alten Befund verwerfen.
        $good = "function Test-Foo {`r`n    `$used = 1`r`n    Write-Output `$used`r`n}"
        Set-Content -LiteralPath $script:samplePath -Value $good -Encoding UTF8
        @(& $script:lintScript -Path $script:sourceRoot -CacheDirectory $script:cacheRoot -PassThru).Count | Should -Be 0

        # -NoCache analysiert erneut und findet den wieder eingebauten Fehler.
        Set-Content -LiteralPath $script:samplePath -Value $bad -Encoding UTF8
        $noCache = @(& $script:lintScript -Path $script:sourceRoot -CacheDirectory $script:cacheRoot -PassThru -NoCache)
        $noCache.Count | Should -Be 1
    }

    It 'ordnet Befunde im Sammelaufruf der richtigen Datei zu und cached auch Dateien ohne Befund' -Skip:(-not (Get-Command Invoke-ScriptAnalyzer -ErrorAction SilentlyContinue)) {
        $multiRoot = Join-Path $script:testRoot 'multi'
        $multiCache = Join-Path $script:testRoot 'multi-cache'
        New-Item -ItemType Directory -Path $multiRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $multiRoot 'good.ps1') -Value "function Test-Good { 'ok' }" -Encoding UTF8
        Set-Content -LiteralPath (Join-Path $multiRoot 'bad.ps1') -Value "function Test-Bad {`r`n    `$unused = 1`r`n}" -Encoding UTF8

        $first = @(& $script:lintScript -Path $multiRoot -CacheDirectory $multiCache -PassThru)
        $first.Count | Should -Be 1
        $first[0].RuleName | Should -Be 'PSUseDeclaredVarsMoreThanAssignments'
        $first[0].ScriptName | Should -Be 'bad.ps1'
        @(Get-ChildItem -LiteralPath $multiCache -Recurse -File -ErrorAction SilentlyContinue).Count | Should -Be 2

        $second = @(& $script:lintScript -Path $multiRoot -CacheDirectory $multiCache -PassThru)
        $second.Count | Should -Be 1
        $second[0].ScriptName | Should -Be 'bad.ps1'
    }
}

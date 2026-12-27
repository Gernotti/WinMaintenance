# Prueft die zentrale EventID-/Exit-Code-Uebersicht in EVENTIDS.md gegen den Code.
# Pester 6: Assertion-Syntax "Should -Be".

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $script:eventDocPath = Join-Path $repoRoot 'EVENTIDS.md'

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $script:TestAstCache = @{}
    $script:TestEventIdCache = @{}

    function global:Get-TestEventDoc {
        return Get-Content -LiteralPath $eventDocPath -Raw -Encoding UTF8
    }

    function global:Get-TestAst {
        param([string]$FilePath)
        $stamp = (Get-Item -LiteralPath $FilePath).LastWriteTimeUtc
        if ($script:TestAstCache.ContainsKey($FilePath) -and
            $script:TestAstCache[$FilePath].Stamp -eq $stamp) {
            return $script:TestAstCache[$FilePath].Ast
        }
        $tokens = $null
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($FilePath, [ref]$tokens, [ref]$errors)
        $script:TestAstCache[$FilePath] = @{ Stamp = $stamp; Ast = $ast }
        return $ast
    }

    function global:Get-TestSourceFile {
        if ($null -ne $script:TestSourceFileCache) { return $script:TestSourceFileCache }
        $files = @()
        $files += Get-ChildItem -LiteralPath (Join-Path $repoRoot 'WinMaintenance') -Recurse -File -Filter '*.ps1'
        $files += Get-ChildItem -LiteralPath (Join-Path $repoRoot 'Scripts') -File -Filter '*.ps1'
        $script:TestSourceFileCache = $files
        return $files
    }

    function global:Get-TestCommandArgument {
        param($CommandAst, [string]$ParameterName)
        $elements = @($CommandAst.CommandElements)
        for ($index = 0; $index -lt $elements.Count; $index++) {
            $element = $elements[$index]
            if ($element -is [System.Management.Automation.Language.CommandParameterAst] -and
                $element.ParameterName -eq $ParameterName) {
                if ($index + 1 -lt $elements.Count) {
                    return $elements[$index + 1]
                }
            }
        }
        return $null
    }

    function global:Get-TestEventIdInfo {
        param([string]$FilePath)
        $stamp = (Get-Item -LiteralPath $FilePath).LastWriteTimeUtc
        if ($script:TestEventIdCache.ContainsKey($FilePath) -and
            $script:TestEventIdCache[$FilePath].Stamp -eq $stamp) {
            return $script:TestEventIdCache[$FilePath].Entries
        }

        $ast = Get-TestAst -FilePath $FilePath
        $result = @()
        foreach ($command in $ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.CommandAst] }, $true)) {
            $name = $command.GetCommandName()
            if (@('Write-MaintenanceEvent', 'Write-MaintenanceStepEvent') -notcontains $name) { continue }
            $argument = Get-TestCommandArgument -CommandAst $command -ParameterName 'EventID'
            if ($null -eq $argument) { continue }

            $info = [pscustomobject]@{
                File = $FilePath
                Line = $command.Extent.StartLineNumber
                Literal = $null
                StepId = $null
                Kind = $null
                Dynamic = $false
            }

            if ($argument -is [System.Management.Automation.Language.ParenExpressionAst]) {
                $inner = $argument.Find({
                        param($Node)
                        $Node -is [System.Management.Automation.Language.CommandAst] -and
                        $Node.GetCommandName() -eq 'Get-MaintenanceStepEventId'
                    }, $true) | Select-Object -First 1
                if ($null -ne $inner) {
                    $stepArgument = Get-TestCommandArgument -CommandAst $inner -ParameterName 'StepId'
                    $kindArgument = Get-TestCommandArgument -CommandAst $inner -ParameterName 'Kind'
                    if ($stepArgument -is [System.Management.Automation.Language.ConstantExpressionAst] -or
                        $stepArgument -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                        $info.StepId = [int]$stepArgument.Value
                    }
                    else {
                        $info.Dynamic = $true
                    }
                    if ($kindArgument -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                        $info.Kind = $kindArgument.Value
                    }
                }
            }
            elseif ($argument -is [System.Management.Automation.Language.ConstantExpressionAst] -or
                $argument -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                if ([string]$argument.Value -match '^\d+$') {
                    $info.Literal = [int]$argument.Value
                }
            }

            $result += $info
        }
        $script:TestEventIdCache[$FilePath] = @{ Stamp = $stamp; Entries = $result }
        return $result
    }
}

# Jede Datei wird genau einmal geparst und ausgewertet. Mehrere Tests greifen
# auf dieselben Daten zu; der Zeitstempel verhindert veraltete Treffer, wenn
# die Datei waehrend einer interaktiven Sitzung geaendert wird.

Describe 'EVENTIDS.md: zentrale EventID- und Exit-Code-Uebersicht' {

    BeforeAll {
        $script:doc = Get-TestEventDoc
    }

    It 'dokumentiert alle Literal-EventIDs aus Modul und Skript' {
        $missing = @()
        foreach ($file in Get-TestSourceFile) {
            foreach ($entry in @(Get-TestEventIdInfo -FilePath $file.FullName)) {
                if ($null -eq $entry.Literal) { continue }
                if ($doc -notmatch ('\b' + [string]$entry.Literal + '\b')) {
                    $missing += ('{0}:{1} EventID {2}' -f (Split-Path -Leaf $entry.File), $entry.Line, $entry.Literal)
                }
            }
        }
        ($missing -join ', ') | Should -BeNullOrEmpty
    }

    It 'berechnet jede Schritt-EventID aus Schritt-ID und Ereignisart' {
        $missing = @()
        $kindOffsets = @{
            Start = 0; Complete = 1; Skipped = 2; Failed = 3; Info = 4; Warning = 5; Error = 6
        }
        foreach ($file in Get-TestSourceFile) {
            foreach ($entry in @(Get-TestEventIdInfo -FilePath $file.FullName)) {
                if ($null -eq $entry.StepId -or $null -eq $entry.Kind) { continue }
                $expected = 10000 + ($entry.StepId * 100) + $kindOffsets[$entry.Kind]
                if ($doc -notmatch ('\b' + [string]$expected + '\b')) {
                    $missing += ('{0}:{1} erwartet {2}' -f (Split-Path -Leaf $entry.File), $entry.Line, $expected)
                }
            }
        }
        ($missing -join ', ') | Should -BeNullOrEmpty
    }

    It 'enthaelt fuer jeden Schritt alle sieben Ereignisarten' {
        $section = [regex]::Match($doc, '(?s)## 4\. EventIDs je Schritt(.*?)## 5\.').Groups[1].Value
        $rows = [regex]::Matches($section,
            '(?m)^\|\s*(\d+)\s*\|\s*(\d{5})\s*\|\s*(\d{5})\s*\|\s*(\d{5})\s*\|\s*(\d{5})\s*\|\s*(\d{5})\s*\|\s*(\d{5})\s*\|\s*(\d{5})\s*\|')
        $rows.Count | Should -Be 18

        $problems = @()
        foreach ($row in $rows) {
            $step = [int]$row.Groups[1].Value
            $start = 10000 + ($step * 100)
            for ($offset = 0; $offset -le 6; $offset++) {
                $value = [int]$row.Groups[$offset + 2].Value
                if ($value -ne ($start + $offset)) {
                    $problems += ('Schritt {0}, Versatz {1}: {2} statt {3}' -f $step, $offset, $value, ($start + $offset))
                }
            }
        }
        ($problems -join ', ') | Should -BeNullOrEmpty
    }

    It 'stimmt mit den Schritt-Exit-Codes des Skripts ueberein' {
        $ast = Get-TestAst -FilePath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1')
        $stepIds = @()
        foreach ($command in $ast.FindAll({
                    param($Node)
                    $Node -is [System.Management.Automation.Language.CommandAst] -and
                    $Node.GetCommandName() -eq 'Invoke-MaintenanceStep'
                }, $true)) {
            $argument = Get-TestCommandArgument -CommandAst $command -ParameterName 'StepExitCode'
            if ($argument -is [System.Management.Automation.Language.ConstantExpressionAst] -or
                $argument -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                $stepIds += [int]$argument.Value
            }
        }
        $stepIds = @($stepIds | Sort-Object -Unique)
        # Schritt 16 (Store) laeuft im Benutzerkontext-Block, nicht ueber
        # Invoke-MaintenanceStep; die Tabelle in EVENTIDS.md enthaelt ihn.
        ($stepIds -join ',') | Should -Be (((1..15) + 17 + 18) -join ',')

        $section = [regex]::Match($doc, '(?s)## 2\. Reguläre Exit-Codes(.*?)## 3\.').Groups[1].Value
        $documented = @()
        foreach ($row in [regex]::Matches($section, '(?m)^\|\s*(\d+)\s*\|\s*(\d+)\s*\|')) {
            $position = [int]$row.Groups[1].Value
            $code = [int]$row.Groups[2].Value
            if ($position -ge 1 -and $position -le 18) {
                if ($position -ne $code) {
                    throw "Exit-Code-Tabelle: Position $position hat Code $code."
                }
                $documented += $position
            }
        }
        ($documented -join ',') | Should -Be ((1..18) -join ',')
        $doc | Should -Match '\|\s*99\s*\|'
        $doc | Should -Match '\|\s*98\s*\|'
    }

    It 'dokumentiert den Code 19 fuer eine nicht erreichte Zusammenfassung' {
        $doc | Should -Match '\|\s*19\s*\|\s*19\s*\|'
        $doc.Contains('Die Zusammenfassung ist Position **19**') | Should -Be $true
        $doc.Contains('unkontrollierter Abbruch') | Should -Be $true
    }

    It 'nennt bei jedem Start- und Abschlussaufruf die StepId' {
        $missing = @()
        foreach ($file in Get-TestSourceFile) {
            if ((Split-Path -Leaf $file.FullName) -in @('Start-MaintenanceStep.ps1', 'Complete-MaintenanceStep.ps1')) { continue }
            $ast = Get-TestAst -FilePath $file.FullName
            foreach ($command in $ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.CommandAst] }, $true)) {
                $name = $command.GetCommandName()
                if (@('Start-MaintenanceStep', 'Complete-MaintenanceStep') -notcontains $name) { continue }
                if ($null -eq (Get-TestCommandArgument -CommandAst $command -ParameterName 'StepId')) {
                    $missing += ('{0}:{1} {2}' -f (Split-Path -Leaf $file.FullName), $command.Extent.StartLineNumber, $name)
                }
            }
        }
        ($missing -join ', ') | Should -BeNullOrEmpty
    }

    It 'verwendet keine alten 9xxx-EventIDs mehr' {
        $old = @()
        foreach ($file in Get-TestSourceFile) {
            foreach ($entry in @(Get-TestEventIdInfo -FilePath $file.FullName)) {
                if ($null -ne $entry.Literal -and $entry.Literal -ge 9000 -and $entry.Literal -le 9999) {
                    $old += ('{0}:{1} EventID {2}' -f (Split-Path -Leaf $entry.File), $entry.Line, $entry.Literal)
                }
            }
        }
        ($old -join ', ') | Should -BeNullOrEmpty
    }

    It 'dokumentiert die generischen Ereignisse' {
        foreach ($id in @(1000, 1001, 1999, 2002, 2003, 2004, 2005, 2010, 2011, 2017, 2018, 2020)) {
            $doc | Should -Match ('\b' + $id + '\b')
        }
    }

    It 'berechnet die EventIDs im Modul wie dokumentiert' {
        InModuleScope WinMaintenance {
            BeforeAll {
                (Get-MaintenanceStepEventId -StepId 1 -Kind Start) | Should -Be 10100

                (Get-MaintenanceStepEventId -StepId 11 -Kind Warning) | Should -Be 11105

                (Get-MaintenanceStepEventId -StepId 16 -Kind Error) | Should -Be 11606

                (Get-MaintenanceStepEventId -StepId 17 -Kind Info) | Should -Be 11704

                (Get-MaintenanceStepEventId -StepId 15 -Kind Warning) | Should -Be 11505
            }

        }
    }
}

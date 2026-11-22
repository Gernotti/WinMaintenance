# Kommandozeilenoptionen von Scripts\WinMaintenance.ps1 (Pester 6).
#
# Die Parameterpruefung und die Konfigurationsaktionen laufen vor der
# Rechtepruefung. Die Tests rufen deshalb eine Sandkastenkopie des Skripts
# auf; es erscheint keine UAC-Abfrage und die echte Konfiguration bleibt
# unberuehrt.

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $scriptPath = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
    $powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

    function New-CommandLineSandbox {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
            Justification = 'Legt nur ein temporaeres Testverzeichnis an; der Test raeumt es wieder auf.')]
        [CmdletBinding()]
        param()
        $directory = Join-Path ([IO.Path]::GetTempPath()) ('wmint_cmd_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $directory 'Scripts') -Force | Out-Null
        Copy-Item -LiteralPath $scriptPath -Destination (Join-Path $directory 'Scripts\WinMaintenance.ps1') -Force
        Copy-Item -LiteralPath (Join-Path $repoRoot 'WinMaintenance') -Destination $directory -Recurse -Force
        New-Item -ItemType Directory -Path (Join-Path $directory 'TUI') -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $repoRoot 'TUI\TUI.Abort.ps1') -Destination (Join-Path $directory 'TUI\TUI.Abort.ps1') -Force
        return $directory
    }

    function Invoke-CommandLineSandbox {
        param(
            [Parameter(Mandatory = $true)][string]$Directory,
            [Parameter(Mandatory = $true)][string[]]$Arguments
        )
        & $powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Directory 'Scripts\WinMaintenance.ps1') @Arguments | Out-Null
        return $LASTEXITCODE
    }
}

Describe 'Kommandozeilenoptionen: Deklaration' {

    It 'deklariert alle Parameter im Parameterblock' {
        $tokens = $null
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$errors)

        $names = @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
        foreach ($expected in @('UseSavedConfig', 'AllSteps', 'IncludeAllOptions', 'SkipElevation',
                'SkipWslUpdate', 'NoPasswordPrompt', 'ConfigAction')) {
            $names | Should -Contain $expected
        }
        $errors.Count | Should -Be 0
    }

    It 'prueft SkipWslUpdate ohne Passwortpruefung' {
        $tokens = $null
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$errors)

        $skipWslBranch = $ast.FindAll({
                param($Node)
                $Node -is [System.Management.Automation.Language.IfStatementAst] -and
                $Node.Clauses.Count -gt 0 -and
                $Node.Clauses[0].Item1.Extent.Text -match '\$SkipWslUpdate'
            }, $true) | Select-Object -First 1

        $skipWslBranch | Should -Not -BeNullOrEmpty
        $skipWslBranch.Clauses[0].Item2.Extent.Text | Should -Not -Match 'Confirm-WslSudoCredential'
    }

    It 'prueft NoPasswordPrompt ohne Passwortabfrage' {
        $text = [IO.File]::ReadAllText($scriptPath)
        $text | Should -Match ([regex]::Escape('Confirm-WslSudoCredential -NoPasswordPrompt:$NoPasswordPrompt'))
    }

    It 'gibt die Parameter beim UAC- und Engine-Neustart weiter' {
        $text = [IO.File]::ReadAllText($scriptPath)
        $relaunchLines = @($text -split "`r?`n" | Where-Object { $_ -match '-ArgumentList \$elevatedArguments|-ArgumentList \$engineArguments' })
        $relaunchLines.Count | Should -Be 2
        $text | Should -Match ([regex]::Escape('$relaunchArguments'))
    }

    It 'laesst das TUI-Verhalten bei SkipElevation allein unveraendert' {
        $text = [IO.File]::ReadAllText($scriptPath)
        $text | Should -Match ([regex]::Escape("Where-Object { `$_ -ne 'SkipElevation' }"))
    }
}

Describe 'Kommandozeilenoptionen: Parameterbindung' {

    It 'weist UseSavedConfig zusammen mit AllSteps ab' {
        $sandbox = New-CommandLineSandbox
        try {
            $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-UseSavedConfig', '-AllSteps')
            $exitCode | Should -Not -Be 0
        }
        finally {
            Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'weist ConfigAction zusammen mit einem Laufmodus ab' {
        $sandbox = New-CommandLineSandbox
        try {
            $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Backup', '-AllSteps')
            $exitCode | Should -Not -Be 0
        }
        finally {
            Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'weist IncludeAllOptions ohne AllSteps mit Exit-Code 96 ab' {
        $sandbox = New-CommandLineSandbox
        try {
            $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-IncludeAllOptions')
            $exitCode | Should -Be 96
        }
        finally {
            Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'weist einen unbekannten ConfigAction-Wert ab' {
        $sandbox = New-CommandLineSandbox
        try {
            $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Bogus')
            $exitCode | Should -Not -Be 0
        }
        finally {
            Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'weist den frueheren Namen AllStepsWithOptions ab' {
        $sandbox = New-CommandLineSandbox
        try {
            $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-AllStepsWithOptions')
            $exitCode | Should -Not -Be 0
        }
        finally {
            Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Kommandozeilenoptionen: Konfigurationsaktionen' {

    It 'sichert die Konfiguration nach .json-bak' {
        $sandbox = New-CommandLineSandbox
        try {
            $configPath = Join-Path $sandbox 'Scripts\WinMaintenance.json'
            Set-Content -LiteralPath $configPath -Value '{"steps":[]}' -Encoding UTF8

            $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Backup')
            $exitCode | Should -Be 0

            $backupPath = $configPath + '-bak'
            (Test-Path -LiteralPath $backupPath) | Should -Be $true
            (Get-Content -LiteralPath $backupPath -Raw).Trim() | Should -Be '{"steps":[]}'
        }
        finally {
            Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'meldet ein fehlendes Backup mit Exit-Code 96' {
        $sandbox = New-CommandLineSandbox
        try {
            $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Backup')
            $exitCode | Should -Be 96
        }
        finally {
            Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'tauscht Konfiguration und Sicherung' {
        $sandbox = New-CommandLineSandbox
        try {
            $configPath = Join-Path $sandbox 'Scripts\WinMaintenance.json'
            $backupPath = $configPath + '-bak'
            Set-Content -LiteralPath $configPath -Value 'AKTUELL' -Encoding ASCII
            Set-Content -LiteralPath $backupPath -Value 'SICHERUNG' -Encoding ASCII

            $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Swap')
            $exitCode | Should -Be 0

            (Get-Content -LiteralPath $configPath -Raw).Trim() | Should -Be 'SICHERUNG'
            (Get-Content -LiteralPath $backupPath -Raw).Trim() | Should -Be 'AKTUELL'
        }
        finally {
            Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'loescht die Konfiguration beim Zuruecksetzen' {
        $sandbox = New-CommandLineSandbox
        try {
            $configPath = Join-Path $sandbox 'Scripts\WinMaintenance.json'
            Set-Content -LiteralPath $configPath -Value '{"steps":[]}' -Encoding UTF8

            $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Reset')
            $exitCode | Should -Be 0
            (Test-Path -LiteralPath $configPath) | Should -Be $false
        }
        finally {
            Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'behandelt ein fehlendes Zuruecksetzen ohne Fehler' {
        $sandbox = New-CommandLineSandbox
        try {
            $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Reset')
            $exitCode | Should -Be 0
        }
        finally {
            Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

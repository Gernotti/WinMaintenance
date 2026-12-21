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
    $script:commandLineSandbox = $null

    function Reset-CommandLineSandbox {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
            Justification = 'Entfernt nur temporaere Konfigurationsdateien im Testverzeichnis.')]
        [CmdletBinding()]
        param([Parameter(Mandatory = $true)][string]$Directory)

        Get-ChildItem -LiteralPath (Join-Path $Directory 'Scripts') -Filter 'WinMaintenance.json*' -File -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }

    function New-CommandLineSandbox {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
            Justification = 'Legt nur ein temporaeres Testverzeichnis an; der Test raeumt es wieder auf.')]
        [CmdletBinding()]
        param()
        if ($null -ne $script:commandLineSandbox -and (Test-Path -LiteralPath $script:commandLineSandbox)) {
            Reset-CommandLineSandbox -Directory $script:commandLineSandbox
            return $script:commandLineSandbox
        }
        $directory = Join-Path ([IO.Path]::GetTempPath()) ('wmint_cmd_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $directory 'Scripts') -Force | Out-Null
        Copy-Item -LiteralPath $scriptPath -Destination (Join-Path $directory 'Scripts\WinMaintenance.ps1') -Force
        Copy-Item -LiteralPath (Join-Path $repoRoot 'WinMaintenance') -Destination $directory -Recurse -Force
        New-Item -ItemType Directory -Path (Join-Path $directory 'TUI') -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $repoRoot 'TUI\TUI.Abort.ps1') -Destination (Join-Path $directory 'TUI\TUI.Abort.ps1') -Force
        $script:commandLineSandbox = $directory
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

    function Invoke-CommandLineSandboxCapture {
        param(
            [Parameter(Mandatory = $true)][string]$Directory,
            [Parameter(Mandatory = $true)][string[]]$Arguments
        )
        $output = & $powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Directory 'Scripts\WinMaintenance.ps1') @Arguments 2>&1 | Out-String
        return [pscustomobject]@{
            ExitCode = $LASTEXITCODE
            Output = $output
        }
    }
}

AfterAll {
    if ($null -ne $script:commandLineSandbox) {
        Remove-Item -LiteralPath $script:commandLineSandbox -Recurse -Force -ErrorAction SilentlyContinue
        $script:commandLineSandbox = $null
    }
}
Describe 'Kommandozeilenoptionen: Deklaration' {

    It 'deklariert alle Parameter im Parameterblock' {
        $tokens = $null
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$errors)

        $names = @($ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
        foreach ($expected in @('UseSavedConfig', 'AllSteps', 'IncludeAllOptions', 'SkipElevation',
                'SkipWslUpdate', 'SkipRemoteLinuxUpdate', 'NoPasswordPrompt', 'DisableWatchdog', 'ConfigAction', 'Help')) {
            $names | Should -Contain $expected
        }
        $errors.Count | Should -Be 0
    }

    It 'prueft SkipRemoteLinuxUpdate ohne Passwortpruefung' {
        $tokens = $null
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$errors)

        $skipRemoteBranch = $ast.FindAll({
                param($Node)
                $Node -is [System.Management.Automation.Language.IfStatementAst] -and
                $Node.Clauses.Count -gt 0 -and
                $Node.Clauses[0].Item1.Extent.Text -match '\$remoteLinuxSkipRequested'
            }, $true) | Select-Object -First 1

        $skipRemoteBranch | Should -Not -BeNullOrEmpty
        $skipRemoteBranch.Clauses[0].Item2.Extent.Text | Should -Not -Match 'Confirm-RemoteLinuxSudoCredential'
        $text = [IO.File]::ReadAllText($scriptPath)
        $text | Should -Match ([regex]::Escape('Confirm-RemoteLinuxSudoCredential -DeviceId $remoteDeviceId -NoPasswordPrompt:([bool]$NoPasswordPrompt)'))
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

    It 'verwirft ungueltige Konfigurations-JSON mit kurzem Hinweis auf Standardwerte' {
        $text = [IO.File]::ReadAllText($scriptPath)
        $text.Contains('function Test-MaintenanceConfigObject') | Should -Be $true
        $text.Contains("'WinMaintenance.json ungueltig - Standardwerte werden verwendet.'") | Should -Be $true
        $text.Contains("if (`$null -eq `$cfg -or -not (Test-MaintenanceConfigObject -Config `$cfg))") | Should -Be $true
        $text | Should -Not -Match "Aeltere Konfigurationen fuehrten den Schritt unter 'Steam'"
        $text | Should -Not -Match "if \(\`$stepId -eq 'Steam'\)"
    }

    It 'gibt die Parameter beim UAC- und Engine-Neustart weiter' {
        $text = [IO.File]::ReadAllText($scriptPath)
        $relaunchLines = @($text -split "`r?`n" | Where-Object { $_ -match '-ArgumentList \$elevatedArguments' })
        $relaunchLines.Count | Should -Be 1
        $text | Should -Match ([regex]::Escape('$relaunchArguments'))
        $text | Should -Match ([regex]::Escape("'DisableWatchdog'"))
    }

    It 'gibt den urspruenglichen Aufrufkontext beim UAC- und Engine-Neustart weiter' {
        $text = [IO.File]::ReadAllText($scriptPath)
        ([regex]::Matches($text, [regex]::Escape('-InvocationContext $invocationContext'))).Count | Should -Be 1
        $text | Should -Match ([regex]::Escape('$invocationContext = ''unelevated-uac'''))
        $text | Should -Match ([regex]::Escape('Ausfuehrung: $currentEngineLabel'))
        $text.Contains('-and $_ -ne ''InvocationContext''') | Should -Be $true
    }

    It 'laesst das TUI-Verhalten bei DisableWatchdog allein unveraendert' {
        $text = [IO.File]::ReadAllText($scriptPath)
        $text.Contains('-and $_ -ne ''DisableWatchdog''') | Should -Be $true
        $text.Contains("'-DisableWatchdog'") | Should -Be $true
    }

    It 'laesst das TUI-Verhalten bei SkipElevation allein unveraendert' {
        $text = [IO.File]::ReadAllText($scriptPath)
        $text.Contains('-ne ''SkipElevation'' -and $_ -ne ''DisableWatchdog''') | Should -Be $true
    }
}

Describe 'Kommandozeilenoptionen: Hilfe' {

    It 'zeigt Syntax und alle Startparameter mit -Help an und endet mit Exit-Code 0' {
        $sandbox = New-CommandLineSandbox
        $result = Invoke-CommandLineSandboxCapture -Directory $sandbox -Arguments @('-Help')
        $text = [string]$result.Output

        $result.ExitCode | Should -Be 0
        $text | Should -Match ([regex]::Escape('Vollautomatisches Windows-Wartungsframework.'))
        foreach ($name in @('UseSavedConfig', 'AllSteps', 'IncludeAllOptions', 'SkipElevation',
                'SkipWslUpdate', 'SkipRemoteLinuxUpdate', 'NoPasswordPrompt', 'DisableWatchdog', 'ConfigAction', 'Help')) {
            $text | Should -Match ([regex]::Escape("-$name"))
        }
    }

    It 'liefert Beispiele und die gueltigen ConfigAction-Werte' {
        $sandbox = New-CommandLineSandbox
        $result = Invoke-CommandLineSandboxCapture -Directory $sandbox -Arguments @('-Help')
        $text = [string]$result.Output

        $result.ExitCode | Should -Be 0
        $text | Should -Match ([regex]::Escape('-ConfigAction Backup'))
        $text | Should -Match ([regex]::Escape('Reset loescht WinMaintenance.json'))
        $text | Should -Match ([regex]::Escape('WinMaintenance.json-bak'))
    }

    It 'hat Vorrang vor einem Laufmodus' {
        $sandbox = New-CommandLineSandbox
        $result = Invoke-CommandLineSandboxCapture -Directory $sandbox -Arguments @('-Help', '-AllSteps')
        $text = [string]$result.Output

        $result.ExitCode | Should -Be 0
        $text | Should -Match ([regex]::Escape('Vollautomatisches Windows-Wartungsframework.'))
    }

    It 'kennt die Kurzform -h' {
        $sandbox = New-CommandLineSandbox
        $result = Invoke-CommandLineSandboxCapture -Directory $sandbox -Arguments @('-h')
        $text = [string]$result.Output

        $result.ExitCode | Should -Be 0
        $text | Should -Match ([regex]::Escape('-UseSavedConfig'))
        $text | Should -Match ([regex]::Escape('-ConfigAction'))
    }

    It 'beantwortet -? mit der kurzen Standardhilfe von PowerShell' {
        $sandbox = New-CommandLineSandbox
        $script = Join-Path $sandbox 'Scripts\WinMaintenance.ps1'
        $command = "& '$script' -?"
        $output = & $powershell -NoProfile -ExecutionPolicy Bypass -Command $command 2>&1 | Out-String
        $exitCode = $LASTEXITCODE
        $text = [string]$output

        $exitCode | Should -Be 0
        $text | Should -Match ([regex]::Escape('Vollautomatisches Windows-Wartungsframework.'))
        $text | Should -Match ([regex]::Escape('-Help'))
    }
}

Describe 'Kommandozeilenoptionen: Parameterbindung' {

    It 'weist UseSavedConfig zusammen mit AllSteps ab' {
        $sandbox = New-CommandLineSandbox
        $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-UseSavedConfig', '-AllSteps')
        $exitCode | Should -Not -Be 0
    }

    It 'weist ConfigAction zusammen mit einem Laufmodus ab' {
        $sandbox = New-CommandLineSandbox
        $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Backup', '-AllSteps')
        $exitCode | Should -Not -Be 0
    }

    It 'weist IncludeAllOptions ohne AllSteps mit Exit-Code 96 ab' {
        $sandbox = New-CommandLineSandbox
        $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-IncludeAllOptions')
        $exitCode | Should -Be 96
    }

    It 'weist einen unbekannten ConfigAction-Wert ab' {
        $sandbox = New-CommandLineSandbox
        $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Bogus')
        $exitCode | Should -Not -Be 0
    }

    It 'weist den frueheren Namen AllStepsWithOptions ab' {
        $sandbox = New-CommandLineSandbox
        $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-AllStepsWithOptions')
        $exitCode | Should -Not -Be 0
    }
}

Describe 'Kommandozeilenoptionen: Konfigurationsaktionen' {

    It 'sichert die Konfiguration nach .json-bak' {
        $sandbox = New-CommandLineSandbox
        $configPath = Join-Path $sandbox 'Scripts\WinMaintenance.json'
        Set-Content -LiteralPath $configPath -Value '{"steps":[]}' -Encoding UTF8

        $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Backup')
        $exitCode | Should -Be 0

        $backupPath = $configPath + '-bak'
        (Test-Path -LiteralPath $backupPath) | Should -Be $true
        (Get-Content -LiteralPath $backupPath -Raw).Trim() | Should -Be '{"steps":[]}'
    }

    It 'meldet ein fehlendes Backup mit Exit-Code 96' {
        $sandbox = New-CommandLineSandbox
        $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Backup')
        $exitCode | Should -Be 96
    }

    It 'tauscht Konfiguration und Sicherung' {
        $sandbox = New-CommandLineSandbox
        $configPath = Join-Path $sandbox 'Scripts\WinMaintenance.json'
        $backupPath = $configPath + '-bak'
        Set-Content -LiteralPath $configPath -Value 'AKTUELL' -Encoding ASCII
        Set-Content -LiteralPath $backupPath -Value 'SICHERUNG' -Encoding ASCII

        $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Swap')
        $exitCode | Should -Be 0

        (Get-Content -LiteralPath $configPath -Raw).Trim() | Should -Be 'SICHERUNG'
        (Get-Content -LiteralPath $backupPath -Raw).Trim() | Should -Be 'AKTUELL'
    }

    It 'loescht die Konfiguration beim Zuruecksetzen' {
        $sandbox = New-CommandLineSandbox
        $configPath = Join-Path $sandbox 'Scripts\WinMaintenance.json'
        Set-Content -LiteralPath $configPath -Value '{"steps":[]}' -Encoding UTF8

        $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Reset')
        $exitCode | Should -Be 0
        (Test-Path -LiteralPath $configPath) | Should -Be $false
    }

    It 'behandelt ein fehlendes Zuruecksetzen ohne Fehler' {
        $sandbox = New-CommandLineSandbox
        $exitCode = Invoke-CommandLineSandbox -Directory $sandbox -Arguments @('-ConfigAction', 'Reset')
        $exitCode | Should -Be 0
    }
}

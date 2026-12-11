# Pester-Tests fuer die Rechtekontexte von Chocolatey und Conda.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Ausfuehren:  Invoke-Pester -Path .\Tests
#
# Choco muss erhoeht laufen, Conda ausschliesslich im Benutzerkontext.
# Die Tests pruefen die Verzweigung, nicht die echte UAC-/Task-Scheduler-
# Ausfuehrung (diese wird separat verifiziert).

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

    function global:Write-CondaMockScript {
        param(
            [Parameter(Mandatory = $true)][string]$Path,
            [Parameter(Mandatory = $true)][string]$CallsPath,
            [Parameter(Mandatory = $true)][string]$BasePath,
            [string[]]$EnvironmentPaths = @(),
            [string]$FailEnvironment = '',
            # Optionale Zeile auf stderr, z. B. ein urllib3-Retry-Hinweis.
            [string]$StderrLine = ''
        )

        $baseJson = $BasePath.Replace('\', '\\')
        $allJson = @($baseJson) + @($EnvironmentPaths | ForEach-Object { $_.Replace('\', '\\') })
        $envsLine = '{"envs":["' + ($allJson -join '","') + '"]}'
        $infoLine = '{"root_prefix":"' + $baseJson + '"}'

        $failBlock = ''
        if ($FailEnvironment) {
            $failBlock = @"
echo %* | findstr /C:"\$FailEnvironment" >nul
if not errorlevel 1 (
echo Mock conda: %*
exit /b 1
)
"@
        }

        $stderrBlock = ''
        if ($StderrLine) {
            $stderrBlock = "echo $StderrLine 1>&2"
        }

        $content = @"
@echo off
echo %*>>"$CallsPath"
echo %* | findstr /C:"env list" >nul
if not errorlevel 1 (
echo $envsLine
exit /b 0
)
echo %* | findstr /C:"info --json" >nul
if not errorlevel 1 (
echo $infoLine
exit /b 0
)
$stderrBlock
$failBlock
echo Mock conda: %*
exit /b 0
"@

        Set-Content -LiteralPath $Path -Value $content -Encoding Ascii
    }
}

# Erzeugt einen Conda-Mock (cmd), der info/env list als JSON beantwortet,
# Aufrufe mitschreibt und optional ein Environment fehlschlagen laesst.

Describe 'Test-IsElevated / Test-IsUnelevated' {

    InModuleScope WinMaintenance {

        It 'Test-IsUnelevated ist die Umkehrung von Test-IsElevated (erhoeht)' {
            Mock Test-IsElevated { $true }
            (Test-IsUnelevated) | Should -Be $false
        }

        It 'Test-IsUnelevated ist die Umkehrung von Test-IsElevated (nicht erhoeht)' {
            Mock Test-IsElevated { $false }
            (Test-IsUnelevated) | Should -Be $true
        }
    }
}

Describe 'Invoke-ElevatedCommand (fensterloser Start)' {

    InModuleScope WinMaintenance {

        It 'startet den Wrapper ueber conhost --headless und gibt den Exit-Code zurueck' {
            $staging = Join-Path ([IO.Path]::GetTempPath()) ('wmint_ctx_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $staging -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $staging 'invoke.ps1') -Value '# wrapper' -Encoding UTF8
            Set-Content -LiteralPath (Join-Path $staging 'exitcode.txt') -Value '0' -Encoding Ascii
            Mock New-ContextCommandWrapper {
                [pscustomobject]@{
                    Directory = $staging
                    WrapperPath = (Join-Path $staging 'invoke.ps1')
                    LogPath = (Join-Path $staging 'output.log')
                    ErrorLogPath = (Join-Path $staging 'error.log')
                    ExitCodePath = (Join-Path $staging 'exitcode.txt')
                }
            }
            $script:wrapperWriteBlocked = $false
            Mock Start-Process {
                try {
                    $handle = [IO.File]::Open((Join-Path $staging 'invoke.ps1'), 'Open', 'Write', 'None')
                    $handle.Dispose()
                }
                catch {
                    $script:wrapperWriteBlocked = $true
                }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_elevated_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $code = Invoke-ElevatedCommand -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') `
                    -ArgumentList @('/c', 'exit 0') -LogFile $logFile

                $code | Should -Be 0
                $script:wrapperWriteBlocked | Should -Be $true
                Should -Invoke Start-Process -Times 1 -Exactly -Scope It -ParameterFilter {
                    $FilePath -eq (Join-Path $env:SystemRoot 'System32\conhost.exe') -and
                    $ArgumentList -match '^--headless' -and
                    $Verb -eq 'RunAs'
                }
            }
            finally {
                Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Variable -Name wrapperWriteBlocked -Scope Script -ErrorAction SilentlyContinue
            }
        }

        It 'bricht ab, wenn der Wrapper keine Markerdatei hinterlaesst' {
            $staging = Join-Path ([IO.Path]::GetTempPath()) ('wmint_ctx_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $staging -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $staging 'invoke.ps1') -Value '# wrapper' -Encoding UTF8
            Mock New-ContextCommandWrapper {
                [pscustomobject]@{
                    Directory = $staging
                    WrapperPath = (Join-Path $staging 'invoke.ps1')
                    LogPath = (Join-Path $staging 'output.log')
                    ErrorLogPath = (Join-Path $staging 'error.log')
                    ExitCodePath = (Join-Path $staging 'exitcode.txt')
                }
            }
            Mock Start-Process { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_elevated_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $message = ''
                try {
                    Invoke-ElevatedCommand -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') `
                        -ArgumentList @('/c', 'exit 0') -LogFile $logFile
                }
                catch {
                    $message = $_.Exception.Message
                }
                $message | Should -Match 'Markerdatei fehlt'
            }
            finally {
                Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'New-ContextCommandWrapper (Signale und PID)' {

    InModuleScope WinMaintenance {

        It 'setzt die Abbruchsignale, schreibt die PID und prueft den Elternprozess' {
            $pidPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_pid_' + [guid]::NewGuid().ToString('N') + '.pid')
            $context = $null
            try {
                $context = New-ContextCommandWrapper -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') `
                    -ArgumentList @('/c', 'exit 0') -WorkingDirectory $env:TEMP `
                    -EnvironmentVariables @{ WINMAINTENANCE_ABORT_SIGNAL = 'C:\temp\abort.txt' } `
                    -PidPath $pidPath -ParentProcessId 1234

                $text = Get-Content -LiteralPath $context.WrapperPath -Raw
                $text.Contains("`$env:WINMAINTENANCE_ABORT_SIGNAL = 'C:\temp\abort.txt'") | Should -Be $true
                $text.Contains('Set-Content -LiteralPath') | Should -Be $true
                $text.Contains($pidPath) | Should -Be $true
                $text.Contains('$parentPid = 1234') | Should -Be $true
                $text.Contains('Get-Process -Id') | Should -Be $true
            }
            finally {
                if ($null -ne $context) {
                    Remove-Item -LiteralPath $context.Directory -Recurse -Force -ErrorAction SilentlyContinue
                }
                Remove-Item -LiteralPath $pidPath -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-ChocolateyPackage (Rechtekontext)' {

    InModuleScope WinMaintenance {

        BeforeAll {
            function choco {
                param()
                $global:LASTEXITCODE = 0
                Write-Verbose 'Test-Stub choco'
            }
        }

        It 'fuehrt choco direkt aus, wenn der Prozess erhoeht ist' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'choco'; CommandType = [System.Management.Automation.CommandTypes]::Application; Source = 'C:\fake\choco.exe' } } -ParameterFilter { $Name -eq 'choco' }
            Mock Test-IsElevated { $true }
            Mock Invoke-ElevatedCommand { 0 }
            Mock choco { $global:LASTEXITCODE = 0; 'Mock: choco upgrade' }
            Mock Stop-InstallerStartedApplication { }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-ChocolateyPackage

                Should -Invoke choco -Times 1 -Exactly
                Should -Invoke Invoke-ElevatedCommand -Times 0 -Exactly
                Should -Invoke Stop-InstallerStartedApplication -Times 1 -Exactly
                (Test-Path -LiteralPath $logFile) | Should -Be $true
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Mock: choco upgrade'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erhoeht choco, wenn der Prozess nicht erhoeht ist' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'choco'; CommandType = [System.Management.Automation.CommandTypes]::Application; Source = 'C:\fake\choco.exe' } } -ParameterFilter { $Name -eq 'choco' }
            Mock Test-IsElevated { $false }
            Mock Invoke-ElevatedCommand { 0 }
            Mock choco { $global:LASTEXITCODE = 0; 'Mock: choco upgrade' }
            Mock Stop-InstallerStartedApplication { }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-ChocolateyPackage

                Should -Invoke Invoke-ElevatedCommand -Times 1 -Exactly -ParameterFilter {
                    $FilePath -eq 'C:\fake\choco.exe' -and $ArgumentList -contains 'upgrade'
                }
                Should -Invoke Stop-InstallerStartedApplication -Times 1 -Exactly
                # Abschnittsueberschrift wird geschrieben, die Befehlsausgabe nicht.
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Chocolatey Upgrade'
                (Get-Content -LiteralPath $logFile -Raw) | Should -Not -Match 'Mock: choco upgrade'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt choco mit Warnung 10605, wenn es nicht gefunden wird' {
            Mock Write-EventLog { }
            Mock Get-Command { $null } -ParameterFilter { $Name -eq 'choco' }
            Mock choco { $global:LASTEXITCODE = 0; 'Mock: choco upgrade' }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-ChocolateyPackage -WarningAction SilentlyContinue } | Should -Not -Throw

                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match '=== Chocolatey Upgrade \|'
                $content | Should -Match 'Grund: Chocolatey \(choco\) nicht gefunden'
                $content | Should -Match '=== Chocolatey Upgrade uebersprungen \|'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 10605 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wiederholt nach Exit-Code 1618 einmal und schliesst dann erfolgreich ab' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'choco'; CommandType = [System.Management.Automation.CommandTypes]::Application; Source = 'C:\fake\choco.exe' } } -ParameterFilter { $Name -eq 'choco' }
            Mock Test-IsElevated { $true }
            Mock Stop-InstallerStartedApplication { }
            Mock Wait-MsiInstallIdle { $true }
            $script:testChocoCalls = 0
            Mock choco {
                $script:testChocoCalls++
                $global:LASTEXITCODE = if ($script:testChocoCalls -eq 1) { 1618 } else { 0 }
                'Mock: choco upgrade'
            }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-ChocolateyPackage } | Should -Not -Throw

                Should -Invoke choco -Times 2 -Exactly
                Should -Invoke Wait-MsiInstallIdle -Times 1 -Exactly
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'Exit-Code 1618'
                $content | Should -Match 'wiederhole das Upgrade einmal'
                $content | Should -Match 'Chocolatey Upgrade erledigt'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 10601 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Information
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt bei erneutem Exit-Code 1618 statt den Lauf scheitern zu lassen' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'choco'; CommandType = [System.Management.Automation.CommandTypes]::Application; Source = 'C:\fake\choco.exe' } } -ParameterFilter { $Name -eq 'choco' }
            Mock Test-IsElevated { $true }
            Mock Stop-InstallerStartedApplication { }
            Mock Wait-MsiInstallIdle { $true }
            Mock Test-PendingReboot { [pscustomobject]@{ Pending = $true; Reasons = @('Windows Update') } }
            Mock choco { $global:LASTEXITCODE = 1618; 'Mock: choco upgrade' }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-ChocolateyPackage } | Should -Not -Throw

                Should -Invoke choco -Times 2 -Exactly
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'Neustart ist ausstehend'
                $content | Should -Match 'Beim naechsten Lauf erneut versuchen'
                $content | Should -Match '=== Chocolatey Upgrade uebersprungen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 10602 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Information
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wirft bei einem Exit-Code ungleich 0' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'choco'; CommandType = [System.Management.Automation.CommandTypes]::Application; Source = 'C:\fake\choco.exe' } } -ParameterFilter { $Name -eq 'choco' }
            Mock Test-IsElevated { $true }
            Mock choco { $global:LASTEXITCODE = 1; 'Mock: choco upgrade' }
            Mock Stop-InstallerStartedApplication { }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                $thrown = $null
                try { Update-ChocolateyPackage } catch { $thrown = $_.Exception.Message }
                $thrown | Should -Match 'fehlgeschlagen'
                # Die Bereinigung laeuft auch nach einem fehlgeschlagenen Upgrade.
                Should -Invoke Stop-InstallerStartedApplication -Times 1 -Exactly
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 10606 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Resolve-CondaExecutable' {

    InModuleScope WinMaintenance {

        It 'bevorzugt den expliziten CondaRoot' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conda_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path (Join-Path $root 'Scripts') -Force | Out-Null
            $exe = Join-Path $root 'Scripts\conda.exe'
            Set-Content -LiteralPath $exe -Value '' -Encoding Ascii

            try {
                (Resolve-CondaExecutable -CondaRoot $root) | Should -Be $exe
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'nutzt CONDA_EXE, wenn gesetzt' {
            $exe = Join-Path ([IO.Path]::GetTempPath()) ('conda_' + [guid]::NewGuid().ToString('N') + '.exe')
            Set-Content -LiteralPath $exe -Value '' -Encoding Ascii
            $oldCondaExe = $env:CONDA_EXE
            $oldCondaRoot = $env:_CONDA_ROOT
            $env:CONDA_EXE = $exe
            $env:_CONDA_ROOT = $null

            try {
                (Resolve-CondaExecutable) | Should -Be $exe
            }
            finally {
                $env:CONDA_EXE = $oldCondaExe
                $env:_CONDA_ROOT = $oldCondaRoot
                Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
            }
        }

        It 'nutzt _CONDA_ROOT, wenn CONDA_EXE nicht gesetzt ist' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conda_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path (Join-Path $root 'Scripts') -Force | Out-Null
            $exe = Join-Path $root 'Scripts\conda.exe'
            Set-Content -LiteralPath $exe -Value '' -Encoding Ascii
            $oldCondaExe = $env:CONDA_EXE
            $oldCondaRoot = $env:_CONDA_ROOT
            $env:CONDA_EXE = $null
            $env:_CONDA_ROOT = $root

            try {
                (Resolve-CondaExecutable) | Should -Be $exe
            }
            finally {
                $env:CONDA_EXE = $oldCondaExe
                $env:_CONDA_ROOT = $oldCondaRoot
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-CondaPackage (erweitertes Update)' {

    InModuleScope WinMaintenance {

        It 'aktualisiert zuerst conda und danach alle Environments ausser base' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            Mock Invoke-UnelevatedScript { 0 }
            $script:MaintenanceForceCurrentContext = $false

            $workDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conda_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $workDir | Out-Null
            $condaMock = Join-Path $workDir 'conda.cmd'
            $callsFile = Join-Path $workDir 'calls.txt'
            $basePath = Join-Path $workDir 'conda_base'
            $envA = Join-Path $basePath 'envs\EnvA'
            $envB = Join-Path $basePath 'envs\EnvB'
            $logFile = Join-Path $workDir 'log.txt'
            Write-CondaMockScript -Path $condaMock -CallsPath $callsFile -BasePath $basePath -EnvironmentPaths @($envA, $envB)
            Mock Resolve-CondaExecutable { $condaMock }
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CondaPackage

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Conda Update'
                $log | Should -Match 'Conda Environment: EnvA'
                $log | Should -Match 'Conda Environment: EnvB'

                $callLines = @(Get-Content -LiteralPath $callsFile)
                (@($callLines -match 'update conda -y')).Count | Should -Be 1
                (@($callLines -match [regex]::Escape("update --all -y -p $envA"))).Count | Should -Be 1
                (@($callLines -match [regex]::Escape("update --all -y -p $envB"))).Count | Should -Be 1
                (@($callLines | Where-Object { $_ -match ('-p ' + [regex]::Escape($basePath) + '$') })).Count | Should -Be 0
                Should -Invoke Invoke-UnelevatedScript -Times 0 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fasst wiederholte Conda-Zeilen im Log zusammen' {
            Mock Write-EventLog { }

            $workDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conda_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $workDir | Out-Null
            $condaMock = Join-Path $workDir 'conda.cmd'
            $logFile = Join-Path $workDir 'log.txt'
            $environmentPath = Join-Path $workDir 'envs\EnvA'
            $repeatedLine = 'the constraint python 3.15.* cannot be fulfilled'
            $content = @"
@echo off
echo $repeatedLine
echo $repeatedLine
echo $repeatedLine
exit /b 0
"@
            [IO.File]::WriteAllText($condaMock, $content, (New-Object Text.UTF8Encoding $false))

            try {
                $result = Update-CondaEnvironment -CondaPath $condaMock -EnvironmentPath $environmentPath -LogPath $logFile

                $result.Success | Should -Be $true
                $log = Get-Content -LiteralPath $logFile -Raw
                ([regex]::Matches($log, [regex]::Escape($repeatedLine))).Count | Should -Be 1
            }
            finally {
                Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'aktualisiert mit -SkipEnvironments nur conda selbst' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            Mock Invoke-UnelevatedScript { 0 }
            Mock Update-CondaEnvironment { [pscustomobject]@{ Name = 'EnvA'; Success = $true } }
            $script:MaintenanceForceCurrentContext = $false

            $workDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conda_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $workDir | Out-Null
            $condaMock = Join-Path $workDir 'conda.cmd'
            $callsFile = Join-Path $workDir 'calls.txt'
            $basePath = Join-Path $workDir 'conda_base'
            $envA = Join-Path $basePath 'envs\EnvA'
            $envB = Join-Path $basePath 'envs\EnvB'
            $logFile = Join-Path $workDir 'log.txt'
            Write-CondaMockScript -Path $condaMock -CallsPath $callsFile -BasePath $basePath -EnvironmentPaths @($envA, $envB)
            Mock Resolve-CondaExecutable { $condaMock }
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CondaPackage -SkipEnvironments

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Conda-Environments werden auf Wunsch nicht aktualisiert'

                $callLines = @(Get-Content -LiteralPath $callsFile)
                (@($callLines -match 'update conda -y')).Count | Should -Be 1
                (@($callLines -match 'update --all')).Count | Should -Be 0
                Should -Invoke Update-CondaEnvironment -Times 0 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'reicht -SkipEnvironments an den de-elevierten Kindprozess weiter' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            Mock Resolve-CondaExecutable { 'C:\fake\conda.exe' }
            $script:condaChildText = $null
            Mock Invoke-UnelevatedScript {
                $script:condaChildText = Get-Content -LiteralPath $ScriptPath -Raw
                0
            }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:condaChildText = $null

            try {
                Update-CondaPackage -SkipEnvironments

                $script:condaChildText | Should -Match 'Update-CondaPackage .*-SkipElevation -SkipEnvironments'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'verarbeitet stderr-Zeilen von conda ohne Abbruch' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            Mock Invoke-UnelevatedScript { 0 }
            $script:MaintenanceForceCurrentContext = $false

            $workDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conda_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $workDir | Out-Null
            $condaMock = Join-Path $workDir 'conda.cmd'
            $callsFile = Join-Path $workDir 'calls.txt'
            $basePath = Join-Path $workDir 'conda_base'
            $envA = Join-Path $basePath 'envs\EnvA'
            $logFile = Join-Path $workDir 'log.txt'
            $retryLine = 'Retrying after connection broken by ConnectTimeoutError'
            Write-CondaMockScript -Path $condaMock -CallsPath $callsFile -BasePath $basePath -EnvironmentPaths @($envA) -StderrLine $retryLine
            Mock Resolve-CondaExecutable { $condaMock }
            $script:MaintenanceLogFile = $logFile

            $previousErrorAction = $ErrorActionPreference
            try {
                # Kindprozesse laufen mit $ErrorActionPreference='Stop'; unter
                # Windows PowerShell 5.1 wurde die erste stderr-Zeile dadurch
                # zur abbrechenden Ausnahme.
                $ErrorActionPreference = 'Stop'
                $thrown = $null
                try { Update-CondaPackage } catch { $thrown = $_.Exception.Message }

                $thrown | Should -BeNullOrEmpty
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Retrying after connection broken by ConnectTimeoutError'
                $log | Should -Match 'Conda Environment: EnvA'

                $callLines = @(Get-Content -LiteralPath $callsFile)
                (@($callLines -match 'update conda -y')).Count | Should -Be 1
                (@($callLines -match [regex]::Escape("update --all -y -p $envA"))).Count | Should -Be 1
            }
            finally {
                $ErrorActionPreference = $previousErrorAction
                Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'versucht bei einem fehlgeschlagenen Environment die uebrigen weiter und schlaegt am Ende fehl' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            Mock Invoke-UnelevatedScript { 0 }
            $script:MaintenanceForceCurrentContext = $false

            $workDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conda_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $workDir | Out-Null
            $condaMock = Join-Path $workDir 'conda.cmd'
            $callsFile = Join-Path $workDir 'calls.txt'
            $basePath = Join-Path $workDir 'conda_base'
            $envA = Join-Path $basePath 'envs\EnvA'
            $envB = Join-Path $basePath 'envs\EnvB'
            $logFile = Join-Path $workDir 'log.txt'
            Write-CondaMockScript -Path $condaMock -CallsPath $callsFile -BasePath $basePath -EnvironmentPaths @($envA, $envB) -FailEnvironment 'EnvA'
            Mock Resolve-CondaExecutable { $condaMock }
            $script:MaintenanceLogFile = $logFile

            try {
                $thrown = $null
                $failureCode = -1
                try { Update-CondaPackage } catch {
                    $thrown = $_.Exception.Message
                    $failureCode = [int]$_.Exception.Data['MaintenanceExitCode']
                }
                $thrown | Should -Match 'fehlgeschlagen'
                # Reihenfolge: Conda (Bit 1), EnvA (Bit 2), EnvB (Bit 4).
                $failureCode | Should -Be 2

                $callLines = @(Get-Content -LiteralPath $callsFile)
                (@($callLines -match [regex]::Escape("update --all -y -p $envA"))).Count | Should -Be 1
                (@($callLines -match [regex]::Escape("update --all -y -p $envB"))).Count | Should -Be 1
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match "Conda-Environment 'EnvA' fehlgeschlagen"
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11506 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -and $Message -like '*Conda-Update fuer folgende Environments*'
                }
            }
            finally {
                Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'de-eleviert den gesamten Ablauf, wenn der Prozess erhoeht ist' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            Mock Invoke-UnelevatedScript { 0 }
            Mock Resolve-CondaExecutable { 'C:\fake\conda.exe' }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CondaPackage

                Should -Invoke Invoke-UnelevatedScript -Times 1 -Exactly -ParameterFilter {
                    $ScriptPath -like '*.ps1'
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt conda mit Warnung 11505, wenn es nicht gefunden wird' {
            Mock Write-EventLog { }
            Mock Resolve-CondaExecutable { $null }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-CondaPackage -WarningAction SilentlyContinue } | Should -Not -Throw

                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'Grund: Conda nicht gefunden'
                $content | Should -Match '=== Conda Update \(Python\) uebersprungen \|'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11505 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'bricht ab, wenn conda selbst nicht aktualisiert werden kann' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $workDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conda_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $workDir | Out-Null
            $condaMock = Join-Path $workDir 'conda.cmd'
            Set-Content -LiteralPath $condaMock -Value "@echo off`r`nexit /b 2" -Encoding Ascii
            $logFile = Join-Path $workDir 'log.txt'
            Mock Resolve-CondaExecutable { $condaMock }
            $script:MaintenanceLogFile = $logFile

            try {
                $thrown = $null
                try { Update-CondaPackage } catch { $thrown = $_.Exception.Message }
                $thrown | Should -Match 'fehlgeschlagen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11506 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -and $Message -like '*conda update conda -y*'
                }
            }
            finally {
                Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-StoreApplication (LogPath)' {

    InModuleScope WinMaintenance {

        It 'schreibt die Store-CLI-Ausgabe an den angegebenen LogPath' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'store.exe'; Source = 'store.exe'; CommandType = 'Application' } } -ParameterFilter { $Name -eq 'store.exe' }
            Mock Get-AppxPackage { @() }
            # Kein echter Scan-Task: sonst wartet der Test 15 Sekunden auf die
            # Cache-Aktualisierung (Wait-StoreScanCacheRefresh).
            Mock Invoke-StoreScanTask { }
            Mock Invoke-StoreCliCommand { [pscustomobject]@{ ExitCode = 0; Output = 'No updates found.' } }

            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_store_' + [guid]::NewGuid().ToString('N') + '.log')

            try {
                Update-StoreApplication -LogPath $logPath

                (Test-Path -LiteralPath $logPath) | Should -Be $true
                (Get-Content -LiteralPath $logPath -Raw) | Should -Match 'No updates found'
                (Get-Content -LiteralPath $logPath -Raw) | Should -Match 'Microsoft Store Updates uebersprungen'
                Should -Invoke Invoke-StoreCliCommand -Times 1 -Exactly -Scope It -ParameterFilter {
                    $ArgumentList.Count -eq 1 -and $ArgumentList[0] -eq 'updates'
                }
            }
            finally {
                Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Stop-WindowsMaintenance (Elapsed)' {

    InModuleScope WinMaintenance {

        It 'meldet einen fehlerfreien Abschluss bei Exit-Code 0' {
            Mock Write-EventLog { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_stop_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $summary = Stop-WindowsMaintenance -Elapsed ([TimeSpan]::FromMinutes(5)) -ExitCode 0 -LogPath $logFile

                $summary | Should -Be 'Vollwartung ohne Fehler abgeschlossen in 00:05:00.'
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Vollwartung ohne Fehler abgeschlossen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                    $EventId -eq 1999 -and $Message -eq $summary
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'nutzt die uebergebene Dauer und schreibt den Fehlercode in EventID 1999' {
            Mock Write-EventLog { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_stop_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                $summary = Stop-WindowsMaintenance -Elapsed ([TimeSpan]::FromMinutes(5)) -ExitCode 3

                $summary | Should -Match '00:05:00'
                $summary | Should -Match '^Vollwartung mit Fehlercode 3 abgeschlossen in '
                $summary | Should -Not -Match 'ohne Fehler'
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'mit Fehlercode 3'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 1999 -and $Message -eq $summary
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'nennt in der Zusammenfassung alle gescheiterten Schritte' {
            Mock Write-EventLog { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_stop_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $summary = Stop-WindowsMaintenance -Elapsed ([TimeSpan]::FromMinutes(5)) -ExitCode 14 `
                    -FailedStep @('ArtCraft-Apps aktualisieren (Code 10)', 'Conda Update (Python) (Code 14)') `
                    -LogPath $logFile

                $summary | Should -Match '^Vollwartung mit Fehlercode 14 abgeschlossen in '
                $summary | Should -Match 'Gescheiterte Schritte: ArtCraft-Apps aktualisieren \(Code 10\), Conda Update \(Python\) \(Code 14\)\.'
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Gescheiterte Schritte:'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                    $EventId -eq 1999 -and $Message -eq $summary
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Test-IsUserCancellationException' {

    InModuleScope WinMaintenance {

        It 'erkennt ERROR_CANCELLED direkt in der Win32Exception' {
            $exception = [System.ComponentModel.Win32Exception]::new(1223)

            (Test-IsUserCancellationException -Exception $exception) | Should -Be $true
        }

        It 'erkennt ERROR_CANCELLED in einer inneren Ausnahme' {
            # Windows PowerShell 5.1 verpackt den UAC-Abbruch von Start-Process.
            $inner = [System.ComponentModel.Win32Exception]::new(1223)
            $exception = [System.InvalidOperationException]::new('CannotStartProcess', $inner)

            (Test-IsUserCancellationException -Exception $exception) | Should -Be $true
        }

        It 'erkennt einen anderen Startfehler nicht als Abbruch' {
            $inner = [System.ComponentModel.Win32Exception]::new(2)
            $exception = [System.InvalidOperationException]::new('CannotStartProcess', $inner)

            (Test-IsUserCancellationException -Exception $exception) | Should -Be $false
        }
    }
}
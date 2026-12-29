# Pester-Tests fuer Update-CliTool (CLI-Aktualisierungen im Benutzerkontext).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Die Definitionen werden gemockt; ausgefuehrt werden nur harmlose
# cmd.exe-Aufrufe (echo/exit), damit kein echtes Werkzeug aktualisiert wird.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Get-CliToolDefinition' {

    InModuleScope WinMaintenance {

        It 'enthaelt opencode, opencode-plugins, openspec (Standalone), llmfit, pi und pi-extensions' {
            $definitions = @(Get-CliToolDefinition)

            $definitions.Count | Should -Be 6
            $names = @($definitions | Select-Object -ExpandProperty Name)
            ($names -contains 'llama') | Should -Be $false
            $openspec = $definitions | Where-Object { $_.Name -eq 'openspec' }
            ($null -ne $openspec) | Should -Be $true
            $openspec.Command | Should -Be 'openspec'
            ($openspec.Arguments -join ' ') | Should -Be 'update'
            ($null -ne $openspec.VersionCheck) | Should -Be $true
            ($openspec.VersionCheck.InstalledCommand) | Should -Be 'openspec'
            ($openspec.VersionCheck.InstalledArguments -join ' ') | Should -Be 'version --json'
            ($openspec.VersionCheck.LatestArguments -join ' ') | Should -Be 'version --check --json'
            ($openspec.AlwaysUpdate) | Should -Be $true
            ($openspec.NewerVersionArguments -join ' ') | Should -Be 'install'
            ($openspec.WorkingDirectory) | Should -Be $env:USERPROFILE
            ($openspec.NoopOutputPattern -join ' ') | Should -Match 'No OpenSpec directory found'

            $plugins = $definitions | Where-Object { $_.Name -eq 'opencode-plugins' }
            ($null -ne $plugins) | Should -Be $true
            $plugins.Command | Should -Be 'opencode'
            ($plugins.Arguments -join ' ') | Should -Be 'plugin update'

            $llmfit = $definitions | Where-Object { $_.Name -eq 'llmfit' }
            ($null -ne $llmfit) | Should -Be $true
            $llmfit.Command | Should -Be 'llmfit.exe'
            ($llmfit.Arguments -join ' ') | Should -Be 'update'

            $pi = $definitions | Where-Object { $_.Name -eq 'pi' }
            ($null -ne $pi) | Should -Be $true
            $pi.Command | Should -Be 'pi'
            ($pi.Arguments -join ' ') | Should -Be 'update'

            $piExtensions = $definitions | Where-Object { $_.Name -eq 'pi-extensions' }
            ($null -ne $piExtensions) | Should -Be $true
            $piExtensions.Command | Should -Be 'pi'
            ($piExtensions.Arguments -join ' ') | Should -Be 'update --extensions'

            $opencode = $definitions | Where-Object { $_.Name -eq 'opencode' }
            ($opencode.UpToDatePattern -join ' ') | Should -Match 'already installed'
            ($llmfit.UpToDatePattern -join ' ') | Should -Match 'No new models found'
            ($pi.UpToDatePattern -join ' ') | Should -Match 'already up to date'
            ($piExtensions.UpToDatePattern -join ' ') | Should -Match 'already up to date'
        }
    }
}

Describe 'Update-CliTool (CLI-Aktualisierungen)' {

    InModuleScope WinMaintenance {

        BeforeAll {
            # Die Pester-Aktualisierung gehoert zu PesterUpdate.Tests.ps1; hier
            # gemockt, damit der Test keine prozessweite Umgebungsvariable
            # setzen muss und parallel zu anderen Testdateien laufen kann.
            Mock Update-PesterModule { }
            Mock Invoke-PesterModuleUpdateInOtherEngine { }
            Mock Update-PSScriptAnalyzerModule { }
            Mock Invoke-PSScriptAnalyzerUpdateInOtherEngine { }
        }

        It 'aktualisiert alle definierten Werkzeuge und protokolliert das Ergebnis' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{ Name = 'llama'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-llama-update'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'opencode'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-opencode-update'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'CLI-Tools aktualisieren'
                $log | Should -Match 'Mock-llama-update'
                $log | Should -Match 'Mock-opencode-update'
                $log | Should -Match 'CLI-Tools: 2 aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
                Should -Invoke Write-EventLog -Times 0 -Exactly -ParameterFilter {
                    $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -or
                    $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fuehrt JDownloader, BleachBit und OCCT vor dem Abschluss des Schritts aus' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition { @() }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            Mock Update-JDownloader { $script:companionCalls += 'JDownloader' }
            Mock Update-BleachBitWinapp2 { $script:companionCalls += 'BleachBit' }
            Mock Update-Occt { $script:companionCalls += 'OCCT'; [pscustomobject]@{ Name = 'OCCT'; Status = 'aktualisiert'; Reason = $null } }
            $script:companionCalls = @()

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool -IncludeCompanionTools -SkipReaAgents

                ($script:companionCalls -join ',') | Should -Be 'JDownloader,BleachBit,OCCT'
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match '=== CLI-Tools aktualisieren erledigt nach'
                $log | Should -Match 'CLI-Tools: 1 aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen\.'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fuehrt rea-agents mit den Begleitwerkzeugen aus und zaehlt es in der Gesamtsumme mit' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition { @() }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            Mock Update-JDownloader { }
            Mock Update-BleachBitWinapp2 { }
            Mock Update-Occt { [pscustomobject]@{ Name = 'OCCT'; Status = 'bereits aktuell'; Reason = $null } }
            Mock Update-ReaAgents {
                $script:reaCalled = $true
                [pscustomobject]@{ Status = 'aktualisiert'; Version = '7.2.0'; Reason = '7.1.0 -> 7.2.0 aktualisiert; Skill aktualisiert' }
            }
            $script:reaCalled = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool -IncludeCompanionTools

                $script:reaCalled | Should -Be $true
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'rea-agents: 7\.1\.0 -> 7\.2\.0 aktualisiert'
                $log | Should -Match 'CLI-Tools: 1 aktualisiert, 1 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen\.'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'protokolliert einen rea-agents-Fehler als fehlgeschlagenes Werkzeug' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition { @() }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            Mock Update-JDownloader { }
            Mock Update-BleachBitWinapp2 { }
            Mock Update-Occt { [pscustomobject]@{ Name = 'OCCT'; Status = 'bereits aktuell'; Reason = $null } }
            Mock Update-ReaAgents { throw 'rea kaputt' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                $thrown = ''
                $failureCode = -1
                try { Update-CliTool -IncludeCompanionTools } catch {
                    $thrown = $_.Exception.Message
                    $failureCode = [int]$_.Exception.Data['MaintenanceExitCode']
                }

                $thrown | Should -Match 'rea-agents'
                $failureCode | Should -Be 1
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'rea-agents fehlgeschlagen: rea kaputt'
                $log | Should -Match 'CLI-Tools: 0 aktualisiert, 1 bereits aktuell, 0 uebersprungen, 1 fehlgeschlagen\.'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'zaehlt OCCT als bereits aktuelles Werkzeug in der Gesamtsumme mit' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{ Name = 'llama'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-llama-update'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            Mock Update-JDownloader { }
            Mock Update-BleachBitWinapp2 { }
            Mock Update-Occt { [pscustomobject]@{ Name = 'OCCT'; Status = 'bereits aktuell'; Reason = $null } }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool -IncludeCompanionTools -SkipReaAgents

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'CLI-Tools: 1 aktualisiert, 1 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen\.'
                $log.LastIndexOf('CLI-Tools: 1 aktualisiert') | Should -BeGreaterThan $log.LastIndexOf('=== OCCT')
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'schreibt im Kindprozess die Zaehler fuer den Elternprozess in eine Datei' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{ Name = 'llama'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-llama-update'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            Mock Update-JDownloader { }
            Mock Update-BleachBitWinapp2 { }
            Mock Update-Occt { throw 'darf im Kindprozess nicht laufen' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $countsFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.json')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool -IncludeCompanionTools -SkipReaAgents -SkipStepLifecycle -CountsPath $countsFile

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Not -Match 'CLI-Tools: \d+ aktualisiert'
                $counts = Get-Content -LiteralPath $countsFile -Raw | ConvertFrom-Json
                $counts.updated | Should -Be 1
                $counts.current | Should -Be 0
                $counts.skipped | Should -Be 0
                $counts.counted | Should -Be 1
            }
            finally {
                Remove-Item -LiteralPath $logFile, $countsFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'laesst bei erhoehtem Aufrufer OCCT im erhoehten Elternprozess laufen' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition { @() }
            Mock Test-IsElevated { $true }
            Mock Invoke-UnelevatedScript {
                $script:childText = [IO.File]::ReadAllText($ScriptPath)
                $countsMatch = [regex]::Match($script:childText, "-CountsPath '((?:[^']|'')+)'")
                if ($countsMatch.Success) {
                    $countsFile = $countsMatch.Groups[1].Value.Replace("''", "'")
                    [IO.File]::WriteAllText($countsFile, '{"updated":1,"current":2,"skipped":0,"failed":[],"counted":3}', (New-Object Text.UTF8Encoding $false))
                }
                0
            }
            $script:childText = ''
            $script:occtCalls = 0
            Mock Update-Occt { $script:occtCalls++; [pscustomobject]@{ Name = 'OCCT'; Status = 'aktualisiert'; Reason = $null } }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool -IncludeCompanionTools -SkipReaAgents

                $script:occtCalls | Should -Be 1
                $script:childText | Should -Match 'SkipStepLifecycle'
                $script:childText | Should -Match 'CountsPath'
                Should -Invoke Invoke-UnelevatedScript -Times 1 -Exactly
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match '=== CLI-Tools aktualisieren erledigt nach'
                $log | Should -Match 'CLI-Tools: 2 aktualisiert, 2 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen\.'
                ([regex]::Matches($log, '=== CLI-Tools aktualisieren \|')).Count | Should -Be 1
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'nennt bei Pester die gepinnte Version' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{ Name = 'llama'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-llama-update'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            Mock Update-PesterModule {
                [pscustomobject]@{
                    Engine = 'PowerShell 7'
                    Status = 'bereits aktuell'
                    Installed = [version]'6.3.0'
                    Available = [version]'6.3.0'
                    Required = [version]'6.3.0'
                    Reason = $null
                }
            }
            Mock Invoke-PesterModuleUpdateInOtherEngine {
                [pscustomobject]@{
                    Engine = 'Windows PowerShell 5.1'
                    Status = 'bereits aktuell'
                    Installed = [version]'6.3.0'
                    Available = [version]'6.3.0'
                    Required = [version]'6.3.0'
                    Reason = $null
                }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Pester \(PowerShell 7\): bereits aktuell auf V6\.3\.0 \(Projekt-Pin\)'
                $log | Should -Match 'Pester \(Windows PowerShell 5\.1\): bereits aktuell auf V6\.3\.0 \(Projekt-Pin\)'
                $log | Should -Not -Match '@\{Major'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'nennt bei PSScriptAnalyzer Version und Status je Engine' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{ Name = 'llama'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-llama-update'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            Mock Update-PSScriptAnalyzerModule {
                [pscustomobject]@{
                    Engine = 'PowerShell 7'
                    Status = 'aktualisiert'
                    Installed = [version]'1.25.0'
                    Available = [version]'1.26.0'
                    Reason = $null
                }
            }
            Mock Invoke-PSScriptAnalyzerUpdateInOtherEngine {
                [pscustomobject]@{
                    Engine = 'Windows PowerShell 5.1'
                    Status = 'nicht installiert'
                    Installed = $null
                    Available = $null
                    Reason = 'PSScriptAnalyzer ist in dieser Engine nicht installiert; Update uebersprungen. Installation: Install-Module PSScriptAnalyzer -Scope CurrentUser'
                }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool -WarningAction SilentlyContinue

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'PSScriptAnalyzer \(PowerShell 7\): 1\.25\.0 -> 1\.26\.0 aktualisiert'
                $log | Should -Match 'PSScriptAnalyzer \(Windows PowerShell 5\.1\): nicht installiert - .*Install-Module PSScriptAnalyzer -Scope CurrentUser'
                Should -Invoke Write-EventLog -Times 0 -Exactly -ParameterFilter {
                    $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning -or
                    $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'formatiert die gepinnte Version auch nach einem JSON-Rundlauf' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{ Name = 'llama'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-llama-update'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            Mock Update-PesterModule {
                [pscustomobject]@{
                    Engine = 'PowerShell 7'
                    Status = 'bereits aktuell'
                    Installed = '6.3.0'
                    Available = '6.3.0'
                    Required = [pscustomobject]@{ Major = 6; Minor = 3; Build = 0; Revision = -1 }
                    Reason = $null
                }
            }
            Mock Invoke-PesterModuleUpdateInOtherEngine {
                [pscustomobject]@{
                    Engine = 'Windows PowerShell 5.1'
                    Status = 'bereits aktuell'
                    Installed = '6.3.0'
                    Available = '6.3.0'
                    Required = '6.3.0'
                    Reason = $null
                }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Pester \(PowerShell 7\): bereits aktuell auf V6\.3\.0 \(Projekt-Pin\)'
                $log | Should -Match 'Pester \(Windows PowerShell 5\.1\): bereits aktuell auf V6\.3\.0 \(Projekt-Pin\)'
                $log | Should -Not -Match '@\{Major'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'formatiert Versionswerte unabhaengig von ihrer Herkunft' {
            (Format-MaintenanceVersionText -Value ([pscustomobject]@{ Major = 6; Minor = 3; Build = 0; Revision = -1 })) | Should -Be '6.3.0'
            (Format-MaintenanceVersionText -Value ([version]'6.3.0')) | Should -Be '6.3.0'
            (Format-MaintenanceVersionText -Value ' 6.3.0 ') | Should -Be '6.3.0'
            (Format-MaintenanceVersionText -Value $null) | Should -Be ''
        }

        It 'unterscheidet bereits aktuelle Werkzeuge von aktualisierten' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{
                        Name = 'opencode'
                        Command = 'cmd.exe'
                        Arguments = @('/c', 'echo OpenCode upgrade skipped: 2.3.0 is already installed')
                        Description = 'Test'
                        UpToDatePattern = @('already installed')
                    },
                    [pscustomobject]@{
                        Name = 'llama'
                        Command = 'cmd.exe'
                        Arguments = @('/c', 'echo Mock-llama-update')
                        Description = 'Test'
                        UpToDatePattern = @('already installed')
                    }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'opencode: bereits aktuell\.'
                $log | Should -Match 'llama: aktualisiert\.'
                $log | Should -Match 'CLI-Tools: 1 aktualisiert, 1 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'prueft bei openspec die Version und fuehrt bei aktueller Version nur openspec update aus' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{
                        Name = 'openspec'
                        Command = 'cmd.exe'
                        Arguments = @('/c', 'echo Mock-openspec-update')
                        Description = 'Test'
                        UpToDatePattern = @('up to date')
                        AlwaysUpdate = $true
                        NewerVersionArguments = @('/c', 'echo Mock-openspec-install')
                        VersionCheck = [pscustomobject]@{
                            InstalledCommand = 'cmd.exe'
                            InstalledArguments = @('/c', 'echo installiert')
                            InstalledPattern = '"version"\s*:\s*"([^"]+)"'
                            LatestCommand = 'cmd.exe'
                            LatestArguments = @('/c', 'echo verfuegbar')
                            LatestPattern = '"latest"\s*:\s*"([^"]+)"'
                        }
                    }
                )
            }
            Mock Get-NativeCommandOutput {
                $joined = $ArgumentList -join ' '
                if ($joined -match 'installiert') { '{"version": "2.5.0"}' }
                elseif ($joined -match 'verfuegbar') { '{"update": {"status": "current", "latest": "2.5.0"}}' }
                elseif ($joined -match 'install') { 'Mock-openspec-install' }
                else { 'All 1 tool(s) up to date (v2.5.0)' }
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Mock-openspec-update'
                $log | Should -Not -Match 'Mock-openspec-install'
                $log | Should -Match 'openspec: bereits aktuell\.'
                Should -Invoke Get-NativeCommandOutput -Times 3 -Exactly
                $log | Should -Match 'CLI-Tools: 0 aktualisiert, 1 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'installiert openspec nur bei neuerer Version zusaetzlich und fuehrt vorher openspec update aus' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{
                        Name = 'openspec'
                        Command = 'cmd.exe'
                        Arguments = @('/c', 'echo Mock-openspec-update')
                        Description = 'Test'
                        AlwaysUpdate = $true
                        NewerVersionArguments = @('/c', 'echo Mock-openspec-install')
                        VersionCheck = [pscustomobject]@{
                            InstalledCommand = 'cmd.exe'
                            InstalledArguments = @('/c', 'echo installiert')
                            InstalledPattern = '"version"\s*:\s*"([^"]+)"'
                            LatestCommand = 'cmd.exe'
                            LatestArguments = @('/c', 'echo verfuegbar')
                            LatestPattern = '"latest"\s*:\s*"([^"]+)"'
                        }
                    }
                )
            }
            Mock Get-NativeCommandOutput {
                $joined = $ArgumentList -join ' '
                if ($joined -match 'installiert') { '{"version": "2.4.0"}' }
                elseif ($joined -match 'verfuegbar') { '{"update": {"status": "available", "latest": "2.5.0"}}' }
                elseif ($joined -match 'install') { 'Installed openspec 2.5.0' }
                else { 'Updating 1 tool(s)' }
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'openspec: 2\.4\.0 -> 2\.5\.0'
                $log | Should -Match 'Mock-openspec-update'
                $log | Should -Match 'Mock-openspec-install'
                $log | Should -Match 'Installed openspec 2\.5\.0'
                $log | Should -Match 'openspec: aktualisiert\.'
                Should -Invoke Get-NativeCommandOutput -Times 4 -Exactly
                $log | Should -Match 'CLI-Tools: 1 aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt openspec, wenn die installierte Version nicht ermittelbar ist, und fuehrt keinen Update- oder Installationsbefehl aus' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{
                        Name = 'openspec'
                        Command = 'cmd.exe'
                        Arguments = @('/c', 'echo Mock-openspec-update')
                        Description = 'Test'
                        AlwaysUpdate = $true
                        NewerVersionArguments = @('/c', 'echo Mock-openspec-install')
                        VersionCheck = [pscustomobject]@{
                            InstalledCommand = 'cmd.exe'
                            InstalledArguments = @('/c', 'echo installiert')
                            InstalledPattern = '"version"\s*:\s*"([^"]+)"'
                            LatestCommand = 'cmd.exe'
                            LatestArguments = @('/c', 'echo verfuegbar')
                            LatestPattern = '"latest"\s*:\s*"([^"]+)"'
                        }
                    }
                )
            }
            Mock Get-NativeCommandOutput {
                $joined = $ArgumentList -join ' '
                if ($joined -match 'installiert') { 'npm ERR! code E404' }
                elseif ($joined -match 'verfuegbar') { '{"update": {"latest": "2.5.0"}}' }
                else { 'Mock-openspec-install' }
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'openspec: uebersprungen \(Installation nicht feststellbar oder nicht installiert\)'
                $log | Should -Not -Match '--- openspec \(Binaerupdate\)'
                # Nur die lokale Installationsabfrage; keine weitere Abfrage und kein Update.
                Should -Invoke Get-NativeCommandOutput -Times 1 -Exactly
                Should -Invoke Get-NativeCommandOutput -Times 0 -Exactly -ParameterFilter {
                    ($ArgumentList -join ' ') -match 'Mock-openspec-(install|update)'
                }
                $log | Should -Match 'CLI-Tools: 0 aktualisiert, 0 bereits aktuell, 1 uebersprungen, 0 fehlgeschlagen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fuehrt bei openspec nur update aus, wenn die verfuegbare Version nicht ermittelbar ist' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{
                        Name = 'openspec'
                        Command = 'cmd.exe'
                        Arguments = @('/c', 'echo Mock-openspec-update')
                        Description = 'Test'
                        UpToDatePattern = @('up to date')
                        AlwaysUpdate = $true
                        NewerVersionArguments = @('/c', 'echo Mock-openspec-install')
                        VersionCheck = [pscustomobject]@{
                            InstalledCommand = 'cmd.exe'
                            InstalledArguments = @('/c', 'echo installiert')
                            InstalledPattern = '"version"\s*:\s*"([^"]+)"'
                            LatestCommand = 'cmd.exe'
                            LatestArguments = @('/c', 'echo verfuegbar')
                            LatestPattern = '"latest"\s*:\s*"([^"]+)"'
                        }
                    }
                )
            }
            Mock Get-NativeCommandOutput {
                $joined = $ArgumentList -join ' '
                if ($joined -match 'installiert') { '{"version": "2.5.0"}' }
                elseif ($joined -match 'verfuegbar') { '{"update": {"status": "offline", "latest": null}}' }
                elseif ($joined -match 'install') { 'Mock-openspec-install' }
                else { 'All 1 tool(s) up to date (v2.5.0)' }
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'verfuegbare Version nicht ermittelbar \(installiert: 2\.5\.0\)'
                $log | Should -Match 'Mock-openspec-update'
                $log | Should -Not -Match 'Mock-openspec-install'
                Should -Invoke Get-NativeCommandOutput -Times 3 -Exactly
                $log | Should -Match 'CLI-Tools: 0 aktualisiert, 1 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'behandelt openspec update ohne Projekt oder globale Skills als uebersprungen' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{
                        Name = 'openspec'
                        Command = 'cmd.exe'
                        Arguments = @('/c', 'echo Mock-openspec-update')
                        Description = 'Test'
                        AlwaysUpdate = $true
                        NewerVersionArguments = @('/c', 'echo Mock-openspec-install')
                        NoopOutputPattern = @('No OpenSpec directory found')
                        NoopOutputReason = 'Keine projektlokalen oder globalen OpenSpec-Installationsdateien gefunden'
                        VersionCheck = [pscustomobject]@{
                            InstalledCommand = 'cmd.exe'
                            InstalledArguments = @('/c', 'echo installiert')
                            InstalledPattern = '"version"\s*:\s*"([^"]+)"'
                            LatestCommand = 'cmd.exe'
                            LatestArguments = @('/c', 'echo verfuegbar')
                            LatestPattern = '"latest"\s*:\s*"([^"]+)"'
                        }
                    }
                )
            }
            Mock Get-NativeCommandOutput {
                $joined = $ArgumentList -join ' '
                if ($joined -match 'installiert') { $global:LASTEXITCODE = 0; '{"version": "2.5.0"}' }
                elseif ($joined -match 'verfuegbar') { $global:LASTEXITCODE = 0; '{"update": {"status": "current", "latest": "2.5.0"}}' }
                elseif ($joined -match 'install') { $global:LASTEXITCODE = 0; 'Mock-openspec-install' }
                else { $global:LASTEXITCODE = 1; 'Error: No OpenSpec directory found. Run ''openspec init'' first.' }
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'openspec: uebersprungen \(Keine projektlokalen oder globalen OpenSpec-Installationsdateien gefunden\)'
                $log | Should -Not -Match '--- openspec \(Binaerupdate\)'
                $log | Should -Match 'CLI-Tools: 0 aktualisiert, 0 bereits aktuell, 1 uebersprungen, 0 fehlgeschlagen'
                Should -Invoke Write-EventLog -Times 0 -Exactly -ParameterFilter {
                    $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'versucht bei einem Fehler die uebrigen Werkzeuge weiter und schlaegt am Ende fehl' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{ Name = 'kaputt'; Command = 'cmd.exe'; Arguments = @('/c', 'exit 4'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'llama'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-llama-update'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                $thrown = $null
                $failureCode = -1
                $failureParts = @()
                try { Update-CliTool } catch {
                    $thrown = $_.Exception.Message
                    $failureCode = [int]$_.Exception.Data['MaintenanceExitCode']
                    $failureParts = @($_.Exception.Data['MaintenanceFailureParts'])
                }
                $thrown | Should -Match 'fehlgeschlagen'
                # Teil 1 der Liste ('kaputt') belegt Bit 1.
                $failureCode | Should -Be 1
                ($failureParts -join ',') | Should -Be 'kaputt'

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'kaputt fehlgeschlagen \(Exit-Code 4\)'
                $log | Should -Match 'Mock-llama-update'
                $log | Should -Match 'CLI-Tools: 1 aktualisiert, 0 bereits aktuell, 0 uebersprungen, 1 fehlgeschlagen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11006 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -and
                    $Message -like '*CLI-Tool-Aktualisierung fuer folgende Eintraege fehlgeschlagen*'
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt fehlende Werkzeuge und warnt mit EventID 11005, wenn keines vorhanden ist' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{ Name = 'llama'; Command = 'wmint-gibt-es-nicht'; Arguments = @('update'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-CliTool -WarningAction SilentlyContinue } | Should -Not -Throw

                (Get-Content -LiteralPath $logFile -Raw) | Should -Match "llama: uebersprungen \(Befehl 'wmint-gibt-es-nicht' nicht gefunden\)"
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11005 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt einen fehlenden Befehl und fuehrt die uebrigen Werkzeuge aus' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{ Name = 'openspec'; Command = 'wmint-kein-npm'; Arguments = @('install'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'llama'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-llama-update'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-CliTool -WarningAction SilentlyContinue } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match "openspec: uebersprungen \(Befehl 'wmint-kein-npm' nicht gefunden\)"
                $log | Should -Match 'Mock-llama-update'
                $log | Should -Match 'CLI-Tools: 1 aktualisiert, 0 bereits aktuell, 1 uebersprungen, 0 fehlgeschlagen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fuehrt mit -Name nur die gewaehlten Eintraege aus' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{ Name = 'llama'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-llama-update'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'opencode'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-opencode-update'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool -Name 'llama'

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Mock-llama-update'
                $log | Should -Not -Match 'Mock-opencode-update'
                $log | Should -Match 'CLI-Tools: 1 aktualisiert, 0 bereits aktuell, 0 uebersprungen, 0 fehlgeschlagen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wirft bei einem unbekannten -Name' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{ Name = 'llama'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-llama-update'); Description = 'Test' }
                )
            }
            $script:MaintenanceForceCurrentContext = $false

            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')

            $thrown = $null

            try { Update-CliTool -Name 'gibt-es-nicht' } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Match 'Unbekannte\ CLI-Tool-Namen'
        }

        It 'de-eleviert den Ablauf, wenn der Prozess erhoeht ist' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            Mock Invoke-UnelevatedScript { 0 }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clitool_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool

                Should -Invoke Invoke-UnelevatedScript -Times 1 -Exactly -ParameterFilter {
                    $ScriptPath -like '*.ps1'
                }
                (Test-Path -LiteralPath $logFile) | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

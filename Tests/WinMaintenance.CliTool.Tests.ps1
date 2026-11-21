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

        It 'enthaelt opencode, opencode-plugins, openspec (npm), llmfit, pi und pi-extensions' {
            $definitions = @(Get-CliToolDefinition)

            $definitions.Count | Should -Be 6
            $names = @($definitions | Select-Object -ExpandProperty Name)
            ($names -contains 'llama') | Should -Be $false
            $openspec = $definitions | Where-Object { $_.Name -eq 'openspec' }
            ($null -ne $openspec) | Should -Be $true
            $openspec.Command | Should -Be 'npm.cmd'
            ($openspec.Arguments -join ' ') | Should -Be 'install -g @fission-ai/openspec'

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
                    $EventId -eq 11306 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -and
                    $Message -like '*CLI-Tool-Aktualisierung fuer folgende Eintraege fehlgeschlagen*'
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt fehlende Werkzeuge und warnt mit EventID 11305, wenn keines vorhanden ist' {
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
                    $EventId -eq 11305 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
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

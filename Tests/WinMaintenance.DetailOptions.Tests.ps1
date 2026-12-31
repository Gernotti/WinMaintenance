# Pester-Tests fuer die feinen Detaileinstellungen der Version 0.58.0.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Geprueft werden die neuen Abwahl-/Skip-Schalter der Schrittfunktionen
# (Bloatware, MiKTeX, Spiele, CLI-Tools, Defender) sowie die Verdrahtung im
# Wartungsskript. Es werden keine echten Programme entfernt oder gestartet.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

BeforeAll {
}

Describe 'Remove-Bloatware (Detaileinstellungen)' {

    InModuleScope WinMaintenance {

        It 'nimmt mit -ExcludeName einzelne Programme von der Bearbeitung aus' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bloatdetail_' + [guid]::NewGuid().ToString('N') + '.log')
            Mock Get-BloatwareDefinition {
                @(
                    [pscustomobject]@{ Name = 'Behalten'; Type = 'Registry'; Match = @('^A$'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'Ausgenommen'; Type = 'Registry'; Match = @('^B$'); Description = 'Test' }
                )
            }
            $script:seenNames = @()
            Mock Get-BloatwareInstallation {
                param($Definition)
                $script:seenNames += [string]$Definition.Name
                [pscustomobject]@{
                    DefinitionName = $Definition.Name
                    Type = 'Registry'
                    DisplayName = $Definition.Name
                    UninstallString = 'cmd.exe /c exit 0'
                    QuietUninstallString = ''
                }
            }
            Mock Uninstall-BloatwareInstallation { [pscustomobject]@{ Action = 'deinstalliert'; Message = 'entfernt' } }

            try {
                Remove-Bloatware -SkipElevation -ExcludeName @('Ausgenommen')

                ($script:seenNames -join ',') | Should -Be 'Behalten'
                $log = Get-Content -LiteralPath $script:MaintenanceLogFile -Raw
                $log | Should -Match 'Bloatware: 1 von 1 unerwuenschten Programmen installiert, 1 deinstalliert\.'
                $log | Should -Not -Match '=== Ausgenommen \|'
            }
            finally {
                Remove-Item -LiteralPath $script:MaintenanceLogFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt den Schritt, wenn alle Eintraege ausgenommen wurden' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bloatdetail_' + [guid]::NewGuid().ToString('N') + '.log')
            Mock Get-BloatwareDefinition {
                @(
                    [pscustomobject]@{ Name = 'A'; Type = 'Registry'; Match = @('^A$'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'B'; Type = 'Registry'; Match = @('^B$'); Description = 'Test' }
                )
            }
            Mock Get-BloatwareInstallation { throw 'darf nicht laufen' }

            try {
                { Remove-Bloatware -SkipElevation -ExcludeName @('A', 'B') } | Should -Not -Throw
                $log = Get-Content -LiteralPath $script:MaintenanceLogFile -Raw
                $log | Should -Match 'Keine Bloatware-Eintraege ausgewaehlt - Schritt uebersprungen\.'
                Should -Invoke Get-BloatwareInstallation -Times 0 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $script:MaintenanceLogFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-MikTexPackage (Detaileinstellungen)' {

    InModuleScope WinMaintenance {

        It 'fuehrt nur die aktivierten MiKTeX-Befehle aus' {
            Mock Write-EventLog { }
            Mock Get-LyXInstallation { $null }
            Mock Get-MikTexCommand { 'miktex' }
            Mock Test-MikTexSharedSetup { $true }
            Mock Test-IsElevated { $true }
            Mock miktex {
                param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
                if ($Arguments -contains 'update-package-database') { $script:miktexKinds += 'db' }
                elseif ($Arguments -contains 'refresh') { $script:miktexKinds += 'fndb' }
                elseif ($Arguments -contains 'update') { $script:miktexKinds += 'packages' }
                $global:LASTEXITCODE = 0
                'Mock miktex'
            }
            $script:miktexKinds = @()
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_mikdetail_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-MikTexPackage -LogPath $logFile -SkipPackageDatabase -SkipFndb

                Should -Invoke miktex -Times 1 -Exactly -Scope It
                ($script:miktexKinds -join ',') | Should -Be 'packages'
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'MiKTeX/LaTeX: 1 von 1 Befehlen erfolgreich, 0 fehlgeschlagen'
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt das LyX-Update mit -SkipLyX' {
            Mock Write-EventLog { }
            Mock Get-LyXInstallation { $null }
            Mock Get-MikTexCommand { 'miktex' }
            Mock Test-MikTexSharedSetup { $true }
            Mock Test-IsElevated { $true }
            Mock miktex { $global:LASTEXITCODE = 0; 'Mock miktex' }
            Mock Invoke-LyXUpdate { throw 'LyX darf nicht laufen' }
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_mikdetail_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-MikTexPackage -LogPath $logFile -SkipPackageDatabase -SkipPackages -SkipFndb -SkipLyX

                Should -Invoke miktex -Times 0 -Exactly -Scope It
                Should -Invoke Invoke-LyXUpdate -Times 0 -Exactly -Scope It
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'LyX-Update in den Detaileinstellungen abgewaehlt'
                $log | Should -Match 'MiKTeX/LaTeX: 0 von 0 Befehlen erfolgreich'
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-GameLauncher (Detaileinstellungen)' {

    InModuleScope WinMaintenance {

        It 'ueberspringt in den Detaileinstellungen abgewaehlte Anbieter' {
            $script:order = @()
            Mock Test-IsElevated { $false }
            Mock Update-SteamClient { $script:order += 'Steam' }
            Mock Invoke-UbisoftConnectUpdate { $script:order += 'Ubisoft' }
            Mock Invoke-EpicGamesLauncherUpdate { $script:order += 'Epic' }
            Mock Invoke-KnossosUpdate { $script:order += 'Knossos' }
            Mock Invoke-MetaHorizonUpdate { $script:order += 'Meta' }
            Mock Invoke-RaiPalUpdate { $script:order += 'RaiPal' }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceStepOutcome { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_gamesdetail_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-GameLauncher -TimeoutMinutes 40 -LogPath $log -SkipSteam -SkipEpic -SkipRaiPal
                ($script:order -join ',') | Should -Be 'Ubisoft,Knossos,Meta'
                Should -Invoke Update-SteamClient -Times 0 -Exactly -Scope It
                Should -Invoke Invoke-EpicGamesLauncherUpdate -Times 0 -Exactly -Scope It
                Should -Invoke Invoke-RaiPalUpdate -Times 0 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'reicht die Abwahlschalter an den Benutzerkontext-Kindprozess weiter' {
            Mock Test-IsElevated { $true }
            Mock Get-RaiPalInstallation { $null }
            Mock Invoke-UnelevatedScript { $script:childText = Get-Content -LiteralPath $ScriptPath -Raw; 0 }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }
            $script:childText = ''
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false
            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_gamesdetail_' + [guid]::NewGuid().ToString('N') + '.log')

            try {
                Update-GameLauncher -TimeoutMinutes 40 -LogPath $log -SkipSteam -SkipMetaHorizon
                $script:childText | Should -Match '-SkipSteam'
                $script:childText | Should -Match '-SkipMetaHorizon'
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-CliTool (Detaileinstellungen)' {

    InModuleScope WinMaintenance {

        It 'ueberspringt abgewaehlte CLI-Werkzeuge, Pester und PSScriptAnalyzer' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition {
                @(
                    [pscustomobject]@{ Name = 'opencode'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-opencode'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'llama'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-llama'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            Mock Update-PesterModule { throw 'Pester darf nicht laufen' }
            Mock Invoke-PesterModuleUpdateInOtherEngine { throw 'Pester darf nicht laufen' }
            Mock Update-PSScriptAnalyzerModule { throw 'PSScriptAnalyzer darf nicht laufen' }
            Mock Invoke-PSScriptAnalyzerUpdateInOtherEngine { throw 'PSScriptAnalyzer darf nicht laufen' }
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clidetail_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CliTool -LogPath $logFile -SkipOpencode -SkipPester -SkipPSScriptAnalyzer

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Mock-llama'
                $log | Should -Not -Match 'Mock-opencode'
                $log | Should -Not -Match '=== Pester \|'
                $log | Should -Not -Match '=== PSScriptAnalyzer \|'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt abgewaehlte Zusatzwerkzeuge' {
            Mock Write-EventLog { }
            Mock Get-CliToolDefinition { @() }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            Mock Update-PesterModule { }
            Mock Invoke-PesterModuleUpdateInOtherEngine { }
            Mock Update-PSScriptAnalyzerModule { }
            Mock Invoke-PSScriptAnalyzerUpdateInOtherEngine { }
            Mock Update-JDownloader { throw 'JDownloader darf nicht laufen' }
            Mock Update-BleachBitWinapp2 { throw 'BleachBit darf nicht laufen' }
            Mock Update-Occt { throw 'OCCT darf nicht laufen' }
            Mock Start-MaintenanceStep { New-Object System.Diagnostics.Stopwatch }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceStepOutcome { }
            Mock Complete-MaintenanceStep { }
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_clidetail_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-CliTool -IncludeCompanionTools -SkipPester -SkipJDownloader -SkipBleachBit -SkipOcct -SkipReaAgents -LogPath $logFile } | Should -Not -Throw
                Should -Invoke Update-JDownloader -Times 0 -Exactly -Scope It
                Should -Invoke Update-BleachBitWinapp2 -Times 0 -Exactly -Scope It
                Should -Invoke Update-Occt -Times 0 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Invoke-DefenderMaintenance (Detaileinstellungen)' {

    InModuleScope WinMaintenance {

        It 'fuehrt Definitions-Update und Schnellscan getrennt aus' {
            Mock Update-MpSignature { $script:defenderCalls += 'Signatur' }
            Mock Start-MpScan { $script:defenderCalls += 'Schnellscan' }
            Mock Get-DefenderRunningScanFromEventLog {
                [pscustomobject]@{ Available = $true; Running = $false; Kind = ''; ScanId = ''; StartTime = $null }
            }
            Mock Get-MpComputerStatus {
                [pscustomobject]@{
                    AntivirusSignatureVersion = '1.0'
                    AntivirusSignatureLastUpdated = Get-Date
                    QuickScanResult = 'abgeschlossen'
                    QuickScanEndTime = Get-Date
                }
            }
            Mock Write-EventLog { }
            $script:defenderCalls = @()
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_defdetail_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Invoke-DefenderMaintenance -SkipQuickScan
                ($script:defenderCalls -join ',') | Should -Be 'Signatur'
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Defender-Schnellscan in den Detaileinstellungen abgewaehlt'
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue

                $script:defenderCalls = @()
                Invoke-DefenderMaintenance -SkipSignatureUpdate
                ($script:defenderCalls -join ',') | Should -Be 'Schnellscan'
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Signaturupdate in den Detaileinstellungen abgewaehlt'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Wartungsskript: Verdrahtung der Detaileinstellungen' {

    It 'reicht die neuen Abwahlschalter und Modi an die Schrittfunktionen weiter' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains('$script:booleanOptionMap = [ordered]@{') | Should -Be $true
        $scriptText.Contains('-ExcludeName @($script:bloatwareExcludedNames -split '';''') | Should -Be $true
        $scriptText.Contains("bloatwareJackettService = 'JackettService'") | Should -Be $true
        $scriptText.Contains('Disable-BloatwareAutostart -LogPath $LogPath -ExcludeName $ExcludedNames') | Should -Be $true
        $scriptText.Contains('bloatwareAutostartDisable') | Should -Be $false
        $scriptText.Contains('-SkipPackageDatabase:(-not $script:miktexPackageDatabase)') | Should -Be $true
        $scriptText.Contains('-SkipSteam:(-not $script:gameSteam)') | Should -Be $true
        $scriptText.Contains('-SkipPester:(-not $script:cliPester)') | Should -Be $true
        $scriptText.Contains('-SkipPSScriptAnalyzer:(-not $script:cliPSScriptAnalyzer)') | Should -Be $true
        $scriptText.Contains('Invoke-DefenderMaintenance -SkipSignatureUpdate:(-not $script:defenderSignatures)') | Should -Be $true
        $scriptText.Contains('Update-Spybot -Scan -SkipSignatureUpdate') | Should -Be $true
        $scriptText.Contains('if ($script:winUpdateRunUpdates)') | Should -Be $true
        $scriptText.Contains("if (`$script:devCache -eq 'on')") | Should -Be $true
        $scriptText.Contains("elseif (`$script:sfcSecondPass -eq 'off')") | Should -Be $true
    }

    It 'fuehrt bei -SkipElevation den Update-Cache nicht aus' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw
        $scriptText.Contains('$script:windowsUpdateCacheClear = $false') | Should -Be $true
    }

    It 'laesst bei -AllSteps die Detaileinstellungen auf ihren Standardwerten' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw
        $scriptText.Contains('$script:allStepsOptionVariables = @(') | Should -Be $true
        $scriptText.Contains('foreach ($optionVariable in $script:allStepsOptionVariables)') | Should -Be $true
        $scriptText.Contains('foreach ($optionVariable in @($script:booleanOptionMap.Values))') | Should -Be $false
    }
}

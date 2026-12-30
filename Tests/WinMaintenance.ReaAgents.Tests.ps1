# Unit-Tests fuer die rea-agents-Aktualisierung und den Abgleich des
# OpenCode-Skills bzw. der OpenCode-Konfiguration (Get-ReaAgentsInstalledVersion,
# Sync-ReaAgentsOpenCode, Update-ReaAgents), kompatibel mit Pester 6 unter
# Windows PowerShell 5.1 und PowerShell 7. Kommandos, Update und
# Ereignisprotokoll werden simuliert.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Get-ReaAgentsInstalledVersion' {

    InModuleScope WinMaintenance {

        It 'liest die Version aus dem globalen npm-Paket' {
            $appData = Join-Path ([IO.Path]::GetTempPath()) ('wmint_rea_appdata_' + [guid]::NewGuid().ToString('N'))
            $packageDir = Join-Path $appData 'npm\node_modules\rea-agents'
            New-Item -ItemType Directory -Path $packageDir -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $packageDir 'package.json'), '{"name":"rea-agents","version":"7.2.0"}', (New-Object Text.UTF8Encoding $false))
            $oldAppData = $env:APPDATA
            try {
                $env:APPDATA = $appData
                Mock Get-Command { $null }

                (Get-ReaAgentsInstalledVersion) | Should -Be '7.2.0'
            }
            finally {
                $env:APPDATA = $oldAppData
                Remove-Item -LiteralPath $appData -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert $null, wenn das Paket nicht installiert ist' {
            $appData = Join-Path ([IO.Path]::GetTempPath()) ('wmint_rea_appdata_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $appData -Force | Out-Null
            $oldAppData = $env:APPDATA
            try {
                $env:APPDATA = $appData
                Mock Get-Command { $null }

                (Get-ReaAgentsInstalledVersion) | Should -BeNullOrEmpty
            }
            finally {
                $env:APPDATA = $oldAppData
                Remove-Item -LiteralPath $appData -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Sync-ReaAgentsOpenCode' {

    InModuleScope WinMaintenance {

        BeforeEach {
            $script:reaHome = Join-Path ([IO.Path]::GetTempPath()) ('wmint_rea_home_' + [guid]::NewGuid().ToString('N'))
            $script:reaSkillDir = Join-Path $script:reaHome '.agents\skills\reverse-engineer-anything'
            $script:reaConfigDir = Join-Path $script:reaHome '.config\opencode'
            $script:reaConfigPath = Join-Path $script:reaConfigDir 'opencode.jsonc'
            $script:reaLog = Join-Path $script:reaHome 'sync.log'
            New-Item -ItemType Directory -Path $script:reaSkillDir, $script:reaConfigDir -Force | Out-Null
            [IO.File]::WriteAllText((Join-Path $script:reaSkillDir 'SKILL.md'), '# Skill', (New-Object Text.UTF8Encoding $false))
            $script:reaSyncCalls = New-Object System.Collections.ArrayList
            $script:reaExitCode = 0
            $script:reaRewrittenConfig = ''
            $script:reaConfigRewritten = $false

            Mock Write-NativeCommandOutput {
                param($ArgumentList)
                $argsText = (@($ArgumentList) -join ' ')
                $script:reaSyncCalls.Add($argsText) | Out-Null
                if ($argsText -match '--client opencode' -and $script:reaConfigRewritten) {
                    [IO.File]::WriteAllText($script:reaConfigPath, $script:reaRewrittenConfig, (New-Object Text.UTF8Encoding $false))
                }
                $global:LASTEXITCODE = [int]$script:reaExitCode
            }
        }

        AfterEach {
            Remove-Item -LiteralPath $script:reaHome -Recurse -Force -ErrorAction SilentlyContinue
        }

        It 'aktualisiert Skill und OpenCode-Einstellungen und erhaelt disabled: true' {
            $original = '{"mcp":{"servers":{"rea":{"command":"rea-mcp","disabled":true}}}}'
            $rewritten = '{"mcp":{"servers":{"rea":{"command":"rea-mcp","disabled":true,"env":{"REA_HOME":"C:\\rea"}}}}}'
            [IO.File]::WriteAllText($script:reaConfigPath, $original, (New-Object Text.UTF8Encoding $false))
            $script:reaRewrittenConfig = $rewritten
            $script:reaConfigRewritten = $true
            $oldHome = $env:USERPROFILE
            try {
                $env:USERPROFILE = $script:reaHome
                $result = Sync-ReaAgentsOpenCode -ReaCommand 'rea-stub' -LogPath $script:reaLog
            }
            finally {
                $env:USERPROFILE = $oldHome
            }

            $result.Status | Should -Be 'erledigt'
            ($script:reaSyncCalls -join '|') | Should -Be 'setup --yes --skill-client shared --skill|setup --yes --client opencode'
            $result.Message | Should -Match 'Skill aktualisiert'
            $result.Message | Should -Match 'OpenCode-Einstellungen aktualisiert'
            $content = Get-Content -LiteralPath $script:reaConfigPath -Raw
            $content | Should -Be $rewritten
            (Test-Path -LiteralPath ($script:reaConfigPath + '.winmaintenance-bak')) | Should -BeFalse
        }

        It 'stellt die urspruengliche Konfiguration mit disabled: true wieder her, wenn das Setup sie aktivieren wuerde' {
            $original = '{"mcp":{"servers":{"rea":{"command":"rea-mcp","disabled":true}}}}'
            $rewritten = '{"mcp":{"servers":{"rea":{"command":"rea-mcp"}}}}'
            [IO.File]::WriteAllText($script:reaConfigPath, $original, (New-Object Text.UTF8Encoding $false))
            $script:reaRewrittenConfig = $rewritten
            $script:reaConfigRewritten = $true
            $oldHome = $env:USERPROFILE
            try {
                $env:USERPROFILE = $script:reaHome
                $result = Sync-ReaAgentsOpenCode -ReaCommand 'rea-stub' -LogPath $script:reaLog
            }
            finally {
                $env:USERPROFILE = $oldHome
            }

            $result.Status | Should -Be 'warnung'
            @($result.Warnings | Where-Object { $_ -match 'disabled: true' }).Count | Should -Be 1
            $content = Get-Content -LiteralPath $script:reaConfigPath -Raw
            $content | Should -Be $original
        }

        It 'stellt die Konfiguration bei Fehler des Setup-Befehls wieder her' {
            $original = '{"mcp":{"servers":{"rea":{"command":"rea-mcp","disabled":true}}}}'
            [IO.File]::WriteAllText($script:reaConfigPath, $original, (New-Object Text.UTF8Encoding $false))
            $script:reaRewrittenConfig = '{"kaputt":true}'
            $script:reaConfigRewritten = $true
            $script:reaExitCode = 1
            $oldHome = $env:USERPROFILE
            try {
                $env:USERPROFILE = $script:reaHome
                $result = Sync-ReaAgentsOpenCode -ReaCommand 'rea-stub' -LogPath $script:reaLog
            }
            finally {
                $env:USERPROFILE = $oldHome
            }

            $result.Status | Should -Be 'warnung'
            @($result.Warnings | Where-Object { $_ -match 'Exit-Code 1' }).Count | Should -BeGreaterThan 0
            (Get-Content -LiteralPath $script:reaConfigPath -Raw) | Should -Be $original
        }

        It 'aktualisiert nur den Skill, wenn keine OpenCode-REA-Konfiguration vorhanden ist' {
            $oldHome = $env:USERPROFILE
            try {
                $env:USERPROFILE = $script:reaHome
                $result = Sync-ReaAgentsOpenCode -ReaCommand 'rea-stub' -LogPath $script:reaLog
            }
            finally {
                $env:USERPROFILE = $oldHome
            }

            $result.Status | Should -Be 'erledigt'
            ($script:reaSyncCalls -join '|') | Should -Be 'setup --yes --skill-client shared --skill'
            $result.Message | Should -Match 'Skill aktualisiert'
        }

        It 'ueberspringt ohne Skill und ohne OpenCode-Konfiguration' {
            Remove-Item -LiteralPath $script:reaSkillDir -Recurse -Force
            $oldHome = $env:USERPROFILE
            try {
                $env:USERPROFILE = $script:reaHome
                $result = Sync-ReaAgentsOpenCode -ReaCommand 'rea-stub' -LogPath $script:reaLog
            }
            finally {
                $env:USERPROFILE = $oldHome
            }

            $result.Status | Should -Be 'uebersprungen'
            $script:reaSyncCalls.Count | Should -Be 0
        }
    }
}

Describe 'ConvertFrom-ReaAgentsUpdateOutput' {

    InModuleScope WinMaintenance {

        It 'liest die JSON-Zeile auch zwischen anderen Ausgabezeilen' {
            $report = ConvertFrom-ReaAgentsUpdateOutput -OutputLines @('Hinweis', '{"status":"current","currentVersion":"7.2.0"}')

            $report.status | Should -Be 'current'
            $report.currentVersion | Should -Be '7.2.0'
        }

        It 'liefert $null bei fehlender oder ungueltiger JSON-Ausgabe' {
            (ConvertFrom-ReaAgentsUpdateOutput -OutputLines @('status: current')) | Should -BeNullOrEmpty
            (ConvertFrom-ReaAgentsUpdateOutput -OutputLines @('{kaputt')) | Should -BeNullOrEmpty
        }
    }
}

Describe 'Update-ReaAgents' {

    InModuleScope WinMaintenance {

        BeforeEach {
            $script:reaTestLog = Join-Path ([IO.Path]::GetTempPath()) ('wmint_rea_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:reaTestEvents = New-Object System.Collections.ArrayList
            $script:reaTestCalls = New-Object System.Collections.ArrayList
            $script:reaTestRecoveryCalls = New-Object System.Collections.ArrayList
            $script:reaTestVersions = @('7.1.0', '7.2.0')
            $script:reaTestVersionIndex = 0
            $script:reaUpdateOutputs = @('{"status":"current","currentVersion":"7.2.0","latestVersion":"7.2.0","installMethod":"npm","optionalProviderReadiness":[{"provider":"frida","scope":"native-module","status":"ready"}]}')
            $script:reaUpdateExitCodes = @(0)
            $script:reaUpdateOutputIndex = 0
            $script:reaTestRecoveryExitCode = 0
            $script:reaTestSyncCalls = New-Object System.Collections.ArrayList
            $script:reaTestSyncResult = [pscustomobject]@{ Status = 'erledigt'; Message = 'Skill aktualisiert, OpenCode-Einstellungen aktualisiert'; Warnings = @() }
            $script:reaTestCommand = [pscustomobject]@{ CommandType = 'Application'; Source = 'C:\tools\rea.cmd'; Name = 'rea' }
            $script:reaTestNpmCommand = [pscustomobject]@{ CommandType = 'Application'; Source = 'C:\tools\npm.cmd'; Name = 'npm.cmd' }
            $script:reaTestExtraDirs = New-Object System.Collections.ArrayList
            $oldNoRea = $env:WINMAINTENANCE_TEST_NO_REA_UPDATE
            Remove-Item Env:\WINMAINTENANCE_TEST_NO_REA_UPDATE -ErrorAction SilentlyContinue

            $script:reaNewFridaFixture = {
                param(
                    [string]$Reason = 'module-load-failed',
                    [bool]$IncludeRecovery = $true,
                    [bool]$CreatePackage = $true
                )
                $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_frida_' + [guid]::NewGuid().ToString('N'))
                New-Item -ItemType Directory -Path $root -Force | Out-Null
                $script:reaTestExtraDirs.Add($root) | Out-Null
                $fridaDir = Join-Path $root 'node_modules\frida'
                if ($CreatePackage) {
                    New-Item -ItemType Directory -Path $fridaDir -Force | Out-Null
                    [IO.File]::WriteAllText((Join-Path $fridaDir 'package.json'), '{"name":"frida","version":"17.31.1"}', (New-Object Text.UTF8Encoding $false))
                }
                $entry = [ordered]@{
                    provider = 'frida'
                    scope = 'native-module'
                    status = 'unavailable'
                    reason = $Reason
                }
                if ($IncludeRecovery) {
                    $entry['recovery'] = [pscustomobject]@{
                        command = @('npm', '--prefix', $fridaDir, 'run', 'install', '--ignore-scripts=false')
                        workingDirectory = $root
                    }
                }
                $report = [pscustomobject]@{
                    status = 'current'
                    currentVersion = '7.2.0'
                    latestVersion = '7.2.0'
                    installMethod = 'npm'
                    optionalProviderReadiness = @([pscustomobject]$entry)
                }
                return [pscustomobject]@{
                    Root = $root
                    FridaDir = $fridaDir
                    Json = ($report | ConvertTo-Json -Depth 8 -Compress)
                }
            }

            Mock Write-MaintenanceEvent {
                param($Message, $EventID, $Type)
                $script:reaTestEvents.Add([pscustomobject]@{ Message = [string]$Message; EventID = $EventID; Type = $Type }) | Out-Null
            }
            Mock Write-Warning { }
            Mock Get-Command {
                param($Name, $CommandType)
                if ($Name -eq 'rea' -and [string]::IsNullOrEmpty([string]$CommandType)) { return $script:reaTestCommand }
                if ($Name -in @('npm.cmd', 'npm') -and $CommandType -eq 'Application') { return $script:reaTestNpmCommand }
                return $null
            }
            Mock Get-ReaAgentsInstalledVersion {
                $index = [Math]::Min($script:reaTestVersionIndex, $script:reaTestVersions.Count - 1)
                $script:reaTestVersionIndex++
                return $script:reaTestVersions[$index]
            }
            Mock Write-NativeCommandOutput {
                param($FilePath, $ArgumentList, $PassThru)
                $argsText = (@($ArgumentList) -join ' ')
                if ($argsText -eq 'update --json') {
                    $index = [Math]::Min($script:reaUpdateOutputIndex, $script:reaUpdateOutputs.Count - 1)
                    $script:reaUpdateOutputIndex++
                    $exitCode = $script:reaUpdateExitCodes[[Math]::Min($index, $script:reaUpdateExitCodes.Count - 1)]
                    $script:reaTestCalls.Add([pscustomobject]@{ FilePath = [string]$FilePath; Arguments = $argsText }) | Out-Null
                    $global:LASTEXITCODE = [int]$exitCode
                    if ($PassThru) { return @($script:reaUpdateOutputs[$index]) }
                    return
                }
                $script:reaTestRecoveryCalls.Add([pscustomobject]@{ FilePath = [string]$FilePath; Arguments = $argsText }) | Out-Null
                $script:reaTestCalls.Add([pscustomobject]@{ FilePath = [string]$FilePath; Arguments = $argsText }) | Out-Null
                $global:LASTEXITCODE = [int]$script:reaTestRecoveryExitCode
                if ($PassThru) { return @() }
            }
            Mock Sync-ReaAgentsOpenCode {
                param($ReaCommand)
                $script:reaTestSyncCalls.Add([string]$ReaCommand) | Out-Null
                return $script:reaTestSyncResult
            }
            $script:reaOldNoRea = $oldNoRea
        }

        AfterEach {
            Remove-Item -LiteralPath $script:reaTestLog -Force -ErrorAction SilentlyContinue
            foreach ($extraDir in @($script:reaTestExtraDirs)) {
                if (-not [string]::IsNullOrWhiteSpace([string]$extraDir)) {
                    Remove-Item -LiteralPath ([string]$extraDir) -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
            if ($null -ne $script:reaOldNoRea) {
                $env:WINMAINTENANCE_TEST_NO_REA_UPDATE = $script:reaOldNoRea
            }
            else {
                Remove-Item Env:\WINMAINTENANCE_TEST_NO_REA_UPDATE -ErrorAction SilentlyContinue
            }
        }

        It 'aktualisiert ueber rea update und gleicht bei Versionsaenderung OpenCode ab' {
            $result = Update-ReaAgents -LogPath $script:reaTestLog

            $result.Status | Should -Be 'aktualisiert'
            $result.Version | Should -Be '7.2.0'
            $script:reaTestCalls.Count | Should -Be 1
            $script:reaTestCalls[0].Arguments | Should -Be 'update --json'
            ($script:reaTestSyncCalls -join ',') | Should -Be 'C:\tools\rea.cmd'
            $result.Reason | Should -Match '7\.1\.0 -> 7\.2\.0'
            $result.Reason | Should -Match 'Skill aktualisiert'
        }

        It 'gleicht OpenCode nicht ab, wenn die Version unveraendert bleibt' {
            $script:reaTestVersions = @('7.2.0', '7.2.0')

            $result = Update-ReaAgents -LogPath $script:reaTestLog

            $result.Status | Should -Be 'bereits aktuell'
            $result.Version | Should -Be '7.2.0'
            $script:reaTestSyncCalls.Count | Should -Be 0
        }

        It 'meldet einen Fehler von rea update als Warnung ohne Abbruch' {
            $script:reaUpdateExitCodes = @(5)

            $result = Update-ReaAgents -LogPath $script:reaTestLog

            $result.Status | Should -Be 'fehlgeschlagen'
            $result.Reason | Should -Match 'Exit-Code 5'
            $script:reaTestSyncCalls.Count | Should -Be 0
            @($script:reaTestEvents | Where-Object { $_.EventID -eq 11005 -and $_.Message -match 'Exit-Code 5' }).Count | Should -Be 1
        }

        It 'ueberspringt ohne rea-Kommando mit Warnung 11005' {
            $script:reaTestCommand = $null

            $result = Update-ReaAgents -LogPath $script:reaTestLog

            $result.Status | Should -Be 'uebersprungen'
            $result.Reason | Should -Match 'rea-Kommando fehlt'
            @($script:reaTestEvents | Where-Object { $_.EventID -eq 11005 }).Count | Should -Be 1
        }

        It 'ueberspringt ohne Paket und ohne Kommando still' {
            $script:reaTestCommand = $null
            Mock Get-ReaAgentsInstalledVersion { $null }

            $result = Update-ReaAgents -LogPath $script:reaTestLog

            $result.Status | Should -Be 'uebersprungen'
            $result.Reason | Should -Match 'nicht installiert'
            @($script:reaTestEvents | Where-Object { $_.EventID -eq 11005 }).Count | Should -Be 0
        }

        It 'meldet Warnungen aus dem OpenCode-Abgleich ueber 11005' {
            $script:reaTestSyncResult = [pscustomobject]@{
                Status = 'warnung'
                Message = 'Skill aktualisiert'
                Warnings = @('OpenCode-REA-Eintrag waere durch das Setup aktiviert worden; urspruengliche Konfiguration mit disabled: true wiederhergestellt.')
            }

            $result = Update-ReaAgents -LogPath $script:reaTestLog

            $result.Status | Should -Be 'aktualisiert'
            @($script:reaTestEvents | Where-Object { $_.EventID -eq 11005 -and $_.Message -match 'disabled: true' }).Count | Should -Be 1
        }

        It 'ruft die Frida-Recovery bei module-load-failed auf und prueft danach erneut' {
            $fixture = & $script:reaNewFridaFixture
            $readyJson = $script:reaUpdateOutputs[0]
            $script:reaUpdateOutputs = @($fixture.Json, $readyJson)

            $result = Update-ReaAgents -LogPath $script:reaTestLog

            $result.Status | Should -Be 'aktualisiert'
            $script:reaUpdateOutputIndex | Should -Be 2
            $script:reaTestRecoveryCalls.Count | Should -Be 1
            $script:reaTestRecoveryCalls[0].FilePath | Should -Be 'C:\tools\npm.cmd'
            $script:reaTestRecoveryCalls[0].Arguments | Should -BeLike '*--prefix*run install --ignore-scripts=false*'
            $script:reaTestRecoveryCalls[0].Arguments | Should -Match ([regex]::Escape($fixture.FridaDir))
            ($script:reaTestSyncCalls -join ',') | Should -Be 'C:\tools\rea.cmd'
            (Get-Content -LiteralPath $script:reaTestLog -Raw) | Should -Match 'Frida-Bindung wiederhergestellt'
            @($script:reaTestEvents | Where-Object { $_.EventID -eq 11005 }).Count | Should -Be 0
        }

        It 'ueberspringt die Frida-Recovery, wenn Frida nicht installiert ist' {
            $fixture = & $script:reaNewFridaFixture -Reason 'dependency-absent' -IncludeRecovery $false
            $script:reaUpdateOutputs = @($fixture.Json)
            $script:reaTestVersions = @('7.2.0', '7.2.0')

            $result = Update-ReaAgents -LogPath $script:reaTestLog

            $result.Status | Should -Be 'bereits aktuell'
            $script:reaTestRecoveryCalls.Count | Should -Be 0
            $script:reaUpdateOutputIndex | Should -Be 1
            (Get-Content -LiteralPath $script:reaTestLog -Raw) | Should -Match 'Frida nicht installiert - uebersprungen'
            @($script:reaTestEvents | Where-Object { $_.EventID -eq 11005 }).Count | Should -Be 0
        }

        It 'fuehrt die Frida-Recovery nicht aus, wenn das Frida-Paket nicht vorhanden ist' {
            $fixture = & $script:reaNewFridaFixture -CreatePackage $false
            $script:reaUpdateOutputs = @($fixture.Json)
            $script:reaTestVersions = @('7.2.0', '7.2.0')

            $result = Update-ReaAgents -LogPath $script:reaTestLog

            $result.Status | Should -Be 'bereits aktuell'
            $script:reaTestRecoveryCalls.Count | Should -Be 0
            (Get-Content -LiteralPath $script:reaTestLog -Raw) | Should -Match 'Frida-Paket nicht gefunden - keine Recovery'
            @($script:reaTestEvents | Where-Object { $_.EventID -eq 11005 }).Count | Should -Be 0
        }

        It 'meldet eine fehlgeschlagene Frida-Recovery als Warnung 11005 ohne den Lauf abzubrechen' {
            $fixture = & $script:reaNewFridaFixture
            $script:reaUpdateOutputs = @($fixture.Json)
            $script:reaTestVersions = @('7.2.0', '7.2.0')
            $script:reaTestRecoveryExitCode = 7

            $result = Update-ReaAgents -LogPath $script:reaTestLog

            $result.Status | Should -Be 'bereits aktuell'
            $script:reaTestRecoveryCalls.Count | Should -Be 1
            $script:reaUpdateOutputIndex | Should -Be 1
            @($script:reaTestEvents | Where-Object { $_.EventID -eq 11005 -and $_.Message -match 'Frida-Recovery meldet Exit-Code 7' }).Count | Should -Be 1
        }

        It 'meldet eine nach der Recovery weiterhin nicht bereite Frida-Bindung als Warnung 11005' {
            $fixture = & $script:reaNewFridaFixture
            $script:reaUpdateOutputs = @($fixture.Json, $fixture.Json)
            $script:reaTestVersions = @('7.2.0', '7.2.0')

            $result = Update-ReaAgents -LogPath $script:reaTestLog

            $result.Status | Should -Be 'bereits aktuell'
            $script:reaUpdateOutputIndex | Should -Be 2
            $script:reaTestRecoveryCalls.Count | Should -Be 1
            @($script:reaTestEvents | Where-Object { $_.EventID -eq 11005 -and $_.Message -match 'nach Recovery nicht bereit' }).Count | Should -Be 1
        }

        It 'meldet fehlendes npm fuer die Frida-Recovery als Warnung 11005' {
            $fixture = & $script:reaNewFridaFixture
            $script:reaUpdateOutputs = @($fixture.Json)
            $script:reaTestVersions = @('7.2.0', '7.2.0')
            $script:reaTestNpmCommand = $null

            $result = Update-ReaAgents -LogPath $script:reaTestLog

            $result.Status | Should -Be 'bereits aktuell'
            $script:reaTestRecoveryCalls.Count | Should -Be 0
            @($script:reaTestEvents | Where-Object { $_.EventID -eq 11005 -and $_.Message -match "Kommando 'npm' nicht gefunden" }).Count | Should -Be 1
        }

        It 'beachtet den Testmodus ohne rea update auszufuehren' {
            $env:WINMAINTENANCE_TEST_NO_REA_UPDATE = '1'

            $result = Update-ReaAgents -LogPath $script:reaTestLog

            $result.Status | Should -Be 'bereits aktuell'
            @($script:reaTestCalls).Count | Should -Be 0
        }
    }
}

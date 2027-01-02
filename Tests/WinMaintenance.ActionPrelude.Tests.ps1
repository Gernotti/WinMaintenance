# Pester-Tests fuer die Uebernahme von Skriptvariablen in den Watchdog-Kindprozess.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Anlass: Die Wartungsschritte laufen bei aktivem Watchdog in einem
# Kindprozess, dem nur der Quelltext der Aktion uebergeben wird. TUI-
# Unteroptionen wie spybotScan oder windowsUpdateCacheClear waren dort leer,
# weil nur '$script:...' im Aktionstext stand. Get-MaintenanceActionPrelude
# erzeugt die Zuweisungen, die der Kindprozess davor benoetigt.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {
    $script:repoRoot = Split-Path -Parent $PSScriptRoot

}

Describe 'Get-MaintenanceActionPrelude' {

    InModuleScope WinMaintenance {

        It 'uebernimmt eine boolesche Skriptvariable als $true' {
            $result = @(Get-MaintenanceActionPrelude -ScriptBlock { if ($script:spybotScan) { Get-Date } } -Values @{ spybotScan = $true })

            $result.Count | Should -Be 1
            $result[0].Name | Should -Be 'spybotScan'
            $result[0].Literal | Should -Be '$true'
            $result[0].TypeName | Should -Be 'Boolean'
        }

        It 'uebernimmt $false' {
            $result = @(Get-MaintenanceActionPrelude -ScriptBlock { if ($script:windowsUpdateCacheClear) { Get-Date } } -Values @{ windowsUpdateCacheClear = $false })

            $result[0].Literal | Should -Be '$false'
        }

        It 'uebernimmt Zahlen invariant' {
            $result = @(Get-MaintenanceActionPrelude -ScriptBlock { $script:timeout } -Values @{ timeout = 50 })

            $result[0].Literal | Should -Be '50'
        }

        It 'maskiert Anfuehrungszeichen in Zeichenketten' {
            $result = @(Get-MaintenanceActionPrelude -ScriptBlock { $script:name } -Values @{ name = "O'Brien" })

            $result[0].Literal | Should -Be "'O''Brien'"
        }

        It 'uebernimmt Zeichenkettenlisten als PowerShell-Array' {
            $result = @(Get-MaintenanceActionPrelude -ScriptBlock { $script:ids } -Values @{ ids = @('winget:Anki.Anki', "libre'office") })

            $result[0].Literal | Should -Be "@('winget:Anki.Anki', 'libre''office')"
        }

        It 'uebernimmt Benutzerskripte als Objektarray mit Umlauten und Maskierung' {
            $scripts = @(
                [pscustomobject]@{
                    name = 'StartMenüCleaner'
                    path = '%USERPROFILE%\Documents\QuellCode\OpenCode_default\StartMenüCleaner\Skripte\startmenu.ps1'
                    admin = $true
                    enabled = $true
                    parameters = '-Repair -Backup'
                },
                [pscustomobject]@{
                    name = "O'Brien"
                    path = 'C:\Temp\a.ps1'
                    admin = $false
                    enabled = $false
                    parameters = ''
                }
            )
            $result = @(Get-MaintenanceActionPrelude -ScriptBlock { Invoke-UserScript -Scripts @($script:userScripts) } -Values @{ userScripts = $scripts })

            $result.Count | Should -Be 1
            $result[0].Name | Should -Be 'userScripts'
            $result[0].TypeName | Should -Be 'Object[]'
            $expectedLiteral = @'
@([pscustomobject]@{ name = 'StartMenüCleaner'; path = '%USERPROFILE%\Documents\QuellCode\OpenCode_default\StartMenüCleaner\Skripte\startmenu.ps1'; admin = $true; enabled = $true; parameters = '-Repair -Backup' }, [pscustomobject]@{ name = 'O''Brien'; path = 'C:\Temp\a.ps1'; admin = $false; enabled = $false; parameters = '' })
'@
            $expectedLiteral = $expectedLiteral.Trim()
            $result[0].Literal | Should -Be $expectedLiteral

            # Das Literal muss im Kindprozess wieder einen nutzbaren Objekt-Array ergeben.
            $literalFactory = [scriptblock]::Create($result[0].Literal)
            $recreated = @(& $literalFactory)
            $recreated.Count | Should -Be 2
            $recreated[0].name | Should -Be 'StartMenüCleaner'
            $recreated[0].admin | Should -Be $true
            $recreated[0].enabled | Should -Be $true
            $recreated[1].name | Should -Be "O'Brien"
            $recreated[1].parameters | Should -Be ''
        }

        It 'uebernimmt benutzerdefinierte Verzeichniseintraege als Objektarray' {
            $directories = @(
                [pscustomobject]@{ path = '%USERPROFILE%\Documents\temp\'; emptyOnly = $false },
                [pscustomobject]@{ path = 'D:\Leer\Ordner'; emptyOnly = $true }
            )
            $result = @(Get-MaintenanceActionPrelude -ScriptBlock { Clear-CustomCleanupDirectory -Path @($script:cleanupCustomDirectories) } -Values @{ cleanupCustomDirectories = $directories })

            $result.Count | Should -Be 1
            $result[0].Name | Should -Be 'cleanupCustomDirectories'
            $result[0].TypeName | Should -Be 'Object[]'
            $expectedLiteral = "@([pscustomobject]@{ path = '%USERPROFILE%\Documents\temp\'; emptyOnly = `$false }, [pscustomobject]@{ path = 'D:\Leer\Ordner'; emptyOnly = `$true })"
            $result[0].Literal | Should -Be $expectedLiteral

            $literalFactory = [scriptblock]::Create($result[0].Literal)
            $recreated = @(& $literalFactory)
            $recreated.Count | Should -Be 2
            $recreated[0].path | Should -Be '%USERPROFILE%\Documents\temp\'
            $recreated[0].emptyOnly | Should -BeFalse
            $recreated[1].path | Should -Be 'D:\Leer\Ordner'
            $recreated[1].emptyOnly | Should -BeTrue
        }

        It 'uebernimmt verschachtelte Dictionaries als PSCustomObject' {
            $result = @(Get-MaintenanceActionPrelude -ScriptBlock { $script:config } -Values @{ config = @{ aktiv = $true; werte = @(1, 'zwei') } })

            $result[0].Literal | Should -Be '[pscustomobject]@{ aktiv = $true; werte = @(1, ''zwei'') }'
        }

        It 'meldet nicht uebertragbare Typen ohne Literal' {
            $result = @(Get-MaintenanceActionPrelude -ScriptBlock { $script:options } -Values @{ options = [guid]::NewGuid() })

            $result.Count | Should -Be 1
            $result[0].Literal | Should -BeNullOrEmpty
            $result[0].TypeName | Should -Be 'Guid'
        }

        It 'uebernimmt jede Variable nur einmal' {
            $result = @(Get-MaintenanceActionPrelude -ScriptBlock {
                    if ($script:a -and $script:a) { $script:b }
                } -Values @{ a = $true; b = 2; c = 3 })

            $result.Count | Should -Be 2
            ($result | ForEach-Object { $_.Name }) -join ',' | Should -Be 'a,b'
        }

        It 'ignoriert normale und Umgebungsvariablen' {
            $result = @(Get-MaintenanceActionPrelude -ScriptBlock { $lokal = $env:TEMP; $lokal } -Values @{ lokal = 'x' })

            $result.Count | Should -Be 0
        }

        It 'ueberspringt Skriptvariablen ohne Wert im Aufrufer' {
            $result = @(Get-MaintenanceActionPrelude -ScriptBlock { $script:gibtEsNicht } -Values @{})

            $result.Count | Should -Be 0
        }
    }
}

Describe 'Wartungsskript: Variablen im Watchdog-Kindprozess' {

    It 'erzeugt die Zuweisungen vor dem Aktionstext' {
        $skript = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $skript | Should -Match '& \$maintenanceModule \{'
        $skript | Should -Match 'Get-MaintenanceActionPrelude -ScriptBlock \$block -Values \$values'
        $skript | Should -Match '\$preludeText'
        $skript | Should -Match 'Import-Module ''\$escapedModulePath'' -Force'
    }

    It 'erzeugt das Kindskript mit escaptem Modulaufruf und Setup im try-Block' {
        # Regression 0.71.3: Der unescapte Ausdruck '& $maintenanceModule' wurde
        # beim Expandieren des Here-Strings zu '& WinMaintenance' und liess
        # jeden Schritt im Watchdog-Kindprozess sofort scheitern. Fruehe Fehler
        # ausserhalb des try-Blocks erzeugten zudem U+FFFD in der Ausgabe.
        $skript = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw
        $startMarker = '$childScript = @"'
        $start = $skript.IndexOf($startMarker)
        $start | Should -BeGreaterThan 0
        $end = $skript.IndexOf("`n`"@", $start)
        $end | Should -BeGreaterThan $start
        $template = $skript.Substring($start, $end - $start)

        $template.Contains('& `$maintenanceModule { param(`$LogPath)') | Should -Be $true
        $template.Contains('& $maintenanceModule {') | Should -Be $false
        $tryIndex = $template.IndexOf('try {')
        $tryIndex | Should -BeGreaterThan 0
        $tryIndex | Should -BeLessThan $template.IndexOf("Import-Module '`$escapedModulePath' -Force")
        $tryIndex | Should -BeLessThan $template.IndexOf('`$maintenanceModule = Get-Module -Name ''WinMaintenance''')
        $tryIndex | Should -BeLessThan $template.IndexOf('$preludeText')
        $tryIndex | Should -BeLessThan $template.IndexOf('[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding(`$false)')
    }

    It 'fuehrt die expandierte Kindskript-Vorlage als separaten Prozess erfolgreich und mit UTF-8-Fehlertext aus' {
        # Zusaetzlich zur statischen Pruefung wird hier die echte Vorlage aus
        # Invoke-MaintenanceStep expandiert und als eigener Prozess gestartet.
        # Das deckt den Watchdog-Kindprozesspfad ab, den die Integrationstests
        # mit WINMAINTENANCE_TEST_CONTEXT=Current nicht durchlaufen.
        $skriptPfad = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
        $tokens = $null
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($skriptPfad, [ref]$tokens, [ref]$errors)
        $childScriptAssignment = $ast.Find({
                param($Node)
                $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                $Node.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and
                $Node.Left.VariablePath.UserPath -eq 'childScript'
            }, $true)
        ($null -ne $childScriptAssignment) | Should -Be $true
        $template = [scriptblock]::Create($childScriptAssignment.Right.Extent.Text)

        $render = {
            param($ModulePath, $LogPath, $ActionText, $MarkerPath, $FailureMarkerText)
            # Die Variablennamen werden im expandierten Here-String verwendet und
            # daher per Set-Variable im lokalen Scope bereitgestellt.
            $templateValues = @{
                escapedModulePath = $ModulePath
                escapedLogPath = $LogPath
                preludeText = ''
                escapedActionDoneMarkerPath = $MarkerPath
                failureMarker = $FailureMarkerText
                Action = [scriptblock]::Create($ActionText)
            }
            foreach ($entry in $templateValues.GetEnumerator()) {
                Set-Variable -Name $entry.Key -Value $entry.Value -Scope Local
            }
            & $template
        }

        $tempDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_childscript_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
        $enginePath = (Get-Process -Id $PID).Path
        $manifestPath = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

        $runTemplate = {
            param($Name, $ModulePath, $ActionText, $FailureMarkerText)
            $scriptPath = Join-Path $tempDir ($Name + '.ps1')
            $markerPath = Join-Path $tempDir ($Name + '.done')
            $logPath = Join-Path $tempDir ($Name + '.log')
            $scriptText = & $render $ModulePath $logPath $ActionText $markerPath $FailureMarkerText
            [IO.File]::WriteAllText($scriptPath, $scriptText, (New-Object Text.UTF8Encoding $true))

            $startInfo = New-Object System.Diagnostics.ProcessStartInfo
            $startInfo.FileName = $enginePath
            $startInfo.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`""
            $startInfo.UseShellExecute = $false
            $startInfo.RedirectStandardOutput = $true
            $startInfo.RedirectStandardError = $true
            $startInfo.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
            $startInfo.StandardErrorEncoding = New-Object System.Text.UTF8Encoding($false)
            $startInfo.WorkingDirectory = $tempDir
            $process = [System.Diagnostics.Process]::Start($startInfo)
            $stderr = $process.StandardError.ReadToEnd()
            $stdout = $process.StandardOutput.ReadToEnd()
            $process.WaitForExit()
            $exitCode = $process.ExitCode
            $process.Dispose()
            $marker = if (Test-Path -LiteralPath $markerPath) { Get-Content -LiteralPath $markerPath -Raw } else { '' }
            return [pscustomobject]@{
                ExitCode = $exitCode
                StdOut = $stdout
                StdErr = $stderr
                Marker = $marker
                ScriptText = $scriptText
            }
        }

        try {
            $success = & $runTemplate 'success' $manifestPath "'child-ok'" '__WMINT_FAIL__'
            $success.ScriptText | Should -Match '& \$maintenanceModule \{'
            $success.ScriptText | Should -Not -Match '& WinMaintenance \{'
            $success.ExitCode | Should -Be 0
            $success.StdErr | Should -BeNullOrEmpty
            $success.Marker | Should -Be 'ok'

            $failure = & $runTemplate 'failure' $manifestPath "throw 'Kindfehler: ausführbaren Prüfen'" '__WMINT_FAIL__'
            $failure.ExitCode | Should -Be 1
            $failure.StdErr | Should -Match ([regex]::Escape('__WMINT_FAIL__Kindfehler: ausführbaren Prüfen'))
            $failure.StdErr.Contains([char]0xFFFD) | Should -Be $false
            $failure.StdErr | Should -Not -Match 'Ã¤|Ã¶|Ã¼|ÃŸ'

            $early = & $runTemplate 'early' (Join-Path $tempDir 'fehlt\WinMaintenance.psd1') "'child-ok'" '__WMINT_EARLY__'
            $early.ExitCode | Should -Be 1
            $early.StdErr | Should -Match '__WMINT_EARLY__'
            $early.StdErr.Contains([char]0xFFFD) | Should -Be $false
        }
        finally {
            Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'ruft private Modulfunktionen nur im Modulkontext auf' {
        # Das Wartungsskript sieht nur exportierte Funktionen. Private Helfer
        # (Private\*.ps1) sind ausschliesslich ueber '& $maintenanceModule { ... }'
        # erreichbar; ein direkter Aufruf scheitert erst zur Laufzeit.
        $moduleManifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'
        Import-Module $moduleManifest -Force
        $exportiert = @((Get-Command -Module 'WinMaintenance').Name)

        $privateNamen = @()
        foreach ($datei in (Get-ChildItem -LiteralPath (Join-Path $repoRoot 'WinMaintenance\Private') -Filter '*.ps1')) {
            $tokens = $null
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($datei.FullName, [ref]$tokens, [ref]$errors)
            $privateNamen += @($ast.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) |
                    ForEach-Object { $_.Name })
        }
        $nurPrivat = @($privateNamen | Where-Object { $exportiert -notcontains $_ } | Select-Object -Unique)

        $skriptPfad = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
        $tokens = $null
        $errors = $null
        $skriptAst = [System.Management.Automation.Language.Parser]::ParseFile($skriptPfad, [ref]$tokens, [ref]$errors)

        $verstoesse = @()
        foreach ($befehl in $skriptAst.FindAll({ param($Node) $Node -is [System.Management.Automation.Language.CommandAst] }, $true)) {
            $name = $befehl.GetCommandName()
            if (-not $name -or $nurPrivat -notcontains $name) { continue }

            $imModulkontext = $false
            $knoten = $befehl.Parent
            while ($null -ne $knoten) {
                if ($knoten -is [System.Management.Automation.Language.ScriptBlockExpressionAst] -and
                    $knoten.Parent -is [System.Management.Automation.Language.CommandAst]) {
                    $elemente = @($knoten.Parent.CommandElements)
                    if ($elemente.Count -ge 1 -and @('$maintenanceModule', '$module') -contains $elemente[0].Extent.Text) {
                        $imModulkontext = $true
                        break
                    }
                }
                $knoten = $knoten.Parent
            }
            if (-not $imModulkontext) {
                $verstoesse += "$name (Zeile $($befehl.Extent.StartLineNumber))"
            }
        }

        ($verstoesse -join ', ') | Should -BeNullOrEmpty
    }

    It 'verwendet im Kindprozess keine unuebernommenen Aktionen' {
        # Jede Aktion mit '$script:...' muss ueber das Prelude abgedeckt sein;
        # das stellt sicher, dass keine Option still wirkungslos bleibt.
        $skriptPfad = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
        $tokens = $null
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($skriptPfad, [ref]$tokens, [ref]$errors)

        $aktionen = @($ast.FindAll({
                    param($Node)
                    $Node -is [System.Management.Automation.Language.CommandAst] -and
                    $Node.GetCommandName() -eq 'Invoke-MaintenanceStep'
                }, $true))

        $aktionen.Count | Should -BeGreaterThan 0
        foreach ($aktion in $aktionen) {
            $elements = @($aktion.CommandElements)
            $actionIndex = -1
            for ($i = 0; $i -lt $elements.Count; $i++) {
                if ($elements[$i].Extent.Text -eq '-Action') { $actionIndex = $i; break }
            }
            if ($actionIndex -lt 0 -or ($actionIndex + 1) -ge $elements.Count) { continue }
            $scriptBlock = $elements[$actionIndex + 1]
            $referenzen = @($scriptBlock.FindAll({
                        param($Node)
                        $Node -is [System.Management.Automation.Language.VariableExpressionAst] -and
                        $Node.VariablePath.UserPath -like 'script:*'
                    }, $true))
            # Derzeitige Aktionen mit Skriptvariablen: Bloatware, Java, Windows Update,
            # Conda, Spybot, Spiele, MiKTeX sowie der eingeschraenkte Modus.
            foreach ($referenz in $referenzen) {
                $referenz.VariablePath.UserPath | Should -Match '^script:(bloatwareExcludedNames|javaStopProcesses|windowsUpdateCacheClear|winUpdateRunUpdates|condaAllEnvironments|spybotScan|spybotUpdate|gamesTimeoutMinutes|remoteLinuxRPi3|remoteLinuxRPi5|remoteLinuxReboot|remoteLinuxRebootForce|remoteLinuxTimeoutMinutes|restrictedMode|cleanupTempDirectories|cleanupRecycleBin|cleanupCleanMgr|cleanupOldLogs|cleanupCustomDirectories|additionalProgramsDisabled|userScripts|sfcResultPath|dismResultPath|miktexPackageDatabase|miktexPackages|miktexFndb|lyxUpdate|gameSteam|gameUbisoft|gameEpic|gameKnossos|gameMetaHorizon|gameRaiPal|gameSideQuest|cliOpencode|cliOpencodePlugins|cliOpenspec|cliLlmfit|cliPi|cliPiExtensions|cliPester|cliPSScriptAnalyzer|cliJDownloader|cliBleachBit|cliOcct|cliReaAgents|defenderSignatures|defenderQuickScan|avSystemScan|virtualBoxUpdate|linuxRunVirtualBox|linuxRunWsl|linuxRunRemoteLinux|linuxRemoteDeviceIds)$'
            }
        }
    }

    It 'verwendet in Aktionen keine unqualifizierten Variablen aus dem Hauptskript' {
        # Der Kindprozess kennt nur Skriptvariablen (script:) aus dem Prelude
        # und den im Wrapper definierten Modul-Kontext. Unqualifizierte
        # Variablen muessen in der Aktion selbst zugewiesen werden, sonst sind
        # sie dort leer (Lauf 01.01.2027 23:37: $diskCleanupArguments).
        $skriptPfad = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
        $tokens = $null
        $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($skriptPfad, [ref]$tokens, [ref]$errors)

        $automatisch = @('_', 'PSItem', 'true', 'false', 'null', 'args', 'input', 'this',
            'PSScriptRoot', 'PSCommandPath', 'PID', 'HOME', 'PWD', 'Error', 'LASTEXITCODE',
            'Matches', 'OFS', 'Host', 'Console', 'StackTrace', 'ExecutionContext',
            'MyInvocation', 'PSBoundParameters', 'PSVersionTable', 'maintenanceModule')
        $verstoesse = @()
        $aktionen = @($ast.FindAll({
                    param($Node)
                    $Node -is [System.Management.Automation.Language.CommandAst] -and
                    $Node.GetCommandName() -eq 'Invoke-MaintenanceStep'
                }, $true))
        foreach ($aktion in $aktionen) {
            $elements = @($aktion.CommandElements)
            $actionIndex = -1
            for ($i = 0; $i -lt $elements.Count; $i++) {
                if ($elements[$i].Extent.Text -eq '-Action') { $actionIndex = $i; break }
            }
            if ($actionIndex -lt 0 -or ($actionIndex + 1) -ge $elements.Count) { continue }
            $scriptBlock = $elements[$actionIndex + 1]
            $lokal = @{}
            $scriptBlock.FindAll({
                    param($Node)
                    $Node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                    $Node.Left -is [System.Management.Automation.Language.VariableExpressionAst]
                }, $true) | ForEach-Object { $lokal[$_.Left.VariablePath.UserPath] = $true }
            $scriptBlock.FindAll({
                    param($Node) $Node -is [System.Management.Automation.Language.ParameterAst]
                }, $true) | ForEach-Object { $lokal[$_.Name.VariablePath.UserPath] = $true }
            $scriptBlock.FindAll({
                    param($Node) $Node -is [System.Management.Automation.Language.ForEachStatementAst]
                }, $true) | ForEach-Object { if ($_.Variable) { $lokal[$_.Variable.VariablePath.UserPath] = $true } }
            $namen = @($scriptBlock.FindAll({
                        param($Node) $Node -is [System.Management.Automation.Language.VariableExpressionAst]
                    }, $true) | ForEach-Object { $_.VariablePath.UserPath } | Sort-Object -Unique)
            foreach ($name in $namen) {
                if ($name -match ':') { continue }
                if ($automatisch -contains $name) { continue }
                if ($lokal.ContainsKey($name)) { continue }
                $verstoesse += "$name (Zeile $($aktion.Extent.StartLineNumber))"
            }
        }

        ($verstoesse -join ', ') | Should -BeNullOrEmpty
    }
}

Describe 'Invoke-VirtualBoxManageQuery' {

    InModuleScope WinMaintenance {

        BeforeAll {
            function New-FakeVBoxManage {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
                    Justification = 'Testdaten-Factory; schreibt nur eine temporaere Datei.')]
                param([string]$Content)
                $path = Join-Path ([IO.Path]::GetTempPath()) ('fake_vboxmanage_' + [guid]::NewGuid().ToString('N') + '.ps1')
                Set-Content -LiteralPath $path -Value $Content -Encoding UTF8
                return $path
            }
        }

        It 'liefert die Ausgabe eines erfolgreichen Aufrufs' {
            $fake = New-FakeVBoxManage -Content 'Write-Output "Pack no. 0: Oracle VM VirtualBox Extension Pack"; exit 0'
            try {
                $query = Invoke-VirtualBoxManageQuery -VBoxManagePath $fake -Arguments @('list', 'extpacks')

                $query.Success | Should -Be $true
                $query.ExitCode | Should -Be 0
                $query.Output | Should -Match 'Oracle VM VirtualBox Extension Pack'
            }
            finally {
                Remove-Item -LiteralPath $fake -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wiederholt einen fehlgeschlagenen Aufruf und protokolliert den Fehler' {
            $counter = Join-Path ([IO.Path]::GetTempPath()) ('fake_vboxmanage_count_' + [guid]::NewGuid().ToString('N') + '.txt')
            $fake = New-FakeVBoxManage -Content @"
Add-Content -LiteralPath '$counter' -Value 'x'
Write-Output 'VBoxManage.exe: error: The VBoxSDS windows service is disabled.'
exit 1
"@
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vboxquery_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $query = Invoke-VirtualBoxManageQuery -VBoxManagePath $fake -Arguments @('list', 'runningvms') -RetryCount 3 -RetryDelaySeconds 0 -LogPath $logFile

                $query.Success | Should -Be $false
                $query.ExitCode | Should -Be 1
                @(Get-Content -LiteralPath $counter).Count | Should -Be 3

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'VBoxManage list runningvms fehlgeschlagen'
                $log | Should -Match 'Exit-Code 1, 3 Versuche'
                $log | Should -Match 'VBoxSDS'
            }
            finally {
                Remove-Item -LiteralPath $fake -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $counter -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet einen fehlenden VBoxManage-Pfad ohne Ausnahme' {
            $query = Invoke-VirtualBoxManageQuery -VBoxManagePath (Join-Path ([IO.Path]::GetTempPath()) 'gibt-es-nicht.exe') -Arguments @('list', 'runningvms')

            $query.Success | Should -Be $false
            $query.ExitCode | Should -BeNullOrEmpty
        }

        It 'liest die laufenden Maschinen aus der Ausgabe' {
            $fake = New-FakeVBoxManage -Content 'Write-Output "`"Debian`" {e467938b-e078-476e-bff1-3000da2fb7b3}"; exit 0'
            try {
                $names = @(Get-VirtualBoxRunningMachine -VBoxManagePath $fake)

                $names.Count | Should -Be 1
                $names[0] | Should -Be 'Debian'
            }
            finally {
                Remove-Item -LiteralPath $fake -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert ein leeres Array, wenn keine Maschine laeuft' {
            $fake = New-FakeVBoxManage -Content 'exit 0'
            try {
                $result = Get-VirtualBoxRunningMachine -VBoxManagePath $fake

                # Leeres Array, nicht $null: "keine VM" und "Zustand unbekannt"
                # muessen unterscheidbar bleiben.
                ($null -eq $result) | Should -Be $false
                @($result).Count | Should -Be 0
            }
            finally {
                Remove-Item -LiteralPath $fake -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liest Name und Version des Extension Packs' {
            $fake = New-FakeVBoxManage -Content @'
Write-Output "Pack no. 0: Oracle VM VirtualBox Extension Pack"
Write-Output "Version:      7.2.22"
exit 0
'@
            try {
                $pack = Get-VirtualBoxExtensionPack -VBoxManagePath $fake

                $pack.Installed | Should -Be $true
                $pack.Name | Should -Be 'Oracle VM VirtualBox Extension Pack'
                $pack.Version | Should -Be '7.2.22'
            }
            finally {
                Remove-Item -LiteralPath $fake -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert $null, wenn VBoxManage fehlschlaegt' {
            $fake = New-FakeVBoxManage -Content 'Write-Output "VBoxManage.exe: error: The VBoxSDS windows service is disabled."; exit 1'
            try {
                Get-VirtualBoxExtensionPack -VBoxManagePath $fake -RetryDelaySeconds 0 | Should -Be $null
                Get-VirtualBoxRunningMachine -VBoxManagePath $fake -RetryDelaySeconds 0 | Should -Be $null
            }
            finally {
                Remove-Item -LiteralPath $fake -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

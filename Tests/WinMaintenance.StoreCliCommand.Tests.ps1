# Pester 6: ausschliesslich harmlose Testprozesse, keine Store-Aktualisierungen.
BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    . (Join-Path $repoRoot 'WinMaintenance\Private\Test-MaintenanceWatchdogDisabled.ps1')
    . (Join-Path $repoRoot 'WinMaintenance\Private\Invoke-StoreCliCommand.ps1')
}

Describe 'Invoke-StoreCliCommand' {
    BeforeAll {
        $script:powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

        function global:Get-TestProcessArgument {
            param([string]$Code)
            $Code = '$ProgressPreference = ''SilentlyContinue''; ' + $Code
            $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Code))
            @('-NoLogo', '-NoProfile', '-NonInteractive', '-EncodedCommand', $encoded)
        }
    }

    # EncodedCommand vermeidet Shell-Quoting und erlaubt gezielte Pipe-Tests.

    It 'unterstuetzt einen Funktions-Stub mit Argumenten und explizitem Exit-Code' {
        function Test-StoreCliStub {
            param([string]$Operation)
            "Aufruf: $Operation"
            Write-Error 'Testfehler' -ErrorAction Continue
            $global:LASTEXITCODE = 23
        }
        $result = Invoke-StoreCliCommand -FilePath 'Test-StoreCliStub' -ArgumentList @('updates')
        $result.ExitCode | Should -Be 23
        $result.Output | Should -Be ("Aufruf: updates" + [Environment]::NewLine + 'Testfehler')
    }

    It 'setzt fuer Funktions-Stubs einen vorherigen LASTEXITCODE zurueck' {
        function Test-StoreCliStub { 'No updates found' }
        $previousExitCode = $global:LASTEXITCODE
        try {
            $global:LASTEXITCODE = 99
            $result = Invoke-StoreCliCommand -FilePath 'Test-StoreCliStub' -ArgumentList @('updates')
            $result.ExitCode | Should -Be 0
            $result.Output | Should -Be 'No updates found'
        }
        finally {
            $global:LASTEXITCODE = $previousExitCode
        }
    }

    It 'liefert exakt Exit-Code 0 und kombiniert UTF-8-Ausgaben ohne Zusatzobjekte' {
        $code = '[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false); [Console]::Out.Write("Gruesse: äöü"); [Console]::Error.Write("Fehler: ß"); exit 0'
        $results = @(Invoke-StoreCliCommand -FilePath $powerShellPath -ArgumentList (Get-TestProcessArgument $code))
        $results.Count | Should -Be 1
        $results[0].ExitCode | Should -Be 0
        ($results[0].ExitCode -is [int]) | Should -Be $true
        $results[0].Output | Should -Be 'Gruesse: äöüFehler: ß'
    }

    It 'gibt einen von null verschiedenen Exit-Code unveraendert zurueck' {
        $result = Invoke-StoreCliCommand -FilePath $powerShellPath -ArgumentList (Get-TestProcessArgument '[Console]::Error.Write("Fehlschlag"); exit 37')
        $result.ExitCode | Should -Be 37
        $result.Output | Should -Be 'Fehlschlag'
    }

    It 'schliesst ohne Apply die Eingabe sofort mit EOF' {
        $result = Invoke-StoreCliCommand -FilePath $powerShellPath -ArgumentList (Get-TestProcessArgument '$inputText = [Console]::In.ReadToEnd(); [Console]::Out.Write("EOF:" + $inputText.Length)') -TimeoutSeconds 5
        $result.ExitCode | Should -Be 0
        $result.Output | Should -Be 'EOF:0'
    }

    It 'sendet mit Apply genau eine y-Zeile und anschliessend EOF' {
        $result = Invoke-StoreCliCommand -FilePath $powerShellPath -ArgumentList (Get-TestProcessArgument '$line = [Console]::In.ReadLine(); $remaining = [Console]::In.ReadToEnd(); [Console]::Out.Write($line + ":" + $remaining.Length)') -Apply -TimeoutSeconds 5
        $result.ExitCode | Should -Be 0
        $result.Output | Should -Be 'y:0'
    }

    It 'leert beide Ausgabekanaele auch bei grossen Datenmengen ohne Deadlock' {
        $code = '$text = "x" * 131072; [Console]::Out.Write($text); [Console]::Error.Write($text); exit 0'
        $result = Invoke-StoreCliCommand -FilePath $powerShellPath -ArgumentList (Get-TestProcessArgument $code) -TimeoutSeconds 5
        $result.ExitCode | Should -Be 0
        $result.Output.Length | Should -Be 262144
        $result.Output | Should -Match '^x+$'
    }

    It 'zitiert Argumente mit Leerzeichen und abschliessenden Backslashes sicher' {
        $scriptPath = Join-Path $TestDrive 'Argument Test.ps1'
        [IO.File]::WriteAllText($scriptPath, 'param([string]$Value) [Console]::Out.Write($Value)', (New-Object Text.UTF8Encoding($true)))
        $value = 'C:\Pfad mit Leerzeichen\'
        $result = Invoke-StoreCliCommand -FilePath $powerShellPath -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $scriptPath, $value)
        $result.ExitCode | Should -Be 0
        $result.Output | Should -Be $value
    }

    It 'weist Argumente mit eingebetteten Anfuehrungszeichen zurueck' {
        $thrown = $null
        try { Invoke-StoreCliCommand -FilePath $powerShellPath -ArgumentList @('un"zulaessig') } catch { $thrown = $_.Exception.Message }
        $thrown | Should -Match 'Anfuehrungszeichen'
    }

    It 'meldet fehlende Anwendungen auf Deutsch' {
        $thrown = $null
        try { Invoke-StoreCliCommand -FilePath 'wmint-store-cli-nicht-vorhanden.exe' } catch { $thrown = $_.Exception.Message }
        $thrown | Should -Match 'nicht\ gefunden'
    }

    It 'meldet auch eine vorhandene, aber nicht startbare Anwendung auf Deutsch' {
        # Statt einer ungueltigen Binaerdatei (Windows zeigt dafuer je nach
        # Umgebung einen modalen 16-Bit-Dialog) wird eine gueltige Anwendung
        # exklusiv gesperrt: CreateProcess scheitert deterministisch mit einer
        # Freigabeverletzung, ohne dass ein Fenster erscheint.
        $lockedExe = Join-Path $TestDrive 'gesperrt.exe'
        Copy-Item -LiteralPath (Join-Path $env:SystemRoot 'System32\whoami.exe') -Destination $lockedExe -Force
        $lock = $null
        $thrown = $null
        try {
            $lock = [IO.File]::Open($lockedExe, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None)
            try { Invoke-StoreCliCommand -FilePath $lockedExe -TimeoutSeconds 5 } catch { $thrown = $_.Exception.Message }
        }
        finally {
            if ($null -ne $lock) { $lock.Dispose() }
        }
        $thrown | Should -Match 'konnte\ nicht\ gestartet\ werden'
    }

    It 'validiert die Grenzen des Zeitlimits' {
        # Parameterpruefung in einem eigenen Prozess, damit sie in Windows
        # PowerShell 5.1 und PowerShell 7 gleich ausgewertet wird.
        $helperPath = (Join-Path $repoRoot 'WinMaintenance\Private\Invoke-StoreCliCommand.ps1').Replace("'", "''")
        foreach ($invalidTimeout in @(0, 181001)) {
            $code = ". '$helperPath'; try { Invoke-StoreCliCommand -FilePath 'nicht-vorhanden.exe' -TimeoutSeconds $invalidTimeout -ErrorAction Stop; exit 9 } catch { if (`$_.FullyQualifiedErrorId -like 'ParameterArgumentValidationError*') { exit 0 }; exit 8 }"
            $result = Invoke-StoreCliCommand -FilePath $powerShellPath -ArgumentList (Get-TestProcessArgument $code)
            $result.ExitCode | Should -Be 0
        }
    }

    It 'akzeptiert das obere Zeitlimit von 181000 Sekunden in einem frischen Prozess' {
        $helperPath = (Join-Path $repoRoot 'WinMaintenance\Private\Invoke-StoreCliCommand.ps1').Replace("'", "''")
        $code = ". '$helperPath'; function Test-StoreCliGrenze { 'Grenze akzeptiert'; `$global:LASTEXITCODE = 0 }; try { `$result = Invoke-StoreCliCommand -FilePath 'Test-StoreCliGrenze' -TimeoutSeconds 181000 -ErrorAction Stop; if (`$result.ExitCode -eq 0 -and `$result.Output -eq 'Grenze akzeptiert') { exit 0 }; exit 9 } catch { exit 8 }"
        $result = Invoke-StoreCliCommand -FilePath $powerShellPath -ArgumentList (Get-TestProcessArgument $code)
        $result.ExitCode | Should -Be 0
    }

    It 'beendet nach dem Zeitlimit auch einen gestarteten Kindprozess' {
        $pidFile = Join-Path $TestDrive 'child.pid'
        $escapedPath = $pidFile.Replace("'", "''")
        $code = '$child = Start-Process -FilePath $env:ComSpec -ArgumentList ''/d /c ping -n 60 127.0.0.1 >nul'' -WindowStyle Hidden -PassThru; [IO.File]::WriteAllText(''{0}'', ([string]$child.Id + '';'' + [string]$child.StartTime.Ticks)); Start-Sleep -Seconds 60' -f $escapedPath
        $watch = [Diagnostics.Stopwatch]::StartNew()
        try {
            $thrown = $null
            try { Invoke-StoreCliCommand -FilePath $powerShellPath -ArgumentList (Get-TestProcessArgument $code) -TimeoutSeconds 5 } catch { $thrown = $_.Exception.Message }
            $thrown | Should -Match 'Zeitlimit\ von\ 5\ Sekunden'
            $watch.Stop()
            ($watch.Elapsed.TotalSeconds -lt 15) | Should -Be $true
            (Test-Path -LiteralPath $pidFile) | Should -Be $true
            # PID und Startzeit festhalten: Unter paralleler Last kann die PID
            # sofort an einen anderen Prozess vergeben werden.
            $parts = [IO.File]::ReadAllText($pidFile).Split(';')
            $childId = [int]$parts[0]
            $childStart = [long]$parts[1]
            $childGone = $false
            for ($attempt = 0; $attempt -lt 50; $attempt++) {
                $childProcess = Get-Process -Id $childId -ErrorAction SilentlyContinue
                if ($null -eq $childProcess -or $childProcess.StartTime.Ticks -ne $childStart) {
                    $childGone = $true
                    break
                }
                Start-Sleep -Milliseconds 100
            }
            $childGone | Should -Be $true
        }
        finally {
            if (Test-Path -LiteralPath $pidFile) {
                $childId = [int]([IO.File]::ReadAllText($pidFile).Split(';')[0])
                Stop-Process -Id $childId -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

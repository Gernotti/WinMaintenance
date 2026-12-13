# Pester-Tests fuer Optimize-Drive (Dateisystem- und Medientyp-Whitelist).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Ausfuehren:  Invoke-Pester -Path .\Tests
#
# Geprueft wird:
# - HDD (NTFS) wird mit '/D' defragmentiert, Abschnitt in der Tageslogdatei
# - SSD (NTFS) erhaelt einen Retrim mit '/L', Abschnitt in der Tageslogdatei
# - exFAT wird auf HDDs defragmentiert, auf SSDs aber ohne Tool-Aufruf
#   uebersprungen (Retrim nur NTFS/ReFS)
# - fremde Dateisysteme (z. B. ext4) werden ohne Tool-Aufruf uebersprungen
# - unklare Medientypen (z. B. Unspecified) werden uebersprungen
#
# Die Zaehlungen werden ueber das jeweilige Volume eindeutig gefiltert,
# damit Mocks verschiedener Tests sich nicht gegenseitig beeinflussen.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Optimize-Drive (Dateisystem- und Medientyp-Whitelist)' {

    InModuleScope WinMaintenance {

        # defrag.exe durch eine testbare Funktion ersetzen, damit Mock greift
        # und die Argumente geprueft werden koennen.
        BeforeAll {
            function defrag {
                param(
                    [string]$Volume,
                    [string]$Operation,
                    [string]$VerboseSwitch
                )
                Write-Verbose "Test-Stub: $Volume $Operation $VerboseSwitch"
            }
        }

        It 'defragmentiert ein NTFS-Volume auf einer HDD mit /D' {
            Mock Write-EventLog { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'C'; DriveType = 'Fixed'; FileSystem = 'NTFS' } }
            Mock Get-DiskMediaType { 'HDD' }
            Mock defrag { 'Mock: defrag' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Optimize-Drive

                Should -Invoke defrag -Times 1 -Exactly -ParameterFilter {
                    $Volume -eq 'C:' -and $Operation -eq '/D'
                }
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match '=== Defragmentierung \|'
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Defragmentierung: C: \(HDD\)'
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Mock: defrag'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fuehrt auf einem NTFS-Volume mit SSD einen Retrim mit /L aus' {
            Mock Write-EventLog { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'C'; DriveType = 'Fixed'; FileSystem = 'NTFS' } }
            Mock Get-DiskMediaType { 'SSD' }
            Mock defrag { 'Mock: defrag' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Optimize-Drive

                Should -Invoke defrag -Times 1 -Exactly -ParameterFilter {
                    $Volume -eq 'C:' -and $Operation -eq '/L'
                }
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Retrim: C: \(SSD\)'
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Mock: defrag'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt den Retrim auf einem exFAT-Volume ohne Tool-Aufruf' {
            Mock Write-EventLog { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'D'; DriveType = 'Fixed'; FileSystem = 'exFAT' } }
            Mock Get-DiskMediaType { 'SSD' }
            Mock defrag { 'Mock: defrag' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Optimize-Drive } | Should -Not -Throw

                Should -Invoke defrag -Times 0 -Exactly -ParameterFilter { $Volume -eq 'D:' }
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match "Retrim fuer Laufwerk D:.*exFAT.*nur NTFS/ReFS"
                $content | Should -Match '=== Defragmentierung erledigt nach'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'defragmentiert ein exFAT-Volume auf einer HDD weiterhin mit /D' {
            Mock Write-EventLog { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'D'; DriveType = 'Fixed'; FileSystem = 'exFAT' } }
            Mock Get-DiskMediaType { 'HDD' }
            Mock defrag { 'Mock: defrag' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Optimize-Drive

                Should -Invoke defrag -Times 1 -Exactly -ParameterFilter {
                    $Volume -eq 'D:' -and $Operation -eq '/D'
                }
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Defragmentierung: D: \(HDD\)'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt ein ext4-Volume ohne Tool-Aufruf' {
            Mock Write-EventLog { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'E'; DriveType = 'Fixed'; FileSystem = 'ext4' } }
            Mock Get-DiskMediaType { 'SSD' }
            Mock defrag { 'Mock: defrag' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Optimize-Drive } | Should -Not -Throw
                Should -Invoke defrag -Times 0 -Exactly -ParameterFilter { $Volume -eq 'E:' }
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match "Dateisystem 'ext4'.*nicht unterstuetzt"
                $content | Should -Match '=== Defragmentierung erledigt nach'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt ein Volume mit unklarem Medientyp' {
            Mock Write-EventLog { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'F'; DriveType = 'Fixed'; FileSystem = 'NTFS' } }
            Mock Get-DiskMediaType { 'Unspecified' }
            Mock defrag { 'Mock: defrag' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Optimize-Drive } | Should -Not -Throw
                Should -Invoke defrag -Times 0 -Exactly -ParameterFilter { $Volume -eq 'F:' }
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'nicht eindeutig'
                $content | Should -Match '=== Defragmentierung erledigt nach'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Invoke-ExternalCommandWithTimeout fuehrt eine Anwendung aus und liefert den ExitCode' {
            Mock Write-EventLog { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                $result = Invoke-ExternalCommandWithTimeout -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-Command', 'exit 0') -TimeoutMinutes 1 -StepName 'Test'
                $result.Completed | Should -Be $true
                $result.TimedOut | Should -Be $false
                $result.ExitCode | Should -Be 0
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Invoke-ExternalCommandWithTimeout bricht einen haengenden Prozess nach dem Zeitlimit ab' {
            Mock Write-EventLog { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                $result = Invoke-ExternalCommandWithTimeout -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-Command', 'Start-Sleep -Seconds 20') -TimeoutMinutes 0.02 -GraceSeconds 1 -StepName 'Test'
                $result.TimedOut | Should -Be $true
                $result.Killed | Should -Be $true
                Should -Invoke Write-EventLog -ParameterFilter { $EventId -eq 2002 }
                Should -Invoke Write-EventLog -ParameterFilter { $EventId -eq 2003 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Invoke-ExternalCommandWithTimeout startet ohne Ausgabeumleitung in eigenem Fenster' {
            Mock Write-EventLog { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                $result = Invoke-ExternalCommandWithTimeout -FilePath 'cmd.exe' `
                    -ArgumentList @('/c', 'exit 3') -TimeoutMinutes 1 -StepName 'Test' -DirectOutput

                $result.Completed | Should -Be $true
                $result.TimedOut | Should -Be $false
                $result.ExitCode | Should -Be 3
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'Invoke-ExternalCommandWithTimeout uebergibt Pfade mit Leerzeichen als ein Argument' {
            Mock Write-EventLog { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $probeScript = Join-Path ([IO.Path]::GetTempPath()) ('wmprobe_' + [guid]::NewGuid().ToString('N') + '.ps1')
            $probeOutput = Join-Path ([IO.Path]::GetTempPath()) ('wmprobe_' + [guid]::NewGuid().ToString('N') + '.txt')
            $script:MaintenanceLogFile = $logFile

            # Der Kindprozess schreibt das erste Argument in eine Datei; so ist
            # sichtbar, ob der Pfad als ein Argument angekommen ist.
            Set-Content -LiteralPath $probeScript -Value 'param($Value) [IO.File]::WriteAllText($env:WMINT_ARG_PROBE, [string]$Value)' -Encoding Ascii
            $env:WMINT_ARG_PROBE = $probeOutput

            try {
                $spacedPath = 'C:\Program Files (x86)\SpybotSD2\cleaningInstructions.xml'
                $result = Invoke-ExternalCommandWithTimeout -FilePath 'powershell.exe' `
                    -ArgumentList @('-NoProfile', '-File', $probeScript, $spacedPath) -TimeoutMinutes 1 -StepName 'Test'

                $result.Completed | Should -Be $true
                $result.ExitCode | Should -Be 0
                (Get-Content -LiteralPath $probeOutput -Raw).Trim() | Should -Be $spacedPath
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $probeScript -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $probeOutput -Force -ErrorAction SilentlyContinue
                Remove-Item -Path Env:\WMINT_ARG_PROBE -ErrorAction SilentlyContinue
            }
        }

        It 'bricht ein Laufwerk bei Watchdog-Abbruch ab und faehrt mit dem naechsten fort' {
            Mock Write-EventLog { }
            Mock Start-Sleep { }
            Mock Get-Volume {
                @(
                    [pscustomobject]@{ DriveLetter = 'C'; DriveType = 'Fixed'; FileSystem = 'NTFS' },
                    [pscustomobject]@{ DriveLetter = 'D'; DriveType = 'Fixed'; FileSystem = 'NTFS' }
                )
            }
            Mock Get-DiskMediaType { 'SSD' }

            $script:WmDefragCalls = 0
            Mock Invoke-ExternalCommandWithTimeout {
                $script:WmDefragCalls++
                if ($script:WmDefragCalls -eq 1) {
                    return [pscustomobject]@{ Completed = $false; TimedOut = $true; Killed = $true; ExitCode = $null; ElapsedSeconds = 1 }
                }
                return [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = 0; ElapsedSeconds = 1 }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                $thrown = $null
                try { Optimize-Drive } catch { $thrown = $_.Exception.Message }
                $thrown | Should -Match 'abgebrochen'
                $script:WmDefragCalls | Should -Be 2
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'Retrim: C: \(SSD\) abgebrochen'
                $content | Should -Match '=== Defragmentierung abgebrochen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Variable -Name WmDefragCalls -Scope Script -ErrorAction SilentlyContinue
            }
        }

        It 'wiederholt ein Laufwerk, wenn der Laufwerkoptimierungsdienst nicht erreichbar ist' {
            Mock Write-EventLog { }
            Mock Start-Sleep { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'C'; DriveType = 'Fixed'; FileSystem = 'NTFS' } }
            Mock Get-DiskMediaType { 'SSD' }

            $script:WmDefragCalls = 0
            Mock Invoke-ExternalCommandWithTimeout {
                $script:WmDefragCalls++
                if ($script:WmDefragCalls -eq 1) {
                    # 0x89000010: Verbindung zum Laufwerkoptimierungsdienst unterbrochen.
                    return [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = -1996488688; ElapsedSeconds = 1 }
                }
                return [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = 0; ElapsedSeconds = 1 }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Optimize-Drive } | Should -Not -Throw

                $script:WmDefragCalls | Should -Be 2
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'Laufwerkoptimierungsdienst nicht erreichbar \(defrag Exit-Code 0x89000010\)'
                $content | Should -Not -Match 'Retrim: C: \(SSD\) uebersprungen'
                $content | Should -Match '=== Defragmentierung erledigt nach'
                Should -Invoke Write-EventLog -Times 0 -Exactly -Scope It -ParameterFilter { $EventId -eq 10505 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Variable -Name WmDefragCalls -Scope Script -ErrorAction SilentlyContinue
            }
        }

        It 'erhoeht das SSD-Zeitbudget fuer grosse Volumes' {
            Mock Write-EventLog { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'E'; DriveType = 'Fixed'; FileSystem = 'NTFS'; Size = 7.21TB } }
            Mock Get-DiskMediaType { 'SSD' }
            Mock Invoke-ExternalCommandWithTimeout { [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = 0; ElapsedSeconds = 1 } }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Optimize-Drive

                Should -Invoke Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -ParameterFilter {
                    $ArgumentList[0] -eq 'E:' -and $ArgumentList[1] -eq '/L' -and $TimeoutMinutes -eq 8
                }
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match 'Zeitbudget fuer Laufwerk E: auf 8 Minuten erhoeht'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'uebergibt HDD-Laufwerken ein Watchdog-Budget von 15 Minuten' {
            Mock Write-EventLog { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'G'; DriveType = 'Fixed'; FileSystem = 'NTFS' } }
            Mock Get-DiskMediaType { 'HDD' }
            Mock Invoke-ExternalCommandWithTimeout { [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = 0; ElapsedSeconds = 1 } }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Optimize-Drive
                Should -Invoke Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -ParameterFilter {
                    $ArgumentList[0] -eq 'G:' -and $ArgumentList[1] -eq '/D' -and $TimeoutMinutes -eq 15
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'uebergibt SSD-Laufwerken ein Watchdog-Budget von 4 Minuten' {
            Mock Write-EventLog { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'H'; DriveType = 'Fixed'; FileSystem = 'NTFS' } }
            Mock Get-DiskMediaType { 'SSD' }
            Mock Invoke-ExternalCommandWithTimeout { [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = 0; ElapsedSeconds = 1 } }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Optimize-Drive
                Should -Invoke Invoke-ExternalCommandWithTimeout -Times 1 -Exactly -ParameterFilter {
                    $ArgumentList[0] -eq 'H:' -and $ArgumentList[1] -eq '/L' -and $TimeoutMinutes -eq 4
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'protokolliert ein Laufwerk mit defrag-Fehler als uebersprungen und warnt' {
            Mock Write-EventLog { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'E'; DriveType = 'Fixed'; FileSystem = 'NTFS' } }
            Mock Get-DiskMediaType { 'SSD' }
            # 0x80070057: allgemeiner defrag-Fehler, kein belegtes Volume.
            Mock Invoke-ExternalCommandWithTimeout { [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = -2147024809; ElapsedSeconds = 1 } }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Optimize-Drive } | Should -Not -Throw

                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'Retrim: E: \(SSD\) uebersprungen'
                $content | Should -Match 'defrag meldet Exit-Code 0x80070057'
                $content | Should -Match 'nicht bearbeitet \(defrag-Fehler\)'
                $content | Should -Match '=== Defragmentierung erledigt nach'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                    $EventId -eq 10502
                }
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                    $EventId -eq 10505 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wiederholt ein belegtes Laufwerk nach der Wartezeit einmal' {
            Mock Write-EventLog { }
            Mock Start-Sleep { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'C'; DriveType = 'Fixed'; FileSystem = 'NTFS' } }
            Mock Get-DiskMediaType { 'SSD' }

            $script:WmDefragCalls = 0
            Mock Invoke-ExternalCommandWithTimeout {
                $script:WmDefragCalls++
                if ($script:WmDefragCalls -eq 1) {
                    # 0x89000000: Volume ist belegt.
                    return [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = -1996488704; ElapsedSeconds = 1 }
                }
                return [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = 0; ElapsedSeconds = 1 }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Optimize-Drive } | Should -Not -Throw

                $script:WmDefragCalls | Should -Be 2
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'Laufwerk ist belegt \(defrag Exit-Code 0x89000000\)'
                $content | Should -Not -Match 'Retrim: C: \(SSD\) uebersprungen'
                $content | Should -Match '=== Defragmentierung erledigt nach'
                Should -Invoke Write-EventLog -Times 0 -Exactly -Scope It -ParameterFilter { $EventId -eq 10502 }
                Should -Invoke Write-EventLog -Times 0 -Exactly -Scope It -ParameterFilter { $EventId -eq 10505 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Variable -Name WmDefragCalls -Scope Script -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt ein belegtes Laufwerk, wenn auch der zweite Versuch scheitert' {
            Mock Write-EventLog { }
            Mock Start-Sleep { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'E'; DriveType = 'Fixed'; FileSystem = 'NTFS' } }
            Mock Get-DiskMediaType { 'SSD' }

            $script:WmDefragCalls = 0
            Mock Invoke-ExternalCommandWithTimeout {
                $script:WmDefragCalls++
                return [pscustomobject]@{ Completed = $true; TimedOut = $false; Killed = $false; ExitCode = -1996488704; ElapsedSeconds = 1 }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Optimize-Drive } | Should -Not -Throw

                $script:WmDefragCalls | Should -Be 2
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should -Match 'Laufwerk ist belegt \(defrag Exit-Code 0x89000000\)'
                $content | Should -Match 'Retrim: E: \(SSD\) uebersprungen'
                $content | Should -Match 'defrag meldet Exit-Code 0x89000000'
                $content | Should -Match '=== Defragmentierung erledigt nach'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 10502 }
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 10505 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Variable -Name WmDefragCalls -Scope Script -ErrorAction SilentlyContinue
            }
        }
    }
}

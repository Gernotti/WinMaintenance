# Pester-Tests fuer Clear-DevCache (Cache-Bereinigung im Benutzerkontext).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Die Definitionen werden gemockt; ausgefuehrt werden nur harmlose
# cmd.exe-Aufrufe (echo/exit), damit kein echter Cache geleert wird.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Clear-DevCache (Cache-Bereinigung)' {

    InModuleScope WinMaintenance {

        It 'bereinigt alle definierten Caches und protokolliert das Ergebnis' {
            Mock Write-EventLog { }
            Mock Get-DevCacheDefinition {
                @(
                    [pscustomobject]@{ Name = 'pip'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-pip-cache'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'NuGet'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-nuget-cache'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_devcache_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-DevCache

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Entwickler-Caches leeren'
                $log | Should -Match 'Mock-pip-cache'
                $log | Should -Match 'Mock-nuget-cache'
                $log | Should -Match 'Caches: 2 bereinigt, 0 uebersprungen, 0 fehlgeschlagen'
                Should -Invoke Write-EventLog -Times 0 -Exactly -ParameterFilter {
                    $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -or
                    $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'versucht bei einem Fehler die uebrigen Caches weiter und schlaegt am Ende fehl' {
            Mock Write-EventLog { }
            Mock Get-DevCacheDefinition {
                @(
                    [pscustomobject]@{ Name = 'kaputt'; Command = 'cmd.exe'; Arguments = @('/c', 'exit 3'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'pip'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-pip-cache'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_devcache_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                $thrown = $null
                try { Clear-DevCache } catch { $thrown = $_.Exception.Message }
                $thrown | Should -Match 'fehlgeschlagen'

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'kaputt fehlgeschlagen \(Exit-Code 3\)'
                $log | Should -Match 'Mock-pip-cache'
                $log | Should -Match 'Caches: 1 bereinigt, 0 uebersprungen, 1 fehlgeschlagen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11506 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -and
                    $Message -like '*Cache-Bereinigung fuer folgende Eintraege fehlgeschlagen*'
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt fehlende Werkzeuge und warnt mit EventID 11505, wenn keines vorhanden ist' {
            Mock Write-EventLog { }
            Mock Get-DevCacheDefinition {
                @(
                    [pscustomobject]@{ Name = 'pip'; Command = 'wmint-gibt-es-nicht'; Arguments = @(); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_devcache_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Clear-DevCache -WarningAction SilentlyContinue } | Should -Not -Throw

                (Get-Content -LiteralPath $logFile -Raw) | Should -Match "pip: uebersprungen \(Befehl 'wmint-gibt-es-nicht' nicht gefunden\)"
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11505 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fuehrt mit -Name nur die gewaehlten Eintraege aus' {
            Mock Write-EventLog { }
            Mock Get-DevCacheDefinition {
                @(
                    [pscustomobject]@{ Name = 'pip'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-pip-cache'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'NuGet'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-nuget-cache'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_devcache_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-DevCache -Name 'pip'

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Mock-pip-cache'
                $log | Should -Not -Match 'Mock-nuget-cache'
                $log | Should -Match 'Caches: 1 bereinigt, 0 uebersprungen, 0 fehlgeschlagen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'protokolliert Fehlerausgaben von Werkzeugen ohne PowerShell-Stacktrace' {
            Mock Write-EventLog { }
            Mock Get-DevCacheDefinition {
                @(
                    [pscustomobject]@{ Name = 'pip'; Command = 'cmd.exe'; Arguments = @('/c', 'echo pip-Warnung 1>&2'); Description = 'Test' }
                )
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_devcache_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                # PowerShell 7 fuehrt die stderr-Zeile als nicht abbrechenden
                # Fehlerdatensatz; Windows PowerShell 5.1 bricht hier ab und
                # wertet den Cache als fehlgeschlagen. Geprueft wird in beiden
                # Faellen nur, dass der Text ohne PowerShell-Stacktrace im Log
                # steht.
                $thrown = $null
                try { Clear-DevCache } catch { $thrown = $_.Exception.Message }
                if ($null -ne $thrown) { $thrown | Should -Match 'pip-Warnung' }

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'pip-Warnung'
                $log | Should -Not -Match 'NativeCommandError'
                $thrown | Should -BeNullOrEmpty
                $log | Should -Match 'Caches: 1 bereinigt, 0 uebersprungen, 0 fehlgeschlagen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wirft bei einem unbekannten -Name' {
            Mock Write-EventLog { }
            Mock Get-DevCacheDefinition {
                @(
                    [pscustomobject]@{ Name = 'pip'; Command = 'cmd.exe'; Arguments = @('/c', 'echo Mock-pip-cache'); Description = 'Test' }
                )
            }
            $script:MaintenanceForceCurrentContext = $false

            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_devcache_' + [guid]::NewGuid().ToString('N') + '.log')

            $thrown = $null

            try { Clear-DevCache -Name 'gibt-es-nicht' } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Match 'Unbekannte\ Cache-Namen'
        }

        It 'fuehrt den gefundenen Kandidaten aus, wenn der Hauptbefehl fehlt' {
            Mock Write-EventLog { }
            Mock Get-DevCacheDefinition {
                @([pscustomobject]@{
                        Name = 'pip'
                        Command = 'wmint-gibt-es-nicht'
                        CommandCandidates = @('cmd.exe')
                        Arguments = @('/c', 'echo Kandidat-ausgefuehrt')
                        Description = 'Test'
                    })
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_devcache_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-DevCache

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Kandidat-ausgefuehrt'
                $log | Should -Match 'Caches: 1 bereinigt, 0 uebersprungen, 0 fehlgeschlagen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'de-eleviert den Ablauf, wenn der Prozess erhoeht ist' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            Mock Invoke-UnelevatedScript { 0 }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_devcache_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-DevCache

                Should -Invoke Invoke-UnelevatedScript -Times 1 -Exactly -ParameterFilter {
                    $ScriptPath -like '*.ps1'
                }
                (Test-Path -LiteralPath $logFile) | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'leert den pip-Cache direkt, wenn python fehlt, aber das Cache-Verzeichnis existiert' {
            Mock Write-EventLog { }
            $cacheDirectory = Join-Path ([IO.Path]::GetTempPath()) ('wmint_devcache_pip_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $cacheDirectory -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $cacheDirectory 'paket.whl') -Value 'x' -Encoding Ascii
            $script:devCacheFallbackPath = $cacheDirectory
            Mock Get-DevCacheDefinition {
                @([pscustomobject]@{
                        Name = 'pip'
                        Command = 'wmint-gibt-es-nicht'
                        Arguments = @('-m', 'pip', 'cache', 'purge')
                        CachePath = $script:devCacheFallbackPath
                        Description = 'Test'
                    })
            }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_devcache_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Clear-DevCache

                (Test-Path -LiteralPath $cacheDirectory) | Should -Be $false
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Cache-Verzeichnis direkt geleert'
                $log | Should -Match 'Caches: 1 bereinigt, 0 uebersprungen, 0 fehlgeschlagen'
            }
            finally {
                Remove-Item -LiteralPath $cacheDirectory -Recurse -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt NuGet ohne installiertes .NET-SDK' {
            Mock Write-EventLog { }
            Mock Get-DevCacheDefinition {
                @([pscustomobject]@{
                        Name = 'NuGet'
                        Command = 'cmd.exe'
                        Arguments = @('/c', 'echo Mock-nuget-cache')
                        RequiresDotNetSdk = $true
                        Description = 'Test'
                    })
            }
            Mock Test-DevCachePrerequisite { $false }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_devcache_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Clear-DevCache -WarningAction SilentlyContinue } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'NuGet: uebersprungen \(\.NET-SDK nicht gefunden\)'
                $log | Should -Match 'Caches: 0 bereinigt, 1 uebersprungen, 0 fehlgeschlagen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 11505 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

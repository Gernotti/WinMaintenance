# Pester-Tests fuer Update-MikTexPackage.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Geprueft wird:
# - fehlendes MiKTeX: Schritt wird ohne Fehler uebersprungen (EventID 10605)
# - erfolgreicher Ablauf: drei Befehle, Bewertungszeile, EventID 10601
# - fehlgeschlagener Befehl: Schritt schlaegt fehl (EventID 10606)
# - Netzwerk-Timeout: Warnung statt Schrittfehler (EventID 10605)
# - -WhatIf: keine Befehle, Abschluss als abgebrochen
# - Shared-Setup wird erhoeht, Benutzer-Setup de-eleviert ausgefuehrt

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Update-MikTexPackage' {

    InModuleScope WinMaintenance {

        # Test-Stub fuer das externe Kommando. Der Mock steuert den Exit-Code.
        BeforeAll {
            function miktex {
                param(
                    [Parameter(ValueFromRemainingArguments = $true)]
                    [string[]]$Arguments
                )
                Write-Output ("Mock miktex: " + ($Arguments -join ' '))
            }
        }

        BeforeEach {
            # Bestehende Tests pruefen ausschliesslich die MiKTeX-Befehle;
            # LyX wird separat in WinMaintenance.LyX.Tests.ps1 geprueft.
            Mock Get-LyXInstallation { $null }
        }

        It 'ueberspringt den Schritt ohne Fehler, wenn MiKTeX nicht gefunden wird' {
            Mock Write-EventLog { }
            Mock Get-MikTexCommand { $null }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-MikTexPackage -LogPath $logFile } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'MiKTeX \(miktex\) nicht gefunden'
                $log | Should -Match 'MiKTeX/LaTeX Update uebersprungen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 10605 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erkennt eine Benutzerinstallation am Pfad, wenn initexmf fehlt' {
            $directory = Join-Path $env:LOCALAPPDATA ('wmint_miktex_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $directory -Force | Out-Null
            $mikTexPath = Join-Path $directory 'miktex.exe'
            Set-Content -LiteralPath $mikTexPath -Value 'dummy' -Encoding Ascii

            try {
                Test-MikTexSharedSetup -MikTexCommand $mikTexPath | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $directory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erkennt ein Shared-Setup am Program-Files-Pfad ohne initexmf-Aufruf' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_miktex_shared_' + [guid]::NewGuid().ToString('N'))
            $bin = Join-Path $root 'MiKTeX\miktex\bin\x64'
            New-Item -ItemType Directory -Path $bin -Force | Out-Null
            $mikTexPath = Join-Path $bin 'miktex.exe'
            Set-Content -LiteralPath $mikTexPath -Value 'dummy' -Encoding Ascii
            $oldProgramFiles = $env:ProgramFiles
            $oldLocalAppData = $env:LOCALAPPDATA
            try {
                $env:ProgramFiles = $root
                # Der Testpfad liegt unter %TEMP% und damit unter dem echten
                # LOCALAPPDATA; fuer die Pfadpruefung einen unabhaengigen
                # Benutzerordner setzen.
                $env:LOCALAPPDATA = Join-Path $root 'user-local'
                Test-MikTexSharedSetup -MikTexCommand $mikTexPath | Should -Be $true
            }
            finally {
                $env:ProgramFiles = $oldProgramFiles
                $env:LOCALAPPDATA = $oldLocalAppData
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erzeugt fuer ein Shared-Setup im nicht erhoehten Lauf ein erhoehtes Kindskript' {
            Mock Write-EventLog { }
            Mock Get-MikTexCommand { 'miktex' }
            Mock Test-MikTexSharedSetup { $true }
            Mock Test-IsElevated { $false }
            Mock Get-CurrentPowerShellExecutable { [pscustomobject]@{ Path = 'powershell.exe' } }
            $script:miktexChildText = ''
            Mock Invoke-ElevatedCommand {
                $script:miktexChildText = [IO.File]::ReadAllText($ArgumentList[-1])
                0
            }
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-MikTexPackage -LogPath $logFile

                $script:miktexChildText | Should -Match 'Import-Module'
                $script:miktexChildText | Should -Match 'Update-MikTexPackage'
                $script:miktexChildText | Should -Match '-SkipElevation'
                $script:miktexChildText | Should -Not -Match '--admin'

                $parseErrors = $null
                [void][System.Management.Automation.Language.Parser]::ParseInput($script:miktexChildText, [ref]$null, [ref]$parseErrors)
                $parseErrors.Count | Should -Be 0

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Shared-Setup erkannt - Ablauf wird erhoeht ausgefuehrt'
                Should -Invoke Invoke-ElevatedCommand -Times 1 -Exactly -Scope It
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fuehrt ein Benutzer-Setup im erhoehten Lauf de-eleviert aus' {
            Mock Write-EventLog { }
            Mock Get-MikTexCommand { 'miktex' }
            Mock Test-MikTexSharedSetup { $false }
            Mock Test-IsElevated { $true }
            $script:miktexChildText = ''
            Mock Invoke-UnelevatedScript {
                $script:miktexChildText = [IO.File]::ReadAllText($ScriptPath)
                0
            }
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-MikTexPackage -LogPath $logFile

                Should -Invoke Invoke-UnelevatedScript -Times 1 -Exactly -Scope It -ParameterFilter {
                    $ScriptPath -like '*.ps1'
                }
                $script:miktexChildText | Should -Match 'Update-MikTexPackage'
                $script:miktexChildText | Should -Match '-SkipElevation'

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Benutzer-Setup erkannt - Ablauf wird im Benutzerkontext ohne Adminrechte ausgefuehrt'
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'aktualisiert Paketdatenbank, Pakete und fndb erfolgreich' {
            Mock Write-EventLog { }
            Mock Get-MikTexCommand { 'miktex' }
            Mock Test-MikTexSharedSetup { $true }
            Mock Test-IsElevated { $true }
            Mock miktex {
                $global:LASTEXITCODE = 0
                'Mock miktex'
            }
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-MikTexPackage -LogPath $logFile

                Should -Invoke miktex -Times 3 -Exactly -Scope It
                Should -Invoke miktex -Times 1 -Exactly -Scope It -ParameterFilter { $Arguments -contains 'update-package-database' }
                Should -Invoke miktex -Times 1 -Exactly -Scope It -ParameterFilter { $Arguments -contains 'update' }
                Should -Invoke miktex -Times 1 -Exactly -Scope It -ParameterFilter { $Arguments -contains 'refresh' }
                Should -Invoke miktex -Times 3 -Exactly -Scope It -ParameterFilter { $Arguments -contains '--admin' }

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'MiKTeX/LaTeX: 3 von 3 Befehlen erfolgreich, 0 fehlgeschlagen'
                $log | Should -Match 'Shared-Setup erkannt.*--admin'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 10601 }
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'verwendet bei einer Benutzerinstallation kein --admin' {
            Mock Write-EventLog { }
            Mock Get-MikTexCommand { 'miktex' }
            Mock Test-MikTexSharedSetup { $false }
            Mock Test-IsElevated { $true }
            Mock miktex {
                $global:LASTEXITCODE = 0
                'Mock miktex'
            }
            $previousForce = $script:MaintenanceForceCurrentContext
            # Direkten Ablauf erzwingen, damit der Test die Befehlszeile prueft
            # und nicht den de-elevierten Kindprozess.
            $script:MaintenanceForceCurrentContext = $true

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-MikTexPackage -LogPath $logFile

                Should -Invoke miktex -Times 3 -Exactly -Scope It -ParameterFilter { $Arguments -notcontains '--admin' }
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Benutzer-Setup erkannt.*ohne --admin'
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet einen Fehler, wenn ein Befehl fehlschlaegt' {
            Mock Write-EventLog { }
            Mock Get-MikTexCommand { 'miktex' }
            Mock Test-MikTexSharedSetup { $true }
            Mock Test-IsElevated { $true }
            Mock miktex {
                if ($Arguments -contains 'update') {
                    $global:LASTEXITCODE = 1
                }
                else {
                    $global:LASTEXITCODE = 0
                }
                'Mock miktex'
            }
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                $thrown = $null
                try { Update-MikTexPackage -LogPath $logFile } catch { $thrown = $_.Exception.Message }
                $thrown | Should -Match 'fehlgeschlagen'

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'MiKTeX/LaTeX: 2 von 3 Befehlen erfolgreich, 1 fehlgeschlagen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 10606 }
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wertet einen Netzwerk-Timeout des Paket-Updates als Warnung' {
            Mock Write-EventLog { }
            Mock Get-MikTexCommand { 'miktex' }
            Mock Test-MikTexSharedSetup { $true }
            Mock Test-IsElevated { $true }
            Mock miktex {
                if ($Arguments -contains 'update') {
                    $global:LASTEXITCODE = 1
                    'Sorry, but: Timeout was reached'
                }
                else {
                    $global:LASTEXITCODE = 0
                    'OK'
                }
            }
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-MikTexPackage -LogPath $logFile -WarningAction SilentlyContinue } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Netzwerk-Timeout, als Warnung gewertet'
                $log | Should -Match '1 Netzwerkwarnungen'
                $log | Should -Not -Match 'MiKTeX/LaTeX Update gescheitert'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                    $EventId -eq 10605 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt FNDB bei laufenden MiKTeX-Prozessen als Warnung statt zu scheitern' {
            Mock Write-EventLog { }
            Mock Get-LyXInstallation { $null }
            Mock Get-MikTexCommand { 'miktex' }
            Mock Test-MikTexSharedSetup { $true }
            Mock Test-IsElevated { $true }
            Mock Get-MikTexRunningProcess {
                @([pscustomobject]@{ Name = 'xelatex.exe'; Id = 4711 }, [pscustomobject]@{ Name = 'miktex-dvipdfmx.exe'; Id = 4712 })
            }
            $script:miktexArguments = @()
            Mock miktex {
                param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)
                $script:miktexArguments += ($Arguments -join ' ')
                $global:LASTEXITCODE = 0
                'Mock miktex'
            }
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false
            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-MikTexPackage -LogPath $logFile -WarningAction SilentlyContinue } | Should -Not -Throw

                Should -Invoke miktex -Times 2 -Exactly -Scope It
                @($script:miktexArguments | Where-Object { $_ -match 'fndb' }).Count | Should -Be 0
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'FNDB-Aktualisierung uebersprungen, da folgende MiKTeX-Prozesse laufen: xelatex\.exe, miktex-dvipdfmx\.exe\.'
                $log | Should -Match 'MiKTeX/LaTeX: 2 von 3 Befehlen erfolgreich, 0 fehlgeschlagen, 1 uebersprungen'
                $log | Should -Not -Match 'MiKTeX/LaTeX Update gescheitert'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                    $EventId -eq 10605 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning -and $Message -like '*FNDB-Aktualisierung uebersprungen*'
                }
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fuehrt bei -WhatIf keine Befehle aus' {
            Mock Write-EventLog { }
            Mock Get-MikTexCommand { 'miktex' }
            Mock Test-MikTexSharedSetup { $true }
            Mock Test-IsElevated { $true }
            Mock miktex { 'Mock miktex' }
            $previousForce = $script:MaintenanceForceCurrentContext
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-MikTexPackage -LogPath $logFile -WhatIf

                Should -Invoke miktex -Times 0 -Exactly -Scope It

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'MiKTeX/LaTeX Update abgebrochen'
            }
            finally {
                $script:MaintenanceForceCurrentContext = $previousForce
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

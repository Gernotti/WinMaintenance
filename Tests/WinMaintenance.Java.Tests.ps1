# Pester-Tests fuer Update-JavaRuntime (Oracle JRE 8).
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Geprueft wird:
# - Registrierungserkennung (x64/x86) und Baseline-Parsing
# - JAVA_HOME-Planung (nur bei exakt passendem alten Pfad)
# - fehlende JRE-8-Installation bzw. fehlendes winget: Skip (EventID 11005)
# - bereits aktuelle Installation: kein winget-Aufruf
# - laufende Java-Prozesse: Skip im Standardlauf, Beenden mit -StopJavaProcesses
# - getrennte Aktualisierung x64/x86, Bewertungszeile, EventID 11001
# - winget-Exit-Code -1978335189 (kein Update) ist kein Fehler
# - Fehler: EventID 11006
# - -WhatIf fuehrt keine Aenderungen aus
#
# Hinweis: Die Hilfsfunktions-Tests stehen bewusst in einem eigenen Describe
# vor den Update-Tests, damit keine Mocks aus den Update-Tests die direkten
# Aufrufe von Get-JavaUpdateBaseline/Update-JavaHome ueberdecken.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Java-Hilfsfunktionen' {

    InModuleScope WinMaintenance {

        It 'erkennt x64- und x86-Installationen aus der Registrierung' {
            Mock Test-Path { $true }
            Mock Get-ChildItem {
                param($Path)
                if ($Path -like '*WOW6432Node*') {
                    [pscustomobject]@{ PSChildName = '1.8' }
                    [pscustomobject]@{ PSChildName = '1.8.0_511' }
                }
                else {
                    [pscustomobject]@{ PSChildName = '1.8' }
                    [pscustomobject]@{ PSChildName = '1.8.0_511' }
                }
            }
            Mock Get-ItemProperty {
                param($Path)
                if ($Path -like '*WOW6432Node*') {
                    [pscustomobject]@{ JavaHome = 'C:\Program Files (x86)\Java\jre1.8.0_511' }
                }
                else {
                    [pscustomobject]@{ JavaHome = 'C:\Program Files\Java\jre1.8.0_511' }
                }
            }

            $installations = @(Get-JavaInstallation)
            $installations.Count | Should -Be 2

            $x64 = $installations | Where-Object { $_.Architecture -eq 'x64' }
            $x86 = $installations | Where-Object { $_.Architecture -eq 'x86' }
            $x64.Version | Should -Be '1.8.0_511'
            $x64.Build | Should -Be 511
            $x64.JavaHome | Should -Match 'Program Files\\Java'
            $x86.JavaHome | Should -Match 'Program Files \(x86\)\\Java'
        }

        It 'liest die 1.8-Baseline aus der Oracle-Datei' {
            Mock Invoke-RestMethod {
                "27.0.1.0.3`n26.0.99`n1.8.0_511`n1.7.0_521"
            }

            $baseline = Get-JavaUpdateBaseline
            $baseline.Version | Should -Be '1.8.0_511'
            $baseline.Build | Should -Be 511
        }

        It 'liefert keine Baseline, wenn der Abruf fehlschlaegt' {
            Mock Invoke-RestMethod { throw 'Netzwerkfehler' }

            $baseline = Get-JavaUpdateBaseline
            $baseline | Should -Be $null
        }

        It 'plant JAVA_HOME nur bei exakt passendem alten Pfad' {
            $result = Update-JavaHome `
                -OldJavaHome 'C:\Program Files\Java\jre1.8.0_511' `
                -NewJavaHome 'C:\Program Files\Java\jre1.8.0_521' `
                -MachineValue 'C:\Program Files\Java\jre1.8.0_511\' `
                -UserValue 'C:\Program Files\Eclipse Adoptium\jdk-25.0.5.8-hotspot' `
                -WhatIf

            $result.Scope | Should -Be 'Machine'
            $result.Planned | Should -Be $true
            $result.Changed | Should -Be $false
        }

        It 'laesst JAVA_HOME unveraendert, wenn es auf ein anderes JDK zeigt' {
            $result = Update-JavaHome `
                -OldJavaHome 'C:\Program Files\Java\jre1.8.0_511' `
                -NewJavaHome 'C:\Program Files\Java\jre1.8.0_521' `
                -MachineValue '' `
                -UserValue 'C:\Program Files\Eclipse Adoptium\jdk-25.0.5.8-hotspot' `
                -WhatIf

            $result.Scope | Should -Be $null
            $result.Planned | Should -Be $false
            $result.Changed | Should -Be $false
        }
    }
}

Describe 'Update-JavaRuntime' {

    InModuleScope WinMaintenance {

        # Test-Stub fuer das externe Kommando. Der Mock steuert den Exit-Code.
        BeforeAll {
            function winget {
                param(
                    [Parameter(ValueFromRemainingArguments = $true)]
                    [string[]]$Arguments
                )
                Write-Output ("Mock winget: " + ($Arguments -join ' '))
            }

            function New-TestJavaInstallation {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
                    Justification = 'Testdaten-Factory; veraendert keinen Systemzustand.')]
                param(
                    [string]$Architecture = 'x64',
                    [int]$Build = 511,
                    [string]$JavaHome = 'C:\Program Files\Java\jre1.8.0_511'
                )
                [pscustomobject]@{
                    Architecture = $Architecture
                    Version = "1.8.0_$Build"
                    Build = $Build
                    JavaHome = $JavaHome
                    RegistryPath = "HKLM:\SOFTWARE\JavaSoft\Java Runtime Environment\1.8.0_$Build"
                }
            }
        }

        It 'ueberspringt den Schritt ohne Oracle-JRE-8-Installation' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-JavaInstallation { @() }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-JavaRuntime -SkipElevation -LogPath $logFile } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Keine Oracle-JRE-8-Installation gefunden'
                $log | Should -Match 'Java: 0 aktualisiert, 0 uebersprungen, 0 fehlgeschlagen\.'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11005 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt den Schritt ohne winget' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { $null }
            Mock Get-JavaInstallation { New-TestJavaInstallation }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-JavaRuntime -SkipElevation -LogPath $logFile } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'winget nicht gefunden'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11005 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ruft winget nicht auf, wenn die Installation bereits aktuell ist' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-JavaInstallation { New-TestJavaInstallation -Build 511 }
            Mock Get-JavaUpdateBaseline { [pscustomobject]@{ Version = '1.8.0_511'; Build = 511; Source = 'Test' } }
            Mock Get-JavaProcess { @() }
            Mock winget { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-JavaRuntime -SkipElevation -LogPath $logFile

                Should -Invoke winget -Times 0 -Exactly -Scope It
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Java: 0 aktualisiert, 1 uebersprungen \(bereits aktuell\), 0 ohne Update, 0 wiederhergestellt, 0 fehlgeschlagen\.'
                $log | Should -Match 'bereits aktuell'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11004 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt das Update bei laufenden Java-Prozessen' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-JavaInstallation { New-TestJavaInstallation -Build 511 }
            Mock Get-JavaUpdateBaseline { [pscustomobject]@{ Version = '1.8.0_521'; Build = 521; Source = 'Test' } }
            Mock Get-JavaProcess {
                $process = [pscustomobject]@{
                    Id = 4711
                    Name = 'javaw.exe'
                    ExecutablePath = 'C:\Program Files\Java\jre1.8.0_511\bin\javaw.exe'
                    CommandLine = 'javaw.exe -jar JDownloader.jar'
                }
                return @($process)
            }
            Mock winget { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-JavaRuntime -SkipElevation -LogPath $logFile

                Should -Invoke winget -Times 0 -Exactly -Scope It
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Laufende Java-Prozesse'
                $log | Should -Match 'JDownloader'
                $log | Should -Match 'Java: 0 aktualisiert, 1 uebersprungen \(laufende Java-Prozesse\), 0 fehlgeschlagen\.'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11005 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'beendet Java-Prozesse mit -StopJavaProcesses und aktualisiert' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-JavaInstallation { New-TestJavaInstallation -Build 511 }
            Mock Get-JavaUpdateBaseline { [pscustomobject]@{ Version = '1.8.0_521'; Build = 521; Source = 'Test' } }
            Mock Get-JavaProcess {
                $process = [pscustomobject]@{
                    Id = 4711
                    Name = 'javaw.exe'
                    ExecutablePath = 'C:\Program Files\Java\jre1.8.0_511\bin\javaw.exe'
                    CommandLine = 'javaw.exe -jar JDownloader.jar'
                }
                return @($process)
            }
            Mock Stop-Process { }
            Mock Update-JavaHome {
                [pscustomobject]@{ Changed = $false; Planned = $false; Scope = $null; OldValue = $null; NewValue = $null }
            }
            Mock winget {
                $global:LASTEXITCODE = 0
                'Mock winget upgrade'
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-JavaRuntime -SkipElevation -StopJavaProcesses -LogPath $logFile

                Should -Invoke Stop-Process -Times 1 -Exactly -Scope It -ParameterFilter { $Id -eq 4711 -and $Force }
                Should -Invoke winget -Times 1 -Exactly -Scope It -ParameterFilter { $Arguments -contains '--architecture' -and $Arguments -contains 'x64' }
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Java: 1 aktualisiert, 0 uebersprungen \(bereits aktuell\), 0 ohne Update, 0 wiederhergestellt, 0 fehlgeschlagen\.'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'aktualisiert x64 und ueberspringt die bereits aktuelle x86-Installation' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-JavaInstallation {
                @(
                    (New-TestJavaInstallation -Architecture 'x64' -Build 511 -JavaHome 'C:\Program Files\Java\jre1.8.0_511'),
                    (New-TestJavaInstallation -Architecture 'x86' -Build 521 -JavaHome 'C:\Program Files (x86)\Java\jre1.8.0_521')
                )
            }
            Mock Get-JavaUpdateBaseline { [pscustomobject]@{ Version = '1.8.0_521'; Build = 521; Source = 'Test' } }
            Mock Get-JavaProcess { @() }
            Mock Update-JavaHome {
                [pscustomobject]@{ Changed = $false; Planned = $false; Scope = $null; OldValue = $null; NewValue = $null }
            }
            Mock winget {
                $global:LASTEXITCODE = 0
                'Mock winget upgrade'
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-JavaRuntime -SkipElevation -LogPath $logFile

                Should -Invoke winget -Times 1 -Exactly -Scope It
                Should -Invoke winget -Times 1 -Exactly -Scope It -ParameterFilter { $Arguments -contains '--architecture' -and $Arguments -contains 'x64' }
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Java: 1 aktualisiert, 1 uebersprungen \(bereits aktuell\), 0 ohne Update, 0 wiederhergestellt, 0 fehlgeschlagen\.'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11001 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet ohne Update bei neuer Baseline als offenen Punkt statt bereits aktuell' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-JavaInstallation { New-TestJavaInstallation -Build 511 }
            Mock Get-JavaUpdateBaseline { [pscustomobject]@{ Version = '1.8.0_521'; Build = 521; Source = 'Test' } }
            Mock Get-JavaProcess { @() }
            Mock winget {
                $global:LASTEXITCODE = -1978335189
                'Kein Update verfuegbar'
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-JavaRuntime -SkipElevation -LogPath $logFile } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'kein Update verfuegbar'
                $log | Should -Match 'Oracle-Baseline 1.8.0_521 neuer'
                $log | Should -Match 'Java: 0 aktualisiert, 0 uebersprungen \(bereits aktuell\), 1 ohne Update, 0 wiederhergestellt, 0 fehlgeschlagen\.'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11005 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'stellt eine Architektur wieder her, die das Update entfernt hat' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }

            # 1. Aufruf: beide Architekturen mit 511 (Ausgangslage).
            # 2. Aufruf nach den Upgrades: x86 ist durch den Oracle-Installer
            #    verschwunden (Live-Fall 18.11.2026).
            # 3. Aufruf nach der Wiederherstellung: x86 ist wieder da.
            $script:javaStateCall = 0
            Mock Get-JavaInstallation {
                $script:javaStateCall++
                switch ($script:javaStateCall) {
                    1 {
                        @(
                            (New-TestJavaInstallation -Architecture 'x64' -Build 511 -JavaHome 'C:\Program Files\Java\jre1.8.0_511'),
                            (New-TestJavaInstallation -Architecture 'x86' -Build 511 -JavaHome 'C:\Program Files (x86)\Java\jre1.8.0_511')
                        )
                    }
                    2 {
                        @(
                            (New-TestJavaInstallation -Architecture 'x64' -Build 521 -JavaHome 'C:\Program Files\Java\jre1.8.0_521')
                        )
                    }
                    default {
                        @(
                            (New-TestJavaInstallation -Architecture 'x64' -Build 521 -JavaHome 'C:\Program Files\Java\jre1.8.0_521'),
                            (New-TestJavaInstallation -Architecture 'x86' -Build 521 -JavaHome 'C:\Program Files (x86)\Java\jre1.8.0_521')
                        )
                    }
                }
            }
            Mock Get-JavaUpdateBaseline { [pscustomobject]@{ Version = '1.8.0_521'; Build = 521; Source = 'Test' } }
            Mock Get-JavaProcess { @() }
            Mock Update-JavaHome {
                [pscustomobject]@{ Changed = $false; Planned = $false; Scope = $null; OldValue = $null; NewValue = $null }
            }
            Mock winget {
                if ($Arguments[0] -eq 'install') {
                    $global:LASTEXITCODE = 0
                    'Mock winget install'
                }
                elseif ($Arguments -contains 'x86') {
                    # Nach dem x64-Update ist kein x86-Paket mehr installiert.
                    $global:LASTEXITCODE = -1978335189
                    'Kein Update verfuegbar'
                }
                else {
                    $global:LASTEXITCODE = 0
                    'Mock winget upgrade'
                }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-JavaRuntime -SkipElevation -LogPath $logFile

                Should -Invoke winget -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Arguments[0] -eq 'install' -and $Arguments -contains '--architecture' -and $Arguments -contains 'x86' -and $Arguments -contains '--force'
                }
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Installation nach dem Update nicht mehr vorhanden'
                $log | Should -Match 'Java x86: wiederhergestellt \(Version 1\.8\.0_521\)'
                $log | Should -Match 'Java: 1 aktualisiert, 0 uebersprungen \(bereits aktuell\), 0 ohne Update, 1 wiederhergestellt, 0 fehlgeschlagen\.'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11001 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'scheitert, wenn eine entfernte Architektur nicht wiederhergestellt werden kann' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }

            $script:javaStateCall = 0
            Mock Get-JavaInstallation {
                $script:javaStateCall++
                if ($script:javaStateCall -eq 1) {
                    @(
                        (New-TestJavaInstallation -Architecture 'x64' -Build 511 -JavaHome 'C:\Program Files\Java\jre1.8.0_511'),
                        (New-TestJavaInstallation -Architecture 'x86' -Build 511 -JavaHome 'C:\Program Files (x86)\Java\jre1.8.0_511')
                    )
                }
                else {
                    @(
                        (New-TestJavaInstallation -Architecture 'x64' -Build 521 -JavaHome 'C:\Program Files\Java\jre1.8.0_521')
                    )
                }
            }
            Mock Get-JavaUpdateBaseline { [pscustomobject]@{ Version = '1.8.0_521'; Build = 521; Source = 'Test' } }
            Mock Get-JavaProcess { @() }
            Mock Update-JavaHome {
                [pscustomobject]@{ Changed = $false; Planned = $false; Scope = $null; OldValue = $null; NewValue = $null }
            }
            Mock winget {
                if ($Arguments[0] -eq 'install') {
                    $global:LASTEXITCODE = 1
                    'Installation fehlgeschlagen'
                }
                elseif ($Arguments -contains 'x86') {
                    $global:LASTEXITCODE = -1978335189
                    'Kein Update verfuegbar'
                }
                else {
                    $global:LASTEXITCODE = 0
                    'Mock winget upgrade'
                }
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                $thrown = $null
                try { Update-JavaRuntime -SkipElevation -LogPath $logFile } catch { $thrown = $_.Exception.Message }
                $thrown | Should -Match 'fehlgeschlagen'

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Wiederherstellung fehlgeschlagen - Architektur fehlt weiterhin'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11006 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet einen Fehler, wenn winget fehlschlaegt' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-JavaInstallation { New-TestJavaInstallation -Build 511 }
            Mock Get-JavaUpdateBaseline { [pscustomobject]@{ Version = '1.8.0_521'; Build = 521; Source = 'Test' } }
            Mock Get-JavaProcess { @() }
            Mock winget {
                $global:LASTEXITCODE = 1
                'Fehler'
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                $thrown = $null
                try { Update-JavaRuntime -SkipElevation -LogPath $logFile } catch { $thrown = $_.Exception.Message }
                $thrown | Should -Match 'fehlgeschlagen'

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Java: 0 aktualisiert, 0 uebersprungen \(bereits aktuell\), 0 ohne Update, 0 wiederhergestellt, 1 fehlgeschlagen\.'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11006 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'zieht JAVA_HOME nur bei passender alter JRE-8-Installation nach' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }

            $script:javaCallCount = 0
            Mock Get-JavaInstallation {
                $script:javaCallCount++
                if ($script:javaCallCount -eq 1) {
                    New-TestJavaInstallation -Build 511 -JavaHome 'C:\Program Files\Java\jre1.8.0_511'
                }
                else {
                    New-TestJavaInstallation -Build 521 -JavaHome 'C:\Program Files\Java\jre1.8.0_521'
                }
            }
            Mock Get-JavaUpdateBaseline { [pscustomobject]@{ Version = '1.8.0_521'; Build = 521; Source = 'Test' } }
            Mock Get-JavaProcess { @() }
            Mock Update-JavaHome {
                [pscustomobject]@{
                    Changed = $true
                    Planned = $true
                    Scope = 'User'
                    OldValue = 'C:\Program Files\Java\jre1.8.0_511'
                    NewValue = 'C:\Program Files\Java\jre1.8.0_521'
                }
            }
            Mock winget {
                $global:LASTEXITCODE = 0
                'Mock winget upgrade'
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-JavaRuntime -SkipElevation -LogPath $logFile

                Should -Invoke Update-JavaHome -Times 1 -Exactly -Scope It -ParameterFilter {
                    $OldJavaHome -eq 'C:\Program Files\Java\jre1.8.0_511' -and
                    $NewJavaHome -eq 'C:\Program Files\Java\jre1.8.0_521'
                }
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'JAVA_HOME \(User\)'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fuehrt bei -WhatIf keine Aenderungen aus' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-JavaInstallation { New-TestJavaInstallation }
            Mock Get-JavaUpdateBaseline { [pscustomobject]@{ Version = '1.8.0_521'; Build = 521; Source = 'Test' } }
            Mock Get-JavaProcess { @() }
            Mock winget { 'Mock winget upgrade' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-JavaRuntime -SkipElevation -LogPath $logFile -WhatIf

                Should -Invoke winget -Times 0 -Exactly -Scope It
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Java-Updates abgebrochen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

# Pester-Tests fuer Update-VirtualBox und die zugehoerigen Hilfsfunktionen.
# Geschrieben fuer Pester 6 ("Should -Be", "Should -Invoke ... -Scope It").
#
# Geprueft wird:
# - Versionsabruf (LATEST.TXT) inkl. Fehlerfall
# - Erkennung der Installation ueber die Registrierung
# - Skip ohne Installation bzw. ohne winget (EventID 11305)
# - keine winget-Aktion, wenn die Installation bereits aktuell ist
# - Skip bei laufenden virtuellen Maschinen (EventID 11305)
# - Update ueber winget inkl. Extension Pack und Abschlusszeile
# - nicht ermittelbares Extension Pack: Warnung, Schritt bleibt erfolgreich
# - Fehler von winget: EventID 11306
# - -WhatIf fuehrt keine Aenderungen aus

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'VirtualBox-Hilfsfunktionen' {

    InModuleScope WinMaintenance {

        It 'liest die aktuelle Version aus LATEST.TXT' {
            Mock Invoke-WebRequest {
                [pscustomobject]@{ Content = "7.2.24`n" }
            }

            $version = Get-VirtualBoxLatestVersion
            $version | Should -Be '7.2.24'
        }

        It 'liefert keine Version, wenn LATEST.TXT nicht erreichbar ist' {
            Mock Invoke-WebRequest { throw 'Netzwerkfehler' }

            $version = Get-VirtualBoxLatestVersion
            $version | Should -Be $null
        }

        It 'erkennt die Installation ueber die Registrierung' {
            Mock Test-Path { $true }
            Mock Get-ItemProperty {
                [pscustomobject]@{
                    Version = '7.2.24'
                    InstallDir = 'C:\Program Files\Oracle\VirtualBox\'
                }
            }

            $installation = Get-VirtualBoxInstallation
            $installation.Version | Should -Be '7.2.24'
            $installation.InstallDir | Should -Be 'C:\Program Files\Oracle\VirtualBox\'
            $installation.VBoxManagePath | Should -Match 'VBoxManage\.exe$'
        }

        It 'liefert nichts, wenn VirtualBox nicht installiert ist' {
            Mock Test-Path { $false }

            $installation = Get-VirtualBoxInstallation
            $installation | Should -Be $null
        }

        It 'meldet ein fehlendes Extension Pack ohne Absturz' {
            Mock Test-Path { $false }

            $extensionPack = Get-VirtualBoxExtensionPack -VBoxManagePath 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe'
            $extensionPack | Should -Be $null
        }
    }
}

Describe 'VirtualBox-Dienst VBoxSDS' {

    InModuleScope WinMaintenance {

        It 'stellt einen deaktivierten Dienst auf Manuell und startet ihn' {
            Mock Get-Service { [pscustomobject]@{ Name = 'VBoxSDS'; Status = 'Stopped' } }
            Mock Get-ItemProperty { [pscustomobject]@{ Start = 4 } }
            Mock Set-Service { }
            Mock Start-Service { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vboxsvc_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $state = Start-VirtualBoxService -LogPath $logFile

                $state.Found | Should -Be $true
                $state.OriginalStartMode | Should -Be 'Deaktiviert'
                $state.StartModeChanged | Should -Be $true
                $state.Started | Should -Be $true
                Should -Invoke Set-Service -Times 1 -Exactly -Scope It -ParameterFilter { $StartupType -eq 'Manual' }
                Should -Invoke Start-Service -Times 1 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'startet einen gestoppten Dienst ohne den Startmodus zu aendern' {
            Mock Get-Service { [pscustomobject]@{ Name = 'VBoxSDS'; Status = 'Stopped' } }
            Mock Get-ItemProperty { [pscustomobject]@{ Start = 3 } }
            Mock Set-Service { }
            Mock Start-Service { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vboxsvc_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $state = Start-VirtualBoxService -LogPath $logFile

                $state.OriginalStartMode | Should -Be 'Manuell'
                $state.StartModeChanged | Should -Be $false
                $state.Started | Should -Be $true
                Should -Invoke Set-Service -Times 0 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'laesst einen laufenden Dienst unangetastet' {
            Mock Get-Service { [pscustomobject]@{ Name = 'VBoxSDS'; Status = 'Running' } }
            Mock Get-ItemProperty { [pscustomobject]@{ Start = 2 } }
            Mock Set-Service { }
            Mock Start-Service { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vboxsvc_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $state = Start-VirtualBoxService -LogPath $logFile

                $state.OriginalStartMode | Should -Be 'Automatisch'
                $state.StartModeChanged | Should -Be $false
                $state.Started | Should -Be $false
                Should -Invoke Start-Service -Times 0 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet einen fehlenden Dienst ohne Fehler' {
            Mock Get-Service { $null }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vboxsvc_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                $state = Start-VirtualBoxService -LogPath $logFile

                $state.Found | Should -Be $false
                (Get-Content -LiteralPath $logFile -Raw) | Should -Match "Dienst 'VBoxSDS' nicht gefunden"
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'stoppt und deaktiviert den Dienst am Ende wieder' {
            Mock Stop-Service { }
            Mock Set-Service { }

            $state = [pscustomobject]@{
                ServiceName = 'VBoxSDS'
                Found = $true
                OriginalStartMode = 'Deaktiviert'
                StartModeChanged = $true
                Started = $true
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vboxsvc_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Stop-VirtualBoxService -State $state -LogPath $logFile

                Should -Invoke Stop-Service -Times 1 -Exactly -Scope It
                Should -Invoke Set-Service -Times 1 -Exactly -Scope It -ParameterFilter { $StartupType -eq 'Disabled' }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'laesst einen bereits laufenden Dienst beim Aufraeumen in Ruhe' {
            Mock Stop-Service { }
            Mock Set-Service { }

            $state = [pscustomobject]@{
                ServiceName = 'VBoxSDS'
                Found = $true
                OriginalStartMode = 'Manuell'
                StartModeChanged = $false
                Started = $false
            }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vboxsvc_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Stop-VirtualBoxService -State $state -LogPath $logFile

                Should -Invoke Stop-Service -Times 0 -Exactly -Scope It
                Should -Invoke Set-Service -Times 0 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-VirtualBox' {

    InModuleScope WinMaintenance {

        # Der echte Dienst VBoxSDS darf durch Tests nicht angefasst werden.
        # Die Mocks gelten fuer alle Tests dieses Describe; die beiden
        # Verdrahtungstests weiter unten pruefen die Aufrufe.
        BeforeAll {
            Mock Start-VirtualBoxService {
                [pscustomobject]@{
                    ServiceName = 'VBoxSDS'
                    Found = $true
                    OriginalStartMode = 'Manuell'
                    StartModeChanged = $false
                    Started = $false
                }
            }

            Mock Stop-VirtualBoxService { }

            function winget {
                param(
                    [Parameter(ValueFromRemainingArguments = $true)]
                    [string[]]$Arguments
                )
                Write-Output ('Mock winget: ' + ($Arguments -join ' '))
            }

            function New-TestVirtualBoxInstallation {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
                    Justification = 'Testdaten-Factory; veraendert keinen Systemzustand.')]
                param(
                    [string]$Version = '7.2.22'
                )
                [pscustomobject]@{
                    Version = $Version
                    InstallDir = 'C:\Program Files\Oracle\VirtualBox\'
                    VBoxManagePath = 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe'
                    Source = 'HKLM:\SOFTWARE\Oracle\VirtualBox'
                }
            }
        }

        # Stub fuer das externe Kommando; der Mock steuert den Exit-Code.

        It 'ueberspringt den Schritt ohne VirtualBox-Installation' {
            Mock Write-EventLog { }
            Mock Get-VirtualBoxInstallation { $null }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vbox_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-VirtualBox -SkipElevation -LogPath $logFile } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'VirtualBox ist nicht installiert'
                $log | Should -Match 'VirtualBox: nicht installiert\.'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11305 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt den Schritt ohne winget' {
            Mock Write-EventLog { }
            Mock Get-VirtualBoxInstallation { New-TestVirtualBoxInstallation }
            Mock Get-WingetCommand { $null }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vbox_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-VirtualBox -SkipElevation -LogPath $logFile } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'winget nicht gefunden'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11305 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ruft winget nicht auf, wenn VirtualBox bereits aktuell ist' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-VirtualBoxInstallation { New-TestVirtualBoxInstallation -Version '7.2.24' }
            Mock Get-VirtualBoxLatestVersion { '7.2.24' }
            Mock Get-VirtualBoxRunningMachine { @() }
            Mock Get-VirtualBoxExtensionPack { [pscustomobject]@{ Installed = $true; Name = 'Oracle VM VirtualBox Extension Pack'; Version = '7.2.24' } }
            Mock winget { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vbox_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-VirtualBox -SkipElevation -LogPath $logFile

                Should -Invoke winget -Times 0 -Exactly -Scope It
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'VirtualBox bereits aktuell \(7\.2\.24\)'
                $log | Should -Match 'Extension Pack 7\.2\.24 ist aktuell\.'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt das Update bei laufenden virtuellen Maschinen' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-VirtualBoxInstallation { New-TestVirtualBoxInstallation -Version '7.2.22' }
            Mock Get-VirtualBoxLatestVersion { '7.2.24' }
            Mock Get-VirtualBoxRunningMachine { @('TestVM') }
            Mock winget { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vbox_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-VirtualBox -SkipElevation -LogPath $logFile

                Should -Invoke winget -Times 0 -Exactly -Scope It
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Laufende virtuelle Maschinen: TestVM'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11305 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'aktualisiert ueber winget und installiert das Extension Pack' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-VirtualBoxInstallation {
                if ($script:VirtualBoxUpdated) { New-TestVirtualBoxInstallation -Version '7.2.24' }
                else { New-TestVirtualBoxInstallation -Version '7.2.22' }
            }
            Mock Get-VirtualBoxLatestVersion { '7.2.24' }
            Mock Get-VirtualBoxRunningMachine { @() }
            Mock Get-VirtualBoxExtensionPack { [pscustomobject]@{ Installed = $true; Name = 'Oracle VM VirtualBox Extension Pack'; Version = '7.2.22' } }
            Mock Install-VirtualBoxExtensionPack { [pscustomobject]@{ Status = 'installiert'; Reason = ''; Version = '7.2.24'; ExitCode = 0 } }
            Mock winget { $script:VirtualBoxUpdated = $true }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vbox_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true
            $script:VirtualBoxUpdated = $false

            try {
                Update-VirtualBox -SkipElevation -LogPath $logFile

                Should -Invoke winget -Times 1 -Exactly -Scope It
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'winget upgrade --id Oracle\.VirtualBox'
                $log | Should -Match 'VirtualBox 7\.2\.22 -> 7\.2\.24 \(winget\), Extension Pack 7\.2\.24 installiert\.'
            }
            finally {
                $script:VirtualBoxUpdated = $false
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'bleibt erfolgreich, wenn das Extension Pack nicht ermittelbar ist' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-VirtualBoxInstallation { New-TestVirtualBoxInstallation -Version '7.2.24' }
            Mock Get-VirtualBoxLatestVersion { '7.2.24' }
            Mock Get-VirtualBoxRunningMachine { @() }
            Mock Get-VirtualBoxExtensionPack { $null }
            Mock winget { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vbox_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                { Update-VirtualBox -SkipElevation -LogPath $logFile } | Should -Not -Throw

                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Extension Pack: Status nicht ermittelbar - uebersprungen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11305 }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'protokolliert einen winget-Fehler mit EventID 11306' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-VirtualBoxInstallation { New-TestVirtualBoxInstallation -Version '7.2.22' }
            Mock Get-VirtualBoxLatestVersion { '7.2.24' }
            Mock Get-VirtualBoxRunningMachine { @() }
            Mock winget { $global:LASTEXITCODE = 1 }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vbox_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                $thrown = $null
                try { Update-VirtualBox -SkipElevation -LogPath $logFile }
                catch { $thrown = $_.Exception.Message }
                $thrown | Should -Not -BeNullOrEmpty
                $thrown | Should -Match 'Exit-Code 1'

                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11306 }
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'winget upgrade meldet Exit-Code 1\.'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'startet den Dienst vor der Pruefung und stellt ihn am Ende zurueck' {

            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-VirtualBoxInstallation { New-TestVirtualBoxInstallation -Version '7.2.24' }
            Mock Get-VirtualBoxLatestVersion { '7.2.24' }
            Mock Get-VirtualBoxRunningMachine { @() }
            Mock Get-VirtualBoxExtensionPack { [pscustomobject]@{ Installed = $true; Name = 'Oracle VM VirtualBox Extension Pack'; Version = '7.2.24' } }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vbox_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-VirtualBox -SkipElevation -LogPath $logFile

                Should -Invoke Start-VirtualBoxService -Times 1 -Exactly -Scope It
                Should -Invoke Stop-VirtualBoxService -Times 1 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'stellt den Dienst auch nach einem Fehler zurueck' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-VirtualBoxInstallation { New-TestVirtualBoxInstallation -Version '7.2.22' }
            Mock Get-VirtualBoxLatestVersion { '7.2.24' }
            Mock Get-VirtualBoxRunningMachine { @() }
            Mock winget { $global:LASTEXITCODE = 1 }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vbox_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                $thrown = $null
                try { Update-VirtualBox -SkipElevation -LogPath $logFile }
                catch { $thrown = $_.Exception.Message }
                $thrown | Should -Not -BeNullOrEmpty

                Should -Invoke Start-VirtualBoxService -Times 1 -Exactly -Scope It
                Should -Invoke Stop-VirtualBoxService -Times 1 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'aendert mit -WhatIf nichts' {
            Mock Write-EventLog { }
            Mock Get-WingetCommand { 'winget' }
            Mock Get-VirtualBoxInstallation { New-TestVirtualBoxInstallation }
            Mock winget { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_vbox_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile
            $script:MaintenanceForceCurrentContext = $true

            try {
                Update-VirtualBox -SkipElevation -LogPath $logFile -WhatIf

                Should -Invoke winget -Times 0 -Exactly -Scope It
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'abgebrochen'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

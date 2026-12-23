# Pester-Tests fuer Remove-Bloatware und die zugehoerigen Helfer.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Es werden keine echten Programme entfernt: Definitionen, Erkennung und
# Deinstallation werden gemockt; geprueft werden Ablauf, Zaehlung, Logzeile
# und Fehlerverhalten.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Remove-Bloatware (Bloatware entfernen)' {

    InModuleScope WinMaintenance {

        It 'deinstalliert nur installierte Eintraege und schreibt die Bewertungszeile' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bloatware_' + [guid]::NewGuid().ToString('N') + '.log')
            Mock Get-BloatwareDefinition {
                @(
                    [pscustomobject]@{ Name = 'Installiert'; Type = 'Registry'; Match = @('^X$'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'NichtInstalliert'; Type = 'Registry'; Match = @('^Y$'); Description = 'Test' }
                )
            }
            Mock Get-BloatwareInstallation {
                param($Definition)
                if ($Definition.Name -eq 'Installiert') {
                    [pscustomobject]@{
                        DefinitionName = 'Installiert'
                        Type = 'Registry'
                        DisplayName = 'X'
                        UninstallString = 'cmd.exe /c exit 0'
                        QuietUninstallString = ''
                    }
                }
            }
            Mock Uninstall-BloatwareInstallation {
                [pscustomobject]@{ Action = 'deinstalliert'; Message = 'X deinstalliert.' }
            }

            try {
                Remove-Bloatware -SkipElevation

                $log = Get-Content -LiteralPath $script:MaintenanceLogFile -Raw
                $log | Should -Match 'NichtInstalliert: nicht installiert - uebersprungen'
                $log | Should -Match 'Bloatware: 1 von 2 unerwuenschten Programmen installiert, 1 deinstalliert\.'
                Should -Invoke Uninstall-BloatwareInstallation -Times 1 -Exactly -Scope It
                Should -Invoke Write-EventLog -Times 0 -Exactly -ParameterFilter { $EventId -eq 10505 } -Scope It
            }
            finally {
                Remove-Item -LiteralPath $script:MaintenanceLogFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt den Schritt ohne Fehler, wenn nichts installiert ist' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bloatware_' + [guid]::NewGuid().ToString('N') + '.log')
            Mock Get-BloatwareDefinition {
                @(
                    [pscustomobject]@{ Name = 'A'; Type = 'Registry'; Match = @('^A$'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'B'; Type = 'Registry'; Match = @('^B$'); Description = 'Test' }
                )
            }
            Mock Get-BloatwareInstallation { }
            Mock Uninstall-BloatwareInstallation { }

            try {
                { Remove-Bloatware -SkipElevation -WarningAction SilentlyContinue } | Should -Not -Throw

                $log = Get-Content -LiteralPath $script:MaintenanceLogFile -Raw
                $log | Should -Match 'A: nicht installiert - uebersprungen'
                $log | Should -Match 'B: nicht installiert - uebersprungen'
                $log | Should -Match 'Bloatware: 0 von 2 unerwuenschten Programmen installiert, 0 deinstalliert\.'
                $log | Should -Match '=== Bloatware deinstallieren erledigt nach .*\|'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                    $EventId -eq 10504 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Information
                }
                Should -Invoke Uninstall-BloatwareInstallation -Times 0 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $script:MaintenanceLogFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'versucht nach einem Fehler die uebrigen Eintraege weiter und schlaegt am Ende fehl' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bloatware_' + [guid]::NewGuid().ToString('N') + '.log')
            Mock Get-BloatwareDefinition {
                @(
                    [pscustomobject]@{ Name = 'Kaputt'; Type = 'Registry'; Match = @('^K$'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'Gut'; Type = 'Registry'; Match = @('^G$'); Description = 'Test' }
                )
            }
            Mock Get-BloatwareInstallation {
                param($Definition)
                [pscustomobject]@{
                    DefinitionName = $Definition.Name
                    Type = 'Registry'
                    DisplayName = $Definition.Name
                    UninstallString = 'cmd.exe /c exit 0'
                    QuietUninstallString = ''
                }
            }
            Mock Uninstall-BloatwareInstallation {
                param($Installation)
                if ($Installation.DefinitionName -eq 'Kaputt') {
                    throw 'Testfehler'
                }
                [pscustomobject]@{ Action = 'deinstalliert'; Message = 'Gut deinstalliert.' }
            }

            try {
                $thrown = $null
                try { Remove-Bloatware -SkipElevation } catch { $thrown = $_.Exception.Message }
                $thrown | Should -Match 'fehlgeschlagen'

                $log = Get-Content -LiteralPath $script:MaintenanceLogFile -Raw
                $log | Should -Match 'Kaputt \(Kaputt\): fehlgeschlagen - Testfehler'
                $log | Should -Match 'Gut: Gut deinstalliert\.'
                $log | Should -Match 'Bloatware: 2 von 2 unerwuenschten Programmen installiert, 1 deinstalliert\. 1 fehlgeschlagen\.'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                    $EventId -eq 10506 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error
                }
            }
            finally {
                Remove-Item -LiteralPath $script:MaintenanceLogFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'deaktiviert Dienste und zaehlt sie getrennt von Deinstallationen' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bloatware_' + [guid]::NewGuid().ToString('N') + '.log')
            Mock Get-BloatwareDefinition {
                @([pscustomobject]@{ Name = 'Xbox-Service'; Type = 'Service'; Match = @('XboxService'); Description = 'Test' })
            }
            Mock Get-BloatwareInstallation {
                [pscustomobject]@{
                    DefinitionName = 'Xbox-Service'
                    Type = 'Service'
                    DisplayName = 'XboxService'
                    ServiceName = 'XboxService'
                    Status = 'Running'
                }
            }
            Mock Uninstall-BloatwareInstallation {
                [pscustomobject]@{ Action = 'deaktiviert'; Message = 'XboxService deaktiviert.' }
            }

            try {
                Remove-Bloatware -SkipElevation

                $log = Get-Content -LiteralPath $script:MaintenanceLogFile -Raw
                $log | Should -Match 'Bloatware: 1 von 1 unerwuenschten Programmen installiert, 0 deinstalliert\. 1 Dienst wurde deaktiviert\.'
                Should -Invoke Uninstall-BloatwareInstallation -Times 1 -Exactly -Scope It
            }
            finally {
                Remove-Item -LiteralPath $script:MaintenanceLogFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'zaehlt deaktivierte Autostart-Eintraege getrennt von Diensten' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bloatware_' + [guid]::NewGuid().ToString('N') + '.log')
            Mock Get-BloatwareDefinition {
                @(
                    [pscustomobject]@{ Name = 'Java Auto Updater (jusched)'; Type = 'Autostart'; Match = @('jusched'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'Xbox-Service'; Type = 'Service'; Match = @('XboxService'); Description = 'Test' }
                )
            }
            Mock Get-BloatwareInstallation {
                param($Definition)
                if ($Definition.Type -eq 'Autostart') {
                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'Autostart'
                        DisplayName = 'SunJavaUpdateSched'
                        ValueName = 'SunJavaUpdateSched'
                        KeyPath = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
                        Command = 'jusched.exe'
                    }
                }
                else {
                    [pscustomobject]@{
                        DefinitionName = $Definition.Name
                        Type = 'Service'
                        DisplayName = 'XboxService'
                        ServiceName = 'XboxService'
                        Status = 'Running'
                    }
                }
            }
            Mock Uninstall-BloatwareInstallation {
                param($Installation)
                if ($Installation.Type -eq 'Autostart') {
                    [pscustomobject]@{ Action = 'deaktiviert'; Message = 'SunJavaUpdateSched Autostart deaktiviert.' }
                }
                else {
                    [pscustomobject]@{ Action = 'deaktiviert'; Message = 'XboxService deaktiviert.' }
                }
            }

            try {
                Remove-Bloatware -SkipElevation

                $log = Get-Content -LiteralPath $script:MaintenanceLogFile -Raw
                $log | Should -Match 'Bloatware: 2 von 2 unerwuenschten Programmen installiert, 0 deinstalliert\. 1 Dienst wurde deaktiviert\. 1 Autostart-Eintrag wurde deaktiviert\.'
            }
            finally {
                Remove-Item -LiteralPath $script:MaintenanceLogFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'zaehlt einen ueber die Autostart-Definition erkannten Dienst als Dienst' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bloatware_' + [guid]::NewGuid().ToString('N') + '.log')
            Mock Get-BloatwareDefinition {
                @([pscustomobject]@{ Name = 'JackettService'; Type = 'Autostart'; Match = @('JackettService\.exe'); Description = 'Test' })
            }
            Mock Get-BloatwareInstallation {
                [pscustomobject]@{
                    DefinitionName = 'JackettService'
                    Type = 'Service'
                    DisplayName = 'Jackett'
                    ServiceName = 'Jackett'
                    Status = 'Running'
                    StartMode = 'Manual'
                }
            }
            Mock Uninstall-BloatwareInstallation {
                [pscustomobject]@{ Action = 'deaktiviert'; Message = 'Jackett deaktiviert.' }
            }

            try {
                Remove-Bloatware -SkipElevation

                $log = Get-Content -LiteralPath $script:MaintenanceLogFile -Raw
                $log | Should -Match 'Bloatware: 1 von 1 unerwuenschten Programmen installiert, 0 deinstalliert\. 1 Dienst wurde deaktiviert\.'
                $log | Should -Not -Match 'Autostart-Eintrag wurde deaktiviert'
            }
            finally {
                Remove-Item -LiteralPath $script:MaintenanceLogFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'laesst mit -SkipAutostart Autostart-Eintraege unangetastet' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bloatware_' + [guid]::NewGuid().ToString('N') + '.log')
            Mock Get-BloatwareDefinition {
                @(
                    [pscustomobject]@{ Name = 'Java Auto Updater (jusched)'; Type = 'Autostart'; Match = @('jusched'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'Xbox-Service'; Type = 'Service'; Match = @('XboxService'); Description = 'Test' }
                )
            }
            Mock Get-BloatwareInstallation {
                param($Definition)
                [pscustomobject]@{ DefinitionName = $Definition.Name; Type = $Definition.Type; DisplayName = $Definition.Name }
            }
            Mock Uninstall-BloatwareInstallation {
                param($Installation)
                [pscustomobject]@{ Action = 'deaktiviert'; Message = "$($Installation.DisplayName) deaktiviert." }
            }

            try {
                Remove-Bloatware -SkipElevation -SkipAutostart

                $log = Get-Content -LiteralPath $script:MaintenanceLogFile -Raw
                $log | Should -Match 'Autostart-Eintraege werden nicht deaktiviert \(Unteroption aus\)\.'
                $log | Should -Match 'Bloatware: 1 von 1 unerwuenschten Programmen installiert, 0 deinstalliert\. 1 Dienst wurde deaktiviert\.'
                $log | Should -Not -Match 'Autostart-Eintrag wurde deaktiviert'
                Should -Invoke Uninstall-BloatwareInstallation -Times 1 -Exactly -Scope It -ParameterFilter { $Installation.Type -eq 'Service' }
            }
            finally {
                Remove-Item -LiteralPath $script:MaintenanceLogFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wirft bei einem unbekannten -Name' {
            Mock Get-BloatwareDefinition {
                @([pscustomobject]@{ Name = 'A'; Type = 'Registry'; Match = @('^A$'); Description = 'Test' })
            }

            $thrown = $null

            try { Remove-Bloatware -Name 'gibt-es-nicht' -SkipElevation } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Match 'Unbekannte\ Bloatware-Namen'
        }

        It 'erhoeht den Ablauf per UAC, wenn der Prozess nicht erhoeht ist' {
            Mock Get-BloatwareDefinition {
                @([pscustomobject]@{ Name = 'A'; Type = 'Registry'; Match = @('^A$'); Description = 'Test' })
            }
            Mock Get-CurrentPowerShellExecutable { [pscustomobject]@{ Path = 'powershell.exe' } }
            Mock Invoke-ElevatedCommand { 0 }

            Remove-Bloatware

            Should -Invoke Invoke-ElevatedCommand -Times 1 -Exactly -Scope It -ParameterFilter {
                $FilePath -eq 'powershell.exe' -and ($ArgumentList -contains '-File')
            }
        }

        It 'schreibt fuer jeden Eintrag einen Unterpunkt-Abschnitt' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $script:MaintenanceLogFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bloatware_' + [guid]::NewGuid().ToString('N') + '.log')
            Mock Get-BloatwareDefinition {
                @(
                    [pscustomobject]@{ Name = 'A'; Type = 'Registry'; Match = @('^A$'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'B'; Type = 'Registry'; Match = @('^B$'); Description = 'Test' }
                )
            }
            Mock Get-BloatwareInstallation { }

            try {
                Remove-Bloatware -SkipElevation

                $log = Get-Content -LiteralPath $script:MaintenanceLogFile -Raw
                $log | Should -Match '=== A \|'
                $log | Should -Match '=== A uebersprungen nach '
                $log | Should -Match '=== B \|'
                $log | Should -Match '=== B uebersprungen nach '
                $log | Should -Match '=== Bloatware deinstallieren erledigt nach '
            }
            finally {
                Remove-Item -LiteralPath $script:MaintenanceLogFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Get-BloatwareInstallation (Erkennung)' {

    InModuleScope WinMaintenance {

        It 'erkennt ein Registry-Programm anhand des DisplayName' {
            Mock Get-ItemProperty {
                @(
                    [pscustomobject]@{ DisplayName = 'NVIDIA App 11.0.9'; UninstallString = 'cmd.exe'; QuietUninstallString = '' },
                    [pscustomobject]@{ DisplayName = 'Anderes Programm'; UninstallString = 'cmd.exe'; QuietUninstallString = '' }
                )
            }

            $definition = [pscustomobject]@{
                Name = 'NVIDIA App'
                Type = 'Registry'
                Match = @('^NVIDIA App(?:\s+\d[\d.]*)?$')
                Description = 'Test'
            }

            $installations = @(Get-BloatwareInstallation -Definition $definition)
            $installations.Count | Should -Be 1
            $installations[0].DisplayName | Should -Be 'NVIDIA App 11.0.9'
            $installations[0].Type | Should -Be 'Registry'
        }

        It 'erkennt ein Appx-Paket' {
            Mock Get-AppxPackage {
                param($Name)
                [pscustomobject]@{ Name = $Name; PackageFullName = "${Name}_1.0_x64__test" }
            }

            $definition = [pscustomobject]@{
                Name = 'Game Bar'
                Type = 'Appx'
                Match = @('Microsoft.XboxGamingOverlay')
                Description = 'Test'
            }

            $installations = @(Get-BloatwareInstallation -Definition $definition)
            $installations.Count | Should -Be 1
            $installations[0].PackageName | Should -Be 'Microsoft.XboxGamingOverlay'
        }

        It 'erkennt ein Appx-Paket fuer alle Benutzer' {
            Mock Get-AppxPackage {
                param($Name, [switch]$AllUsers)
                if (-not $AllUsers) { throw 'AllUsers fehlt' }
                [pscustomobject]@{ Name = $Name; PackageFullName = "${Name}_1.0_x64__test" }
            }

            $definition = [pscustomobject]@{
                Name = 'Microsoft 365 Companions'
                Type = 'Appx'
                Match = @('Microsoft.M365Companions')
                AllUsers = $true
                InventoryKey = 'HKLM:\SOFTWARE\Microsoft\XPD\Inventory\Microsoft.M365Companions_8wekyb3d8bbwe'
                Description = 'Test'
            }

            $installations = @(Get-BloatwareInstallation -Definition $definition)
            $installations.Count | Should -Be 1
            $installations[0].AllUsers | Should -Be $true
            $installations[0].InventoryKey | Should -Match 'XPD'
            Should -Invoke Get-AppxPackage -Times 1 -Exactly -Scope It -ParameterFilter { $AllUsers }
        }

        It 'erkennt eine installierte Windows-Capability' {
            Mock Test-BloatwareCbsPackagePresent { $true }
            Mock Get-WindowsCapability {
                param([switch]$Online, $Name)
                if (-not $Online) { throw 'Online fehlt' }
                [pscustomobject]@{ Name = $Name; State = 'Installed' }
            }

            $definition = [pscustomobject]@{
                Name = 'WordPad'
                Type = 'Capability'
                Match = @('Microsoft.Windows.WordPad~~~~0.0.1.0')
                Description = 'Test'
            }

            $installations = @(Get-BloatwareInstallation -Definition $definition)
            $installations.Count | Should -Be 1
            $installations[0].CapabilityName | Should -Be 'Microsoft.Windows.WordPad~~~~0.0.1.0'
        }

        It 'ueberspringt eine nicht vorhandene Windows-Capability' {
            Mock Get-WindowsCapability { throw 'Capability nicht vorhanden' }

            $definition = [pscustomobject]@{
                Name = 'WordPad'
                Type = 'Capability'
                Match = @('Microsoft.Windows.WordPad~~~~0.0.1.0')
                Description = 'Test'
            }

            @(Get-BloatwareInstallation -Definition $definition).Count | Should -Be 0
        }

        It 'erkennt ein aktiviertes Windows-Optionalfeature' {
            Mock Get-BloatwareOptionalFeatureState { $null }
            Mock Test-BloatwareCbsPackagePresent { $true }
            Mock Get-WindowsOptionalFeature {
                param([switch]$Online, $FeatureName)
                if (-not $Online) { throw 'Online fehlt' }
                [pscustomobject]@{ FeatureName = $FeatureName; State = 'Enabled' }
            }

            $definition = [pscustomobject]@{
                Name = 'Windows PowerShell 2.0'
                Type = 'OptionalFeature'
                Match = @('MicrosoftWindowsPowerShellV2Root')
                Description = 'Test'
            }

            $installations = @(Get-BloatwareInstallation -Definition $definition)
            $installations.Count | Should -Be 1
            $installations[0].FeatureName | Should -Be 'MicrosoftWindowsPowerShellV2Root'
        }

        It 'ueberspringt ein nicht vorhandenes Windows-Optionalfeature' {
            Mock Get-BloatwareOptionalFeatureState { $null }
            Mock Get-WindowsOptionalFeature { throw 'Feature nicht vorhanden' }

            $definition = [pscustomobject]@{
                Name = 'Windows PowerShell 2.0'
                Type = 'OptionalFeature'
                Match = @('MicrosoftWindowsPowerShellV2Root')
                Description = 'Test'
            }

            @(Get-BloatwareInstallation -Definition $definition).Count | Should -Be 0
        }

        It 'erkennt einen Dienst' {
            Mock Get-Service {
                param($Name)
                [pscustomobject]@{ Name = $Name; Status = 'Running' }
            }

            $definition = [pscustomobject]@{
                Name = 'Xbox-Service'
                Type = 'Service'
                Match = @('XboxService')
                Description = 'Test'
            }

            $installations = @(Get-BloatwareInstallation -Definition $definition)
            $installations.Count | Should -Be 1
            $installations[0].ServiceName | Should -Be 'XboxService'
        }

        It 'erkennt einen Autostart-Eintrag anhand des Wertnamens' {
            Mock Get-ItemProperty {
                param($Path)
                if ($Path -match 'WOW6432Node.*\\Run$') {
                    [pscustomobject]@{
                        PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
                        SunJavaUpdateSched = '"C:\Program Files (x86)\Common Files\Java\Java Update\jusched.exe"'
                    }
                }
            }

            $definition = [pscustomobject]@{
                Name = 'Java Auto Updater (jusched)'
                Type = 'Autostart'
                Match = @('^SunJavaUpdateSched$', 'jusched\.exe')
                Description = 'Test'
            }

            $installations = @(Get-BloatwareInstallation -Definition $definition)
            $installations.Count | Should -Be 1
            $installations[0].Type | Should -Be 'Autostart'
            $installations[0].ValueName | Should -Be 'SunJavaUpdateSched'
            $installations[0].KeyPath | Should -Match 'WOW6432Node'
        }

        It 'erkennt den JackettService-Autostart anhand des Wertnamens und Befehls' {
            Mock Get-CimInstance { $null }
            Mock Get-ItemProperty {
                param($Path)
                if ($Path -match 'WOW6432Node.*\\Run$') {
                    [pscustomobject]@{
                        PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
                        JackettService = '"C:\ProgramData\Jackett\JackettService.exe"'
                    }
                }
            }

            $definition = @(Get-BloatwareDefinition | Where-Object { $_.Name -eq 'JackettService' })[0]

            $installations = @(Get-BloatwareInstallation -Definition $definition)
            $installations.Count | Should -Be 1
            $installations[0].Type | Should -Be 'Autostart'
            $installations[0].ValueName | Should -Be 'JackettService'
            $installations[0].Command | Should -Match 'JackettService\.exe'
        }

        It 'erkennt JackettService als Windows-Dienst statt nur ueber Run-Werte' {
            Mock Get-ItemProperty { $null }
            Mock Get-CimInstance {
                [pscustomobject]@{
                    Name = 'Jackett'
                    PathName = 'C:\ProgramData\Jackett\JackettService.exe'
                    State = 'Running'
                    StartMode = 'Manual'
                }
            }

            $definition = @(Get-BloatwareDefinition | Where-Object { $_.Name -eq 'JackettService' })[0]

            $installations = @(Get-BloatwareInstallation -Definition $definition)
            $installations.Count | Should -Be 1
            $installations[0].Type | Should -Be 'Service'
            $installations[0].ServiceName | Should -Be 'Jackett'
            $installations[0].DisplayName | Should -Be 'Jackett'
            $installations[0].Status | Should -Be 'Running'
            $installations[0].StartMode | Should -Be 'Manual'
            $installations[0].Source | Should -Be 'AutostartService'
        }

        It 'ignoriert einen bereits gestoppten und deaktivierten Jackett-Dienst' {
            Mock Get-ItemProperty { $null }
            Mock Get-CimInstance {
                [pscustomobject]@{
                    Name = 'Jackett'
                    PathName = 'C:\ProgramData\Jackett\JackettService.exe'
                    State = 'Stopped'
                    StartMode = 'Disabled'
                }
            }

            $definition = @(Get-BloatwareDefinition | Where-Object { $_.Name -eq 'JackettService' })[0]

            @(Get-BloatwareInstallation -Definition $definition).Count | Should -Be 0
        }

        It 'ignoriert einen Dienst mit abweichendem ImagePath' {
            Mock Get-ItemProperty { $null }
            Mock Get-CimInstance {
                [pscustomobject]@{
                    Name = 'Jackett'
                    PathName = 'C:\Program Files\Anderer\Anderer Dienst.exe'
                    State = 'Running'
                    StartMode = 'Auto'
                }
            }

            $definition = @(Get-BloatwareDefinition | Where-Object { $_.Name -eq 'JackettService' })[0]

            @(Get-BloatwareInstallation -Definition $definition).Count | Should -Be 0
        }

        It 'ueberspringt die Dienstpruefung, wenn CIM nicht antwortet' {
            Mock Get-ItemProperty { $null }
            Mock Get-CimInstance { throw 'CIM nicht verfuegbar' }

            $definition = @(Get-BloatwareDefinition | Where-Object { $_.Name -eq 'JackettService' })[0]

            @(Get-BloatwareInstallation -Definition $definition).Count | Should -Be 0
        }

        It 'erkennt einen Autostart-Eintrag anhand des Befehls' {
            Mock Get-ItemProperty {
                param($Path)
                if ($Path -match 'WOW6432Node.*\\Run$') {
                    [pscustomobject]@{
                        PSPath = 'Microsoft.PowerShell.Core\Registry::HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
                        JavaUpdate = '"C:\Program Files (x86)\Common Files\Java\Java Update\jusched.exe"'
                    }
                }
            }

            $definition = [pscustomobject]@{
                Name = 'Java Auto Updater (jusched)'
                Type = 'Autostart'
                Match = @('jusched\.exe')
                Description = 'Test'
            }

            $installations = @(Get-BloatwareInstallation -Definition $definition)
            $installations.Count | Should -Be 1
            $installations[0].ValueName | Should -Be 'JavaUpdate'
            $installations[0].Command | Should -Match 'jusched\.exe'
        }

        It 'liefert einen Policy-only-Eintrag, wenn der Run-Wert fehlt, aber EnableJavaUpdate abweicht' {
            Mock Get-ItemProperty {
                param($Path, $Name)
                if ($Path -eq 'HKLM:\SOFTWARE\WOW6432Node\JavaSoft\Java Update\Policy' -and $Name -eq 'EnableJavaUpdate') {
                    [pscustomobject]@{ EnableJavaUpdate = 1 }
                }
            }
            Mock Test-Path {
                param($LiteralPath)
                $LiteralPath -eq 'HKLM:\SOFTWARE\WOW6432Node\JavaSoft\Java Update\Policy'
            }

            $definition = [pscustomobject]@{
                Name = 'Java Auto Updater (jusched)'
                Type = 'Autostart'
                Match = @('^SunJavaUpdateSched$', 'jusched\.exe')
                Description = 'Test'
                Policy = @(
                    [pscustomobject]@{
                        Path = 'HKLM:\SOFTWARE\WOW6432Node\JavaSoft\Java Update\Policy'
                        Name = 'EnableJavaUpdate'
                        Value = 0
                    }
                )
            }

            $installations = @(Get-BloatwareInstallation -Definition $definition)
            $installations.Count | Should -Be 1
            $installations[0].PolicyOnly | Should -Be $true
        }

        It 'liefert ein leeres Ergebnis, wenn nichts installiert ist' {
            Mock Get-ItemProperty { }

            $definition = [pscustomobject]@{
                Name = 'A'
                Type = 'Registry'
                Match = @('^A$')
                Description = 'Test'
            }

            @(Get-BloatwareInstallation -Definition $definition).Count | Should -Be 0
        }

        It 'wirft bei einem unbekannten Typ' {
            $definition = [pscustomobject]@{
                Name = 'A'
                Type = 'Unbekannt'
                Match = @('A')
                Description = 'Test'
            }

            $thrown = $null

            try { Get-BloatwareInstallation -Definition $definition } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Match 'Unbekannter\ Bloatware-Typ'
        }

        It 'liest das Capability-Inventar mit Cache nur einmal' {
            $script:capabilityCalls = 0
            Mock Get-WindowsCapability {
                $script:capabilityCalls++
                @(
                    [pscustomobject]@{ Name = 'Microsoft.Windows.WordPad~~~~0.0.1.0'; State = 'Installed' },
                    [pscustomobject]@{ Name = 'Microsoft.Windows.Andere~~~~0.0.1.0'; State = 'NotPresent' }
                )
            }
            $cache = [pscustomobject]@{
                Capabilities = $null
                OptionalFeatures = $null
                CbsPackages = @(
                    'microsoftwindowswordpadfodpackage~31bf3856ad364e35'
                    'microsoftwindowsanderefodpackage~31bf3856ad364e35'
                )
            }

            $wordPad = [pscustomobject]@{
                Name = 'WordPad'
                Type = 'Capability'
                Match = @('Microsoft.Windows.WordPad~~~~0.0.1.0')
                Description = 'Test'
            }
            $andere = [pscustomobject]@{
                Name = 'Andere'
                Type = 'Capability'
                Match = @('Microsoft.Windows.Andere~~~~0.0.1.0')
                Description = 'Test'
            }

            $first = @(Get-BloatwareInstallation -Definition $wordPad -InventoryCache $cache)
            $second = @(Get-BloatwareInstallation -Definition $andere -InventoryCache $cache)

            $first.Count | Should -Be 1
            $second.Count | Should -Be 0
            Should -Invoke Get-WindowsCapability -Times 1 -Exactly -Scope It
        }

        It 'liest das OptionalFeature-Inventar mit Cache nur einmal' {
            Mock Get-BloatwareOptionalFeatureState { $null }
            $script:featureCalls = 0
            Mock Get-WindowsOptionalFeature {
                $script:featureCalls++
                @(
                    [pscustomobject]@{ FeatureName = 'MicrosoftWindowsPowerShellV2Root'; State = 'Enabled' },
                    [pscustomobject]@{ FeatureName = 'AnderesFeature'; State = 'Disabled' }
                )
            }
            $cache = [pscustomobject]@{
                Capabilities = $null
                OptionalFeatures = $null
                CbsPackages = @(
                    'microsoftwindowspowershellv2fodpackage~31bf3856ad364e35'
                    'microsoftwindowsanderesfeaturefodpackage~31bf3856ad364e35'
                )
            }

            $powershell2 = [pscustomobject]@{
                Name = 'Windows PowerShell 2.0'
                Type = 'OptionalFeature'
                Match = @('MicrosoftWindowsPowerShellV2Root', 'MicrosoftWindowsPowerShellV2', 'MicrosoftWindowsPowerShellV2Extra')
                Description = 'Test'
            }
            $anderes = [pscustomobject]@{
                Name = 'Anderes Feature'
                Type = 'OptionalFeature'
                Match = @('AnderesFeature', 'AnderesFeature2', 'AnderesFeature3')
                Description = 'Test'
            }

            $first = @(Get-BloatwareInstallation -Definition $powershell2 -InventoryCache $cache)
            $second = @(Get-BloatwareInstallation -Definition $anderes -InventoryCache $cache)

            $first.Count | Should -Be 1
            $second.Count | Should -Be 0
            Should -Invoke Get-WindowsOptionalFeature -Times 1 -Exactly -Scope It
        }

        It 'fragt OptionalFeature bei hoechstens zwei Namen gezielt ab' {
            Mock Get-BloatwareOptionalFeatureState { $null }
            Mock Test-BloatwareCbsPackagePresent { $true }
            Mock Get-WindowsOptionalFeature {
                param([switch]$Online, $FeatureName)
                if (-not $Online) { throw 'Online fehlt' }
                [pscustomobject]@{ FeatureName = $FeatureName; State = 'Disabled' }
            }
            $definition = [pscustomobject]@{
                Name = 'Windows PowerShell 2.0'
                Type = 'OptionalFeature'
                Match = @('MicrosoftWindowsPowerShellV2Root', 'MicrosoftWindowsPowerShellV2')
                Description = 'Test'
            }
            $cache = [pscustomobject]@{
                Capabilities = $null
                OptionalFeatures = $null
                CbsPackages = @('microsoftwindowspowershellv2fodpackage~31bf3856ad364e35')
            }

            $result = @(Get-BloatwareInstallation -Definition $definition -InventoryCache $cache)

            $result.Count | Should -Be 0
            Should -Invoke Get-WindowsOptionalFeature -Times 2 -Exactly -Scope It -ParameterFilter {
                $FeatureName -in @('MicrosoftWindowsPowerShellV2Root', 'MicrosoftWindowsPowerShellV2')
            }
            Should -Invoke Get-WindowsOptionalFeature -Times 0 -Exactly -Scope It -ParameterFilter {
                [string]::IsNullOrWhiteSpace($FeatureName)
            }
        }
    }
}

Describe 'Uninstall-BloatwareInstallation (Entfernung)' {

    InModuleScope WinMaintenance {

        It 'fuehrt MSI-Eintraege als msiexec /x mit /qn aus' {
            Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }

            $installation = [pscustomobject]@{
                Type = 'Registry'
                DisplayName = 'Xbox Service'
                UninstallString = 'MsiExec.exe /I{81F706B1-AB0A-4D88-B2DB-E5BAF88C87C6}'
                QuietUninstallString = ''
            }

            $result = Uninstall-BloatwareInstallation -Installation $installation
            $result.Action | Should -Be 'deinstalliert'
            Should -Invoke Start-Process -Times 1 -Exactly -Scope It -ParameterFilter {
                $FilePath -like '*msiexec.exe' -and (($ArgumentList -join ' ') -match '/x \{81F706B1-AB0A-4D88-B2DB-E5BAF88C87C6\}') -and (($ArgumentList -join ' ') -match '/qn')
            }
        }

        It 'fuehrt andere Uninstall-Befehle ueber cmd.exe aus und schuetzt gequotete Pfade' {
            Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }

            $installation = [pscustomobject]@{
                Type = 'Registry'
                DisplayName = 'Testprogramm'
                UninstallString = '"C:\Program Files\Test\uninstall.exe" /S'
                QuietUninstallString = ''
            }

            $result = Uninstall-BloatwareInstallation -Installation $installation
            $result.Action | Should -Be 'deinstalliert'
            Should -Invoke Start-Process -Times 1 -Exactly -Scope It -ParameterFilter {
                $FilePath -like '*cmd.exe' -and
                $ArgumentList[0] -eq '/c' -and
                $ArgumentList[1].StartsWith('"') -and
                $ArgumentList[1].EndsWith('"') -and
                $ArgumentList[1] -match 'uninstall\.exe'
            }
        }

        It 'ruft NVIDIA-NVI2-Deinstaller direkt mit -silent -n auf' {
            Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }

            $installation = [pscustomobject]@{
                Type = 'Registry'
                DisplayName = 'NVIDIA App 11.0.9.565'
                UninstallString = '"C:\WINDOWS\SysWOW64\RunDll32.EXE" "C:\Program Files\NVIDIA Corporation\Installer2\InstallerCore\NVI2.DLL",UninstallPackage Display.NvApp'
                QuietUninstallString = ''
            }

            $result = Uninstall-BloatwareInstallation -Installation $installation
            $result.Action | Should -Be 'deinstalliert'
            Should -Invoke Start-Process -Times 1 -Exactly -Scope It -ParameterFilter {
                $FilePath -like '*RunDll32.EXE' -and
                ($ArgumentList[0] -match 'NVI2\.DLL",UninstallPackage Display\.NvApp$') -and
                ($ArgumentList -contains '-silent') -and
                ($ArgumentList -contains '-n') -and
                ($ArgumentList -notcontains '/c')
            }
        }

        It 'wertet bei NVIDIA-NVI2 Exit-Code 1 als Erfolg mit Neustarthinweis' {
            Mock Start-Process { [pscustomobject]@{ ExitCode = 1 } }

            $installation = [pscustomobject]@{
                Type = 'Registry'
                DisplayName = 'NVIDIA HD-Audiotreiber 1.4.6.6'
                UninstallString = '"C:\WINDOWS\SysWOW64\RunDll32.EXE" "C:\Program Files\NVIDIA Corporation\Installer2\InstallerCore\NVI2.DLL",UninstallPackage HDAudio.Driver'
                QuietUninstallString = ''
            }

            $result = Uninstall-BloatwareInstallation -Installation $installation
            $result.Action | Should -Be 'deinstalliert'
            $result.Message | Should -Match 'Neustart erforderlich'
        }

        It 'wertet Exit-Code 1 bei einem anderen Uninstall-Befehl weiterhin als Fehler' {
            Mock Start-Process { [pscustomobject]@{ ExitCode = 1 } }

            $installation = [pscustomobject]@{
                Type = 'Registry'
                DisplayName = 'Testprogramm'
                UninstallString = '"C:\Program Files\Test\uninstall.exe" /S'
                QuietUninstallString = ''
            }

            $thrown = $null

            try { Uninstall-BloatwareInstallation -Installation $installation } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Match 'Exit-Code\ 1'
        }

        It 'meldet einen erforderlichen Neustart als Erfolg' {
            Mock Start-Process { [pscustomobject]@{ ExitCode = 3010 } }

            $installation = [pscustomobject]@{
                Type = 'Registry'
                DisplayName = 'NVIDIA App'
                UninstallString = 'MsiExec.exe /X{11111111-2222-3333-4444-555555555555}'
                QuietUninstallString = ''
            }

            $result = Uninstall-BloatwareInstallation -Installation $installation
            $result.Action | Should -Be 'deinstalliert'
            $result.Message | Should -Match 'Neustart erforderlich'
        }

        It 'wirft bei einem fehlgeschlagenen Uninstall-Befehl' {
            Mock Start-Process { [pscustomobject]@{ ExitCode = 5 } }

            $installation = [pscustomobject]@{
                Type = 'Registry'
                DisplayName = 'NVIDIA App'
                UninstallString = 'MsiExec.exe /X{11111111-2222-3333-4444-555555555555}'
                QuietUninstallString = ''
            }

            $thrown = $null

            try { Uninstall-BloatwareInstallation -Installation $installation } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Match 'Exit-Code\ 5'
        }

        It 'lehnt einen Uninstall-Befehl aus einem benutzerbeschreibbaren Pfad ab' {
            Mock Start-Process { }

            $installation = [pscustomobject]@{
                Type = 'Registry'
                DisplayName = 'Testprogramm'
                UninstallString = ('"' + (Join-Path $env:TEMP 'boese.exe') + '" /S')
                QuietUninstallString = ''
            }

            $thrown = $null
            try { Uninstall-BloatwareInstallation -Installation $installation } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Match 'ausserhalb der erlaubten Verzeichnisse'
            Should -Invoke Start-Process -Times 0 -Exactly
        }

        It 'lehnt cmd.exe als Deinstallations-Starter ab' {
            Mock Start-Process { }

            $installation = [pscustomobject]@{
                Type = 'Registry'
                DisplayName = 'Testprogramm'
                UninstallString = 'cmd.exe /c "C:\Program Files\Test\uninstall.exe"'
                QuietUninstallString = ''
            }

            $thrown = $null
            try { Uninstall-BloatwareInstallation -Installation $installation } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Match 'Skript-Interpreter'
            Should -Invoke Start-Process -Times 0 -Exactly
        }

        It 'lehnt RunDll32 ausserhalb von System32 ab' {
            Mock Start-Process { }

            $installation = [pscustomobject]@{
                Type = 'Registry'
                DisplayName = 'NVIDIA App'
                UninstallString = ('"' + (Join-Path $env:TEMP 'RunDll32.EXE') + '" "C:\Program Files\NVIDIA Corporation\Installer2\InstallerCore\NVI2.DLL",UninstallPackage Display.NvApp')
                QuietUninstallString = ''
            }

            $thrown = $null
            try { Uninstall-BloatwareInstallation -Installation $installation } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Match 'RunDll32 liegt ausserhalb'
            Should -Invoke Start-Process -Times 0 -Exactly
        }

        It 'entfernt ein Appx-Paket und dessen Bereitstellung' {
            Mock Remove-AppxPackage { }
            Mock Get-AppxProvisionedPackage {
                [pscustomobject]@{ DisplayName = 'Microsoft.GamingApp'; PackageName = 'Microsoft.GamingApp' }
            }
            Mock Remove-AppxProvisionedPackage { }

            $installation = [pscustomobject]@{
                Type = 'Appx'
                DisplayName = 'Microsoft.GamingApp'
                PackageName = 'Microsoft.GamingApp'
                PackageFullName = 'Microsoft.GamingApp_1.0_x64__test'
            }

            $result = Uninstall-BloatwareInstallation -Installation $installation
            $result.Action | Should -Be 'deinstalliert'
            Should -Invoke Remove-AppxPackage -Times 1 -Exactly -Scope It -ParameterFilter {
                $Package -eq 'Microsoft.GamingApp_1.0_x64__test'
            }
            Should -Invoke Remove-AppxProvisionedPackage -Times 1 -Exactly -Scope It -ParameterFilter {
                $PackageName -eq 'Microsoft.GamingApp'
            }
        }

        It 'entfernt ein Appx-Paket fuer alle Benutzer und raeumt das XPD-Inventar auf' {
            Mock Remove-AppxPackage { }
            Mock Get-AppxProvisionedPackage { }
            Mock Remove-AppxProvisionedPackage { }
            Mock Test-Path { $true }
            Mock Remove-Item { }

            $installation = [pscustomobject]@{
                Type = 'Appx'
                DisplayName = 'Microsoft.M365Companions'
                PackageName = 'Microsoft.M365Companions'
                PackageFullName = 'Microsoft.M365Companions_1.0_x64__test'
                AllUsers = $true
                InventoryKey = 'HKLM:\SOFTWARE\Microsoft\XPD\Inventory\Microsoft.M365Companions_8wekyb3d8bbwe'
            }

            $result = Uninstall-BloatwareInstallation -Installation $installation
            $result.Action | Should -Be 'deinstalliert'
            Should -Invoke Remove-AppxPackage -Times 1 -Exactly -Scope It -ParameterFilter {
                $Package -eq 'Microsoft.M365Companions_1.0_x64__test' -and $AllUsers
            }
            Should -Invoke Remove-Item -Times 1 -Exactly -Scope It -ParameterFilter {
                $LiteralPath -match 'XPD' -and $Recurse -and $Force
            }
        }

        It 'entfernt eine Windows-Capability und meldet den Neustart' {
            Mock Remove-WindowsCapability { [pscustomobject]@{ RestartNeeded = $true } }

            $installation = [pscustomobject]@{
                Type = 'Capability'
                DisplayName = 'Microsoft.Windows.WordPad~~~~0.0.1.0'
                CapabilityName = 'Microsoft.Windows.WordPad~~~~0.0.1.0'
            }

            $result = Uninstall-BloatwareInstallation -Installation $installation
            $result.Action | Should -Be 'deinstalliert'
            $result.Message | Should -Match 'Neustart erforderlich'
            Should -Invoke Remove-WindowsCapability -Times 1 -Exactly -Scope It -ParameterFilter {
                $Name -eq 'Microsoft.Windows.WordPad~~~~0.0.1.0' -and $Online
            }
        }

        It 'deaktiviert Windows PowerShell 2.0 ohne Neustart' {
            Mock Disable-WindowsOptionalFeature { [pscustomobject]@{ RestartNeeded = $false } }

            $installation = [pscustomobject]@{
                Type = 'OptionalFeature'
                DisplayName = 'MicrosoftWindowsPowerShellV2Root'
                FeatureName = 'MicrosoftWindowsPowerShellV2Root'
            }

            $result = Uninstall-BloatwareInstallation -Installation $installation
            $result.Action | Should -Be 'deinstalliert'
            $result.Message | Should -Match 'deaktiviert'
            $result.Message | Should -Not -Match 'Neustart erforderlich'
            Should -Invoke Disable-WindowsOptionalFeature -Times 1 -Exactly -Scope It -ParameterFilter {
                $FeatureName -eq 'MicrosoftWindowsPowerShellV2Root' -and $NoRestart -and $Online
            }
        }

        It 'stoppt und deaktiviert einen Dienst' {
            Mock Stop-Service { }
            Mock Set-Service { }

            $installation = [pscustomobject]@{
                Type = 'Service'
                DisplayName = 'XboxService'
                ServiceName = 'XboxService'
                Status = 'Running'
            }

            $result = Uninstall-BloatwareInstallation -Installation $installation
            $result.Action | Should -Be 'deaktiviert'
            Should -Invoke Stop-Service -Times 1 -Exactly -ParameterFilter { $Name -eq 'XboxService' -and $Force } -Scope It
            Should -Invoke Set-Service -Times 1 -Exactly -ParameterFilter { $Name -eq 'XboxService' -and $StartupType -eq 'Disabled' } -Scope It
        }

        It 'stoppt einen bereits beendeten Dienst nicht erneut' {
            Mock Stop-Service { }
            Mock Set-Service { }

            $installation = [pscustomobject]@{
                Type = 'Service'
                DisplayName = 'Jackett'
                ServiceName = 'Jackett'
                Status = 'Stopped'
                StartMode = 'Manual'
            }

            $result = Uninstall-BloatwareInstallation -Installation $installation
            $result.Action | Should -Be 'deaktiviert'
            Should -Invoke Stop-Service -Times 0 -Exactly -Scope It
            Should -Invoke Set-Service -Times 1 -Exactly -ParameterFilter { $Name -eq 'Jackett' -and $StartupType -eq 'Disabled' } -Scope It
        }

        It 'entfernt einen Autostart-Eintrag und setzt EnableJavaUpdate=0' {
            Mock Get-ItemProperty {
                [pscustomobject]@{ SunJavaUpdateSched = 'jusched.exe' }
            }
            Mock Remove-ItemProperty { }
            Mock Test-Path { $true }
            Mock New-ItemProperty { }

            $installation = [pscustomobject]@{
                Type = 'Autostart'
                DisplayName = 'SunJavaUpdateSched'
                ValueName = 'SunJavaUpdateSched'
                KeyPath = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
                Command = 'jusched.exe'
                Policy = @(
                    [pscustomobject]@{
                        Path = 'HKLM:\SOFTWARE\WOW6432Node\JavaSoft\Java Update\Policy'
                        Name = 'EnableJavaUpdate'
                        Value = 0
                    }
                )
            }

            $result = Uninstall-BloatwareInstallation -Installation $installation
            $result.Action | Should -Be 'deaktiviert'
            $result.Message | Should -Match 'Autostart deaktiviert'
            Should -Invoke Remove-ItemProperty -Times 1 -Exactly -Scope It -ParameterFilter {
                $Path -eq 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run' -and $Name -eq 'SunJavaUpdateSched'
            }
            Should -Invoke New-ItemProperty -Times 1 -Exactly -Scope It -ParameterFilter {
                $Path -eq 'HKLM:\SOFTWARE\WOW6432Node\JavaSoft\Java Update\Policy' -and $Name -eq 'EnableJavaUpdate' -and $Value -eq 0 -and $PropertyType -eq 'DWord'
            }
        }

        It 'ist idempotent, wenn der Autostart-Eintrag bereits fehlt' {
            Mock Get-ItemProperty { $null }
            Mock Remove-ItemProperty { }
            Mock Test-Path { $true }
            Mock New-ItemProperty { }

            $installation = [pscustomobject]@{
                Type = 'Autostart'
                DisplayName = 'SunJavaUpdateSched'
                ValueName = 'SunJavaUpdateSched'
                KeyPath = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
                Command = 'jusched.exe'
                Policy = @(
                    [pscustomobject]@{
                        Path = 'HKLM:\SOFTWARE\WOW6432Node\JavaSoft\Java Update\Policy'
                        Name = 'EnableJavaUpdate'
                        Value = 0
                    }
                )
            }

            $result = Uninstall-BloatwareInstallation -Installation $installation
            $result.Action | Should -Be 'deaktiviert'
            $result.Message | Should -Match 'bereits nicht mehr'
            Should -Invoke Remove-ItemProperty -Times 0 -Exactly -Scope It
            Should -Invoke New-ItemProperty -Times 1 -Exactly -Scope It
        }
    }
}

Describe 'Disable-BloatwareAutostart (Unteroption entkoppelt)' {

    InModuleScope WinMaintenance {

        BeforeEach {
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Get-BloatwareDefinition {
                @(
                    [pscustomobject]@{ Name = 'Autostart-Test'; Type = 'Autostart'; Match = @('^Test$'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'Registry-Test'; Type = 'Registry'; Match = @('^Andere$'); Description = 'Test' }
                )
            }
            Mock Get-BloatwareInstallation {
                param($Definition)
                if ($Definition.Type -eq 'Autostart') {
                    [pscustomobject]@{ DefinitionName = 'Autostart-Test'; Type = 'Autostart'; DisplayName = 'Test'; ValueName = 'Test'; KeyPath = 'HKCU:\...' }
                }
            }
        }

        It 'deaktiviert ausschliesslich Autostart-Eintraege' {
            Mock Uninstall-BloatwareInstallation { [pscustomobject]@{ Action = 'deaktiviert'; Message = 'Test deaktiviert.' } }

            $result = Disable-BloatwareAutostart -LogPath 'C:\fake\step.log'

            $result.Disabled | Should -Be 1
            $result.Failed | Should -Be 0
            Should -Invoke Uninstall-BloatwareInstallation -Times 1 -Exactly -Scope It -ParameterFilter {
                $Installation.Type -eq 'Autostart'
            }
            Should -Invoke Write-MaintenanceLogOutput -Times 1 -Exactly -Scope It -ParameterFilter {
                $InputObject -like 'Bloatware-Autostarts: 1 deaktiviert, 0 fehlgeschlagen.*'
            }
        }

        It 'wirft, wenn ein Autostart-Eintrag nicht deaktiviert werden kann' {
            Mock Uninstall-BloatwareInstallation { throw 'Zugriff verweigert' }

            $thrown = $null
            try { Disable-BloatwareAutostart -LogPath 'C:\fake\step.log' } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Match 'Bloatware-Autostarts: 0 deaktiviert, 1 fehlgeschlagen'
        }

        It 'deaktiviert auch einen ueber die Autostart-Definition erkannten Dienst' {
            Mock Get-BloatwareDefinition {
                @([pscustomobject]@{ Name = 'JackettService'; Type = 'Autostart'; Match = @('JackettService\.exe'); Description = 'Test' })
            }
            Mock Get-BloatwareInstallation {
                [pscustomobject]@{
                    DefinitionName = 'JackettService'
                    Type = 'Service'
                    DisplayName = 'Jackett'
                    ServiceName = 'Jackett'
                    Status = 'Running'
                    StartMode = 'Manual'
                }
            }
            Mock Uninstall-BloatwareInstallation { [pscustomobject]@{ Action = 'deaktiviert'; Message = 'Jackett deaktiviert.' } }

            $result = Disable-BloatwareAutostart -LogPath 'C:\fake\step.log'

            $result.Disabled | Should -Be 1
            $result.Failed | Should -Be 0
            Should -Invoke Uninstall-BloatwareInstallation -Times 1 -Exactly -Scope It -ParameterFilter {
                $Installation.Type -eq 'Service' -and $Installation.ServiceName -eq 'Jackett'
            }
        }

        It 'bearbeitet mit -ExcludeName nur die ausgewaehlten Autostart-Eintraege' {
            Mock Get-BloatwareDefinition {
                @(
                    [pscustomobject]@{ Name = 'Autostart-Test'; Type = 'Autostart'; Match = @('^Test$'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'Autostart-Zweiter'; Type = 'Autostart'; Match = @('^Zweiter$'); Description = 'Test' },
                    [pscustomobject]@{ Name = 'Registry-Test'; Type = 'Registry'; Match = @('^Andere$'); Description = 'Test' }
                )
            }
            Mock Get-BloatwareInstallation {
                param($Definition)
                if ($Definition.Type -eq 'Autostart') {
                    [pscustomobject]@{ DefinitionName = $Definition.Name; Type = 'Autostart'; DisplayName = 'Test'; ValueName = 'Test'; KeyPath = 'HKCU:\...' }
                }
            }
            Mock Uninstall-BloatwareInstallation { [pscustomobject]@{ Action = 'deaktiviert'; Message = 'Test deaktiviert.' } }

            $result = Disable-BloatwareAutostart -LogPath 'C:\fake\step.log' -ExcludeName @('Autostart-Test')

            $result.Disabled | Should -Be 1
            $result.Failed | Should -Be 0
            Should -Invoke Uninstall-BloatwareInstallation -Times 1 -Exactly -Scope It -ParameterFilter {
                $Installation.DefinitionName -eq 'Autostart-Zweiter'
            }
        }
    }
}

Describe 'Bloatware-CBS-Schnellpruefung' {

    InModuleScope WinMaintenance {

        It 'leitet aus WordPad den Suchbegriff ab' {
            ConvertTo-BloatwareCbsToken -Name 'Microsoft.Windows.WordPad~~~~0.0.1.0' | Should -Be 'wordpad'
        }

        It 'leitet aus PowerShell 2.0 den Suchbegriff ab' {
            ConvertTo-BloatwareCbsToken -Name 'MicrosoftWindowsPowerShellV2Root' | Should -Be 'powershellv2'
            ConvertTo-BloatwareCbsToken -Name 'MicrosoftWindowsPowerShellV2' | Should -Be 'powershellv2'
        }

        It 'erkennt ein fehlendes CBS-Paket' {
            Test-BloatwareCbsPackagePresent -Names 'Microsoft.Windows.WordPad~~~~0.0.1.0' `
                -CbsPackageIndex @('microsoftwindowsnotepadfodpackage~31bf3856ad364e35') | Should -Be $false
        }

        It 'erkennt ein vorhandenes CBS-Paket' {
            Test-BloatwareCbsPackagePresent -Names 'Microsoft.Windows.WordPad~~~~0.0.1.0' `
                -CbsPackageIndex @('microsoftwindowswordpadfodpackage~31bf3856ad364e35') | Should -Be $true
        }

        It 'fragt bei leerem Index lieber DISM' {
            Test-BloatwareCbsPackagePresent -Names 'Microsoft.Windows.WordPad~~~~0.0.1.0' `
                -CbsPackageIndex @() | Should -Be $true
        }

        It 'ueberspringt die DISM-Abfrage, wenn kein CBS-Paket vorhanden ist' {
            Mock Get-WindowsCapability { throw 'DISM haette nicht aufgerufen werden duerfen.' }
            $definition = [pscustomobject]@{
                Name = 'WordPad'
                Type = 'Capability'
                Match = @('Microsoft.Windows.WordPad~~~~0.0.1.0')
                Description = 'Test'
            }
            $cache = [pscustomobject]@{
                Capabilities = $null
                OptionalFeatures = $null
                CbsPackages = @('microsoftwindowsnotepadfodpackage~31bf3856ad364e35')
            }

            $result = @(Get-BloatwareInstallation -Definition $definition -InventoryCache $cache)

            $result.Count | Should -Be 0
            Should -Invoke Get-WindowsCapability -Times 0 -Exactly
        }
    }
}

Describe 'Bloatware-OptionalFeature-Zustand (CIM)' {

    InModuleScope WinMaintenance {

        It 'bildet InstallState auf den Feature-Zustand ab' {
            Mock Get-CimInstance {
                @(
                    [pscustomobject]@{ Name = 'MicrosoftWindowsPowerShellV2Root'; InstallState = 1 },
                    [pscustomobject]@{ Name = 'AnderesFeature'; InstallState = 2 }
                )
            }

            $result = Get-BloatwareOptionalFeatureState -Names @('MicrosoftWindowsPowerShellV2Root', 'AnderesFeature', 'Fehlt')

            $result['MicrosoftWindowsPowerShellV2Root'] | Should -Be 'Enabled'
            $result['AnderesFeature'] | Should -Be 'Disabled'
            $result['Fehlt'] | Should -Be 'Absent'
            Should -Invoke Get-CimInstance -Times 1 -Exactly -Scope It
        }

        It 'fragt bereits gecachte Feature-Zustaende nicht erneut ab' {
            Mock Get-CimInstance {
                @([pscustomobject]@{ Name = 'MicrosoftWindowsPowerShellV2Root'; InstallState = 1 })
            }
            $cache = [pscustomobject]@{ OptionalFeatureStates = $null }

            $first = Get-BloatwareOptionalFeatureState -Names @('MicrosoftWindowsPowerShellV2Root') -InventoryCache $cache
            $second = Get-BloatwareOptionalFeatureState -Names @('MicrosoftWindowsPowerShellV2Root') -InventoryCache $cache

            $first['MicrosoftWindowsPowerShellV2Root'] | Should -Be 'Enabled'
            $second['MicrosoftWindowsPowerShellV2Root'] | Should -Be 'Enabled'
            Should -Invoke Get-CimInstance -Times 1 -Exactly -Scope It
        }

        It 'meldet $null und merkt sich den Ausfall, wenn CIM nicht antwortet' {
            Mock Get-CimInstance { throw 'CIM nicht verfuegbar' }
            $cache = [pscustomobject]@{ OptionalFeatureStates = $null }

            (Get-BloatwareOptionalFeatureState -Names @('MicrosoftWindowsPowerShellV2Root') -InventoryCache $cache) | Should -BeNullOrEmpty
            $cache.OptionalFeatureStates | Should -Be $false

            Mock Get-CimInstance { }
            (Get-BloatwareOptionalFeatureState -Names @('MicrosoftWindowsPowerShellV2Root') -InventoryCache $cache) | Should -BeNullOrEmpty
            Should -Invoke Get-CimInstance -Times 1 -Exactly -Scope It
        }

        It 'erkennt PowerShell 2.0 ueber den tatsaechlichen Feature-Zustand ohne DISM' {
            Mock Get-CimInstance { @() }
            Mock Get-WindowsOptionalFeature { throw 'DISM haette nicht aufgerufen werden duerfen.' }
            Mock Test-BloatwareCbsPackagePresent { $true }
            $definition = [pscustomobject]@{
                Name = 'Windows PowerShell 2.0'
                Type = 'OptionalFeature'
                Match = @('MicrosoftWindowsPowerShellV2Root', 'MicrosoftWindowsPowerShellV2')
                Description = 'Test'
            }
            $cache = [pscustomobject]@{
                Capabilities = $null
                OptionalFeatures = $null
                OptionalFeatureStates = $null
                CbsPackages = @('microsoftwindowspowershellv2clientpackage~31bf3856ad364e35')
            }

            $result = @(Get-BloatwareInstallation -Definition $definition -InventoryCache $cache)

            $result.Count | Should -Be 0
            Should -Invoke Get-WindowsOptionalFeature -Times 0 -Exactly -Scope It
            $cache.OptionalFeatureStates['MicrosoftWindowsPowerShellV2Root'] | Should -Be 'Absent'
        }

        It 'meldet ein per CIM als Enabled erkanntes Feature' {
            Mock Get-CimInstance {
                @([pscustomobject]@{ Name = 'MicrosoftWindowsPowerShellV2Root'; InstallState = 1 })
            }
            Mock Get-WindowsOptionalFeature { throw 'DISM haette nicht aufgerufen werden duerfen.' }
            $definition = [pscustomobject]@{
                Name = 'Windows PowerShell 2.0'
                Type = 'OptionalFeature'
                Match = @('MicrosoftWindowsPowerShellV2Root')
                Description = 'Test'
            }

            $result = @(Get-BloatwareInstallation -Definition $definition)

            $result.Count | Should -Be 1
            $result[0].FeatureName | Should -Be 'MicrosoftWindowsPowerShellV2Root'
            $result[0].State | Should -Be 'Enabled'
            Should -Invoke Get-WindowsOptionalFeature -Times 0 -Exactly -Scope It
        }
    }
}

Describe 'Get-BloatwareDefinition (Liste)' {

    InModuleScope WinMaintenance {

        It 'enthaelt die abgekuendigten Microsoft-Komponenten' {
            $definitions = @(Get-BloatwareDefinition)
            $byName = @{}
            foreach ($definition in $definitions) {
                $byName[$definition.Name] = $definition
            }

            foreach ($expected in @(
                    'Microsoft 365 Companions',
                    'Cortana',
                    'Teams (classic)',
                    'Teams Machine-Wide Installer',
                    'Windows Subsystem for Android',
                    'Amazon Appstore',
                    'Skype',
                    'Xbox Console Companion',
                    'WordPad',
                    'Windows PowerShell 2.0')) {
                $byName.ContainsKey($expected) | Should -Be $true
            }

            $byName['Microsoft 365 Companions'].Type | Should -Be 'Appx'
            $byName['Microsoft 365 Companions'].AllUsers | Should -Be $true
            $byName['Microsoft 365 Companions'].InventoryKey | Should -Match 'Microsoft\.M365Companions'
            $byName['Teams (classic)'].Match | Should -Contain 'MicrosoftTeams'
            $byName['Teams (classic)'].Match | Should -Not -Contain 'MSTeams'
            $byName['Xbox Console Companion'].Match | Should -Contain 'Microsoft.XboxApp'
            $byName['Xbox'].Match | Should -Not -Contain 'Microsoft.XboxApp'
            $byName['WordPad'].Type | Should -Be 'Capability'
            $byName['Windows PowerShell 2.0'].Type | Should -Be 'OptionalFeature'

            $byName.ContainsKey('JackettService') | Should -Be $true
            $byName['JackettService'].Type | Should -Be 'Autostart'
            $byName['JackettService'].Match | Should -Contain 'JackettService\.exe'
            $byName['JackettService'].ServiceName | Should -Be 'Jackett'
            $byName['JackettService'].ServiceImageMatch | Should -Be 'JackettService\.exe'
            $byName['Java Auto Updater (jusched)'].Type | Should -Be 'Autostart'
        }
    }
}
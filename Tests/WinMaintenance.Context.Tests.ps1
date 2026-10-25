# Pester-Tests fuer die Rechtekontexte von Chocolatey und Conda.
# Geschrieben fuer Pester 3.4. Bei Umstieg auf Pester 5 muss die
# Assertion-Syntax auf "Should -Be" angepasst werden.
#
# Ausfuehren:  Invoke-Pester -Path .\Tests
#
# Choco muss erhoeht laufen, Conda ausschliesslich im Benutzerkontext.
# Die Tests pruefen die Verzweigung, nicht die echte UAC-/Task-Scheduler-
# Ausfuehrung (diese wird separat verifiziert).

$repoRoot = Split-Path -Parent $PSScriptRoot
$moduleRoot = Join-Path $repoRoot 'WinMaintenance'
$manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

Import-Module $manifest -Force

Describe 'Test-IsElevated / Test-IsUnelevated' {

    InModuleScope WinMaintenance {

        It 'Test-IsUnelevated ist die Umkehrung von Test-IsElevated (erhoeht)' {
            Mock Test-IsElevated { $true }
            (Test-IsUnelevated) | Should Be $false
        }

        It 'Test-IsUnelevated ist die Umkehrung von Test-IsElevated (nicht erhoeht)' {
            Mock Test-IsElevated { $false }
            (Test-IsUnelevated) | Should Be $true
        }
    }
}

Describe 'Update-ChocolateyPackage (Rechtekontext)' {

    InModuleScope WinMaintenance {

        function choco {
            param()
            $global:LASTEXITCODE = 0
            Write-Verbose 'Test-Stub choco'
        }

        It 'fuehrt choco direkt aus, wenn der Prozess erhoeht ist' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'choco'; CommandType = [System.Management.Automation.CommandTypes]::Application; Source = 'C:\fake\choco.exe' } } -ParameterFilter { $Name -eq 'choco' }
            Mock Test-IsElevated { $true }
            Mock Invoke-ElevatedCommand { 0 }
            Mock choco { $global:LASTEXITCODE = 0; 'Mock: choco upgrade' }
            $script:MaintenanceForceCurrentContext = $false

            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $logPath | Out-Null
            $script:MaintenanceLogPath = $logPath

            try {
                Update-ChocolateyPackage

                Assert-MockCalled choco -Times 1 -Exactly
                Assert-MockCalled Invoke-ElevatedCommand -Times 0 -Exactly
                (Test-Path (Join-Path $logPath 'choco_upgrade.log')) | Should Be $true
            }
            finally {
                Remove-Item -LiteralPath $logPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erhoeht choco, wenn der Prozess nicht erhoeht ist' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'choco'; CommandType = [System.Management.Automation.CommandTypes]::Application; Source = 'C:\fake\choco.exe' } } -ParameterFilter { $Name -eq 'choco' }
            Mock Test-IsElevated { $false }
            Mock Invoke-ElevatedCommand { 0 }
            Mock choco { $global:LASTEXITCODE = 0; 'Mock: choco upgrade' }
            $script:MaintenanceForceCurrentContext = $false

            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $logPath | Out-Null
            $script:MaintenanceLogPath = $logPath

            try {
                Update-ChocolateyPackage

                Assert-MockCalled Invoke-ElevatedCommand -Times 1 -Exactly -ParameterFilter {
                    $FilePath -eq 'C:\fake\choco.exe' -and $ArgumentList -contains 'upgrade'
                }
                # Kein direkter Aufruf: choco haette das Log selbst geschrieben.
                (Test-Path (Join-Path $logPath 'choco_upgrade.log')) | Should Be $false
            }
            finally {
                Remove-Item -LiteralPath $logPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt choco mit Warnung 9610, wenn es nicht gefunden wird' {
            Mock Write-EventLog { }
            Mock Get-Command { $null } -ParameterFilter { $Name -eq 'choco' }
            Mock choco { $global:LASTEXITCODE = 0; 'Mock: choco upgrade' }
            $script:MaintenanceForceCurrentContext = $false

            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $logPath | Out-Null
            $script:MaintenanceLogPath = $logPath

            try {
                { Update-ChocolateyPackage -WarningAction SilentlyContinue } | Should Not Throw

                (Test-Path (Join-Path $logPath 'choco_upgrade.log')) | Should Be $false
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 9610 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $logPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wirft bei einem Exit-Code ungleich 0' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'choco'; CommandType = [System.Management.Automation.CommandTypes]::Application; Source = 'C:\fake\choco.exe' } } -ParameterFilter { $Name -eq 'choco' }
            Mock Test-IsElevated { $true }
            Mock choco { $global:LASTEXITCODE = 1; 'Mock: choco upgrade' }
            $script:MaintenanceForceCurrentContext = $false

            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $logPath | Out-Null
            $script:MaintenanceLogPath = $logPath

            try {
                { Update-ChocolateyPackage } | Should Throw
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 9600 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error
                }
            }
            finally {
                Remove-Item -LiteralPath $logPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-CondaPackage (Rechtekontext)' {

    InModuleScope WinMaintenance {

        function conda {
            param()
            $global:LASTEXITCODE = 0
            Write-Verbose 'Test-Stub conda'
        }

        It 'fuehrt conda direkt aus, wenn der Prozess nicht erhoeht ist' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'conda'; CommandType = [System.Management.Automation.CommandTypes]::Application; Source = 'C:\fake\conda.exe' } } -ParameterFilter { $Name -eq 'conda' }
            Mock Test-IsUnelevated { $true }
            Mock Invoke-UnelevatedCommand { 0 }
            Mock conda { $global:LASTEXITCODE = 0; 'Mock: conda update' }
            $script:MaintenanceForceCurrentContext = $false

            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $logPath | Out-Null
            $script:MaintenanceLogPath = $logPath

            try {
                Update-CondaPackage

                Assert-MockCalled conda -Times 1 -Exactly
                Assert-MockCalled Invoke-UnelevatedCommand -Times 0 -Exactly
                (Test-Path (Join-Path $logPath 'conda_update.log')) | Should Be $true
            }
            finally {
                Remove-Item -LiteralPath $logPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'de-eleviert conda, wenn der Prozess erhoeht ist' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'conda'; CommandType = [System.Management.Automation.CommandTypes]::Application; Source = 'C:\fake\conda.exe' } } -ParameterFilter { $Name -eq 'conda' }
            Mock Test-IsUnelevated { $false }
            Mock Invoke-UnelevatedCommand { 0 }
            Mock conda { $global:LASTEXITCODE = 0; 'Mock: conda update' }
            $script:MaintenanceForceCurrentContext = $false

            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $logPath | Out-Null
            $script:MaintenanceLogPath = $logPath

            try {
                Update-CondaPackage

                Assert-MockCalled Invoke-UnelevatedCommand -Times 1 -Exactly -ParameterFilter {
                    $FilePath -eq 'C:\fake\conda.exe' -and $ArgumentList -contains 'update'
                }
                # Kein direkter Aufruf: conda haette das Log selbst geschrieben.
                (Test-Path (Join-Path $logPath 'conda_update.log')) | Should Be $false
            }
            finally {
                Remove-Item -LiteralPath $logPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt conda mit Warnung 9710, wenn es nicht gefunden wird' {
            Mock Write-EventLog { }
            Mock Get-Command { $null } -ParameterFilter { $Name -eq 'conda' }
            Mock conda { $global:LASTEXITCODE = 0; 'Mock: conda update' }
            $script:MaintenanceForceCurrentContext = $false

            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $logPath | Out-Null
            $script:MaintenanceLogPath = $logPath

            try {
                { Update-CondaPackage -WarningAction SilentlyContinue } | Should Not Throw

                (Test-Path (Join-Path $logPath 'conda_update.log')) | Should Be $false
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 9710 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $logPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wirft bei einem Exit-Code ungleich 0' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'conda'; CommandType = [System.Management.Automation.CommandTypes]::Application; Source = 'C:\fake\conda.exe' } } -ParameterFilter { $Name -eq 'conda' }
            Mock Test-IsUnelevated { $true }
            Mock conda { $global:LASTEXITCODE = 2; 'Mock: conda update' }
            $script:MaintenanceForceCurrentContext = $false

            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $logPath | Out-Null
            $script:MaintenanceLogPath = $logPath

            try {
                { Update-CondaPackage } | Should Throw
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 9700 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error
                }
            }
            finally {
                Remove-Item -LiteralPath $logPath -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

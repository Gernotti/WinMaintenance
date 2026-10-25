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

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-ChocolateyPackage

                Assert-MockCalled choco -Times 1 -Exactly
                Assert-MockCalled Invoke-ElevatedCommand -Times 0 -Exactly
                (Test-Path -LiteralPath $logFile) | Should Be $true
                (Get-Content -LiteralPath $logFile -Raw) | Should Match 'Mock: choco upgrade'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'erhoeht choco, wenn der Prozess nicht erhoeht ist' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'choco'; CommandType = [System.Management.Automation.CommandTypes]::Application; Source = 'C:\fake\choco.exe' } } -ParameterFilter { $Name -eq 'choco' }
            Mock Test-IsElevated { $false }
            Mock Invoke-ElevatedCommand { 0 }
            Mock choco { $global:LASTEXITCODE = 0; 'Mock: choco upgrade' }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-ChocolateyPackage

                Assert-MockCalled Invoke-ElevatedCommand -Times 1 -Exactly -ParameterFilter {
                    $FilePath -eq 'C:\fake\choco.exe' -and $ArgumentList -contains 'upgrade'
                }
                # Abschnittsueberschrift wird geschrieben, die Befehlsausgabe nicht.
                (Get-Content -LiteralPath $logFile -Raw) | Should Match 'Chocolatey Upgrade'
                (Get-Content -LiteralPath $logFile -Raw) | Should Not Match 'Mock: choco upgrade'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt choco mit Warnung 9610, wenn es nicht gefunden wird' {
            Mock Write-EventLog { }
            Mock Get-Command { $null } -ParameterFilter { $Name -eq 'choco' }
            Mock choco { $global:LASTEXITCODE = 0; 'Mock: choco upgrade' }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-ChocolateyPackage -WarningAction SilentlyContinue } | Should Not Throw

                (Test-Path -LiteralPath $logFile) | Should Be $false
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 9610 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wirft bei einem Exit-Code ungleich 0' {
            Mock Write-EventLog { }
            Mock Get-Command { [pscustomobject]@{ Name = 'choco'; CommandType = [System.Management.Automation.CommandTypes]::Application; Source = 'C:\fake\choco.exe' } } -ParameterFilter { $Name -eq 'choco' }
            Mock Test-IsElevated { $true }
            Mock choco { $global:LASTEXITCODE = 1; 'Mock: choco upgrade' }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-ChocolateyPackage } | Should Throw
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 9600 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Resolve-CondaExecutable' {

    InModuleScope WinMaintenance {

        It 'bevorzugt den expliziten CondaRoot' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conda_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path (Join-Path $root 'Scripts') -Force | Out-Null
            $exe = Join-Path $root 'Scripts\conda.exe'
            Set-Content -LiteralPath $exe -Value '' -Encoding Ascii

            try {
                (Resolve-CondaExecutable -CondaRoot $root) | Should Be $exe
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'nutzt CONDA_EXE, wenn gesetzt' {
            $exe = Join-Path ([IO.Path]::GetTempPath()) ('conda_' + [guid]::NewGuid().ToString('N') + '.exe')
            Set-Content -LiteralPath $exe -Value '' -Encoding Ascii
            $oldCondaExe = $env:CONDA_EXE
            $oldCondaRoot = $env:_CONDA_ROOT
            $env:CONDA_EXE = $exe
            $env:_CONDA_ROOT = $null

            try {
                (Resolve-CondaExecutable) | Should Be $exe
            }
            finally {
                $env:CONDA_EXE = $oldCondaExe
                $env:_CONDA_ROOT = $oldCondaRoot
                Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
            }
        }

        It 'nutzt _CONDA_ROOT, wenn CONDA_EXE nicht gesetzt ist' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conda_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path (Join-Path $root 'Scripts') -Force | Out-Null
            $exe = Join-Path $root 'Scripts\conda.exe'
            Set-Content -LiteralPath $exe -Value '' -Encoding Ascii
            $oldCondaExe = $env:CONDA_EXE
            $oldCondaRoot = $env:_CONDA_ROOT
            $env:CONDA_EXE = $null
            $env:_CONDA_ROOT = $root

            try {
                (Resolve-CondaExecutable) | Should Be $exe
            }
            finally {
                $env:CONDA_EXE = $oldCondaExe
                $env:_CONDA_ROOT = $oldCondaRoot
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-CondaPackage (Rechtekontext)' {

    InModuleScope WinMaintenance {

        It 'fuehrt conda direkt aus, wenn der Prozess nicht erhoeht ist' {
            Mock Write-EventLog { }
            Mock Test-IsUnelevated { $true }
            Mock Invoke-UnelevatedCommand { 0 }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $condaMock = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conda_' + [guid]::NewGuid().ToString('N') + '.cmd')
            Set-Content -LiteralPath $condaMock -Value "@echo off`r`necho Mock: conda update`r`nexit /b 0" -Encoding Ascii
            Mock Resolve-CondaExecutable { $condaMock }
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CondaPackage

                (Test-Path -LiteralPath $logFile) | Should Be $true
                (Get-Content -LiteralPath $logFile -Raw) | Should Match 'Mock: conda update'
                Assert-MockCalled Invoke-UnelevatedCommand -Times 0 -Exactly
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $condaMock -Force -ErrorAction SilentlyContinue
            }
        }

        It 'de-eleviert conda, wenn der Prozess erhoeht ist' {
            Mock Write-EventLog { }
            Mock Test-IsUnelevated { $false }
            Mock Invoke-UnelevatedCommand { 0 }
            Mock Resolve-CondaExecutable { 'C:\fake\conda.exe' }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Update-CondaPackage

                Assert-MockCalled Invoke-UnelevatedCommand -Times 1 -Exactly -ParameterFilter {
                    $FilePath -eq 'C:\fake\conda.exe' -and $ArgumentList -contains 'update'
                }
                # Abschnittsueberschrift wird geschrieben, die Befehlsausgabe nicht.
                (Get-Content -LiteralPath $logFile -Raw) | Should Match 'Conda Update'
                (Get-Content -LiteralPath $logFile -Raw) | Should Not Match 'Mock: conda update'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt conda mit Warnung 9710, wenn es nicht gefunden wird' {
            Mock Write-EventLog { }
            Mock Resolve-CondaExecutable { $null }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-CondaPackage -WarningAction SilentlyContinue } | Should Not Throw

                (Test-Path -LiteralPath $logFile) | Should Be $false
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 9710 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'wirft bei einem Exit-Code ungleich 0' {
            Mock Write-EventLog { }
            Mock Test-IsUnelevated { $true }
            $script:MaintenanceForceCurrentContext = $false

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $condaMock = Join-Path ([IO.Path]::GetTempPath()) ('wmint_conda_' + [guid]::NewGuid().ToString('N') + '.cmd')
            Set-Content -LiteralPath $condaMock -Value "@echo off`r`nexit /b 2" -Encoding Ascii
            Mock Resolve-CondaExecutable { $condaMock }
            $script:MaintenanceLogFile = $logFile

            try {
                { Update-CondaPackage } | Should Throw
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 9700 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $condaMock -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-StoreApplication (LogPath)' {

    InModuleScope WinMaintenance {

        function winget {
            param()
            $global:LASTEXITCODE = 0
            Write-Verbose 'Test-Stub winget'
        }

        It 'schreibt die Ausgabe an den angegebenen LogPath' {
            Mock Write-EventLog { }
            Mock winget { $global:LASTEXITCODE = 0; 'Mock: winget upgrade' }

            $logPath = Join-Path ([IO.Path]::GetTempPath()) ('wmint_store_' + [guid]::NewGuid().ToString('N') + '.log')

            try {
                Update-StoreApplication -LogPath $logPath

                (Test-Path -LiteralPath $logPath) | Should Be $true
                (Get-Content -LiteralPath $logPath -Raw) | Should Match 'Mock: winget upgrade'
            }
            finally {
                Remove-Item -LiteralPath $logPath -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Stop-WindowsMaintenance (Elapsed)' {

    InModuleScope WinMaintenance {

        It 'nutzt die uebergebene Dauer und schreibt EventID 1999' {
            Mock Write-EventLog { }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_stop_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                $summary = Stop-WindowsMaintenance -Elapsed ([TimeSpan]::FromMinutes(5)) -ExitCode 3

                $summary | Should Match '00:05:00'
                $summary | Should Match 'ExitCode=3'
                (Get-Content -LiteralPath $logFile -Raw) | Should Match 'ExitCode=3'
                Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
                    $EventId -eq 1999 -and $Message -eq $summary
                }
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

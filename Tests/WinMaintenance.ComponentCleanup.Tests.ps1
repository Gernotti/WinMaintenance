# Pester-Tests fuer Invoke-ComponentStoreCleanup.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

Describe 'Invoke-ComponentStoreCleanup' {

    InModuleScope WinMaintenance {

        BeforeEach {
            Mock Start-MaintenanceStep { [System.Diagnostics.Stopwatch]::StartNew() }
            Mock Complete-MaintenanceStep { }
            Mock Write-MaintenanceLogSection { }
            Mock Write-MaintenanceLogOutput { }
            Mock Write-MaintenanceEvent { }
            Mock Write-MaintenanceStepOutcome { }
            Mock Resolve-SystemToolPath { 'DISM.exe' }
        }

        It 'ruft DISM mit StartComponentCleanup auf und meldet Erfolg' {
            Mock Write-NativeCommandOutput { @('The operation completed successfully.') }
            $global:LASTEXITCODE = 0

            Invoke-ComponentStoreCleanup

            Should -Invoke Write-NativeCommandOutput -Times 1 -Exactly -ParameterFilter {
                $FilePath -eq 'DISM.exe' -and
                ($ArgumentList -join ' ') -eq '/Online /Cleanup-Image /StartComponentCleanup'
            }
            Should -Invoke Complete-MaintenanceStep -Times 1 -Exactly
            Should -Invoke Write-MaintenanceEvent -Times 0 -Exactly
        }

        It 'scheitert bei einem Exit-Code ungleich 0' {
            Mock Write-NativeCommandOutput { @('Fehler: 0x800f0806') }
            $global:LASTEXITCODE = 1

            { Invoke-ComponentStoreCleanup } | Should -Throw

            Should -Invoke Write-MaintenanceEvent -Times 1 -Exactly -ParameterFilter {
                $EventID -eq 10806
            }
            Should -Invoke Complete-MaintenanceStep -Times 0 -Exactly
        }
    }
}

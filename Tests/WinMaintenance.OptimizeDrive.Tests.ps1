# Pester-Tests fuer Optimize-Drive (Dateisystem- und Medientyp-Whitelist).
# Geschrieben fuer Pester 3.4. Bei Umstieg auf Pester 5 muss die
# Assertion-Syntax auf "Should -Be" angepasst werden.
#
# Ausfuehren:  Invoke-Pester -Path .\Tests
#
# Geprueft wird:
# - HDD (NTFS) wird mit '/D' defragmentiert, Abschnitt in der Tageslogdatei
# - SSD (NTFS/exFAT) erhaelt einen Retrim mit '/L', Abschnitt in der Tageslogdatei
# - fremde Dateisysteme (z. B. ext4) werden ohne Tool-Aufruf uebersprungen
# - unklare Medientypen (z. B. Unspecified) werden uebersprungen
#
# Pester 3.4 behaelt Mocks innerhalb eines Describe-Blocks bei. Die
# Zaehlungen werden daher ueber das jeweilige Volume eindeutig gefiltert.

$repoRoot = Split-Path -Parent $PSScriptRoot
$moduleRoot = Join-Path $repoRoot 'WinMaintenance'
$manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

Import-Module $manifest -Force

Describe 'Optimize-Drive (Dateisystem- und Medientyp-Whitelist)' {

    InModuleScope WinMaintenance {

        # defrag.exe durch eine testbare Funktion ersetzen, damit Mock greift
        # und die Argumente geprueft werden koennen.
        function defrag {
            param(
                [string]$Volume,
                [string]$Operation,
                [string]$VerboseSwitch
            )
            Write-Verbose "Test-Stub: $Volume $Operation $VerboseSwitch"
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

                Assert-MockCalled defrag -Times 1 -Exactly -ParameterFilter {
                    $Volume -eq 'C:' -and $Operation -eq '/D'
                }
                (Get-Content -LiteralPath $logFile -Raw) | Should Match 'Defragmentierung: C: \(HDD\)'
                (Get-Content -LiteralPath $logFile -Raw) | Should Match 'Mock: defrag'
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

                Assert-MockCalled defrag -Times 1 -Exactly -ParameterFilter {
                    $Volume -eq 'C:' -and $Operation -eq '/L'
                }
                (Get-Content -LiteralPath $logFile -Raw) | Should Match 'Retrim: C: \(SSD\)'
                (Get-Content -LiteralPath $logFile -Raw) | Should Match 'Mock: defrag'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'verarbeitet exFAT-Volumes (Whitelist) mit Retrim auf SSD' {
            Mock Write-EventLog { }
            Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'D'; DriveType = 'Fixed'; FileSystem = 'exFAT' } }
            Mock Get-DiskMediaType { 'SSD' }
            Mock defrag { 'Mock: defrag' }

            $logFile = Join-Path ([IO.Path]::GetTempPath()) ('wmint_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:MaintenanceLogFile = $logFile

            try {
                Optimize-Drive

                Assert-MockCalled defrag -Times 1 -Exactly -ParameterFilter {
                    $Volume -eq 'D:' -and $Operation -eq '/L'
                }
                (Get-Content -LiteralPath $logFile -Raw) | Should Match 'Retrim: D: \(SSD\)'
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
                { Optimize-Drive } | Should Not Throw
                Assert-MockCalled defrag -Times 0 -Exactly -ParameterFilter { $Volume -eq 'E:' }
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should Match "Dateisystem 'ext4'.*nicht unterstuetzt"
                $content | Should Match '=== Defragmentierung erledigt nach'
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
                { Optimize-Drive } | Should Not Throw
                Assert-MockCalled defrag -Times 0 -Exactly -ParameterFilter { $Volume -eq 'F:' }
                $content = Get-Content -LiteralPath $logFile -Raw
                $content | Should Match 'nicht eindeutig'
                $content | Should Match '=== Defragmentierung erledigt nach'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

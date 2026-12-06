# Unit-Tests für Store-fremde Anwendungen (Get-StoreExternalApplicationName,
# Test-IsUnderProgramFilesRoot, Get-StoreExternalApplicationPlan,
# Update-StoreExternalApplication), kompatibel mit Pester 6 unter
# Windows PowerShell 5.1 und PowerShell 7. Store-CLI, winget, Registrierung,
# UAC und Ereignisprotokoll werden simuliert.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Get-StoreExternalApplicationName' {
    InModuleScope WinMaintenance {
        BeforeAll {
            function Get-StoreExternalFixture {
                $esc = [char]27
                return @"
Checking for updates…

$esc[38;5;8m── $esc[0m$esc[38;5;69mUpdates available (1 found)$esc[0m$esc[38;5;8m ─────────────────────────────────────────────────$esc[0m

$esc[38;5;189mExternal application updates available$esc[0m
$esc[38;5;8mThese applications must be updated manually.$esc[0m
$esc[38;5;238m┌───────────┬────────────────┬─────────┬────────────┐$esc[0m
$esc[38;5;238m│$esc[0m $esc[38;5;189mName$esc[0m      $esc[38;5;238m│$esc[0m $esc[38;5;189mPublisher$esc[0m      $esc[38;5;238m│$esc[0m $esc[38;5;189mVersion$esc[0m $esc[38;5;238m│$esc[0m $esc[38;5;189mDate$esc[0m       $esc[38;5;238m│$esc[0m
$esc[38;5;238m├───────────┼────────────────┼─────────┼────────────┤$esc[0m
$esc[38;5;238m│$esc[0m KeePassXC $esc[38;5;238m│$esc[0m KeePassXC Team $esc[38;5;238m│$esc[0m 2.7.12  $esc[38;5;238m│$esc[0m 2026-11-10 $esc[38;5;238m│$esc[0m
$esc[38;5;238m└───────────┴────────────────┴─────────┴────────────┘$esc[0m
"@
            }
        }

        It 'liest den Namen aus der Tabelle und ueberspringt die Kopfzeile' {
            $names = @(Get-StoreExternalApplicationName -Output (Get-StoreExternalFixture))
            $names.Count | Should -Be 1
            $names[0] | Should -Be 'KeePassXC'
        }

        It 'liefert mehrere Namen in Tabellenreihenfolge' {
            $output = (Get-StoreExternalFixture) -replace '└', "│ Foo App │ Bar │ 1.0 │ 2026-11-10 │`n└"
            $names = @(Get-StoreExternalApplicationName -Output $output)
            ($names -join ',') | Should -Be 'KeePassXC,Foo App'
        }

        It 'liefert eine leere Liste ohne Abschnitt "External application updates"' {
            $names = @(Get-StoreExternalApplicationName -Output "Updates available (1 found)`r`nStore-managed updates available")
            $names.Count | Should -Be 0
        }

        It 'liefert eine leere Liste bei keiner Ausgabe' {
            $names = @(Get-StoreExternalApplicationName -Output '')
            $names.Count | Should -Be 0
        }
    }
}

Describe 'Test-IsUnderProgramFilesRoot' {
    InModuleScope WinMaintenance {
        It 'erkennt Pfade unterhalb von Program Files' {
            Test-IsUnderProgramFilesRoot -Path (Join-Path $env:ProgramFiles 'KeePassXC') | Should -Be $true
        }

        It 'erkennt Pfade unterhalb von Program Files (x86)' {
            Test-IsUnderProgramFilesRoot -Path (Join-Path ${env:ProgramFiles(x86)} 'Beispiel') | Should -Be $true
        }

        It 'ignoriert Gross-/Kleinschreibung und abschliessende Backslashes' {
            Test-IsUnderProgramFilesRoot -Path ((Join-Path $env:ProgramFiles 'KeePassXC').ToUpperInvariant() + '\') | Should -Be $true
        }

        It 'lehnt Benutzerpfade und fremde Ordner ab' {
            Test-IsUnderProgramFilesRoot -Path 'C:\Programs\KeePassXC' | Should -Be $false
            Test-IsUnderProgramFilesRoot -Path (Join-Path $env:LOCALAPPDATA 'Programs\App') | Should -Be $false
        }

        It 'lehnt den Wurzelordner selbst und leere Pfade ab' {
            Test-IsUnderProgramFilesRoot -Path $env:ProgramFiles | Should -Be $false
            Test-IsUnderProgramFilesRoot -Path '' | Should -Be $false
        }
    }
}

Describe 'Get-InstalledApplicationEntry (echte Registrierung)' {
    InModuleScope WinMaintenance {
        # Regression: Das Modul laeuft mit Set-StrictMode -Version Latest.
        # Uninstall-Schluessel ohne DisplayName-Wert duerfen keine Exception
        # ausloesen (Passierte im Live-Lauf 2026-11-11, Event 9911).
        It 'uebersteht Uninstall-Schluessel ohne DisplayName ohne Exception' {
            $entries = $null
            $thrown = $null
            try { $entries = @(Get-InstalledApplicationEntry -DisplayName 'WinMaintenance-Test-Nicht-Vorhanden') } catch { $thrown = $_.Exception.Message }
            $thrown | Should -Be $null
            $entries.Count | Should -Be 0
        }

        It 'findet einen realen Eintrag mit Version und Installationsort' {
            $props = @(Get-ItemProperty -Path 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue)
            $candidates = @($props | Where-Object { $_.PSObject.Properties['DisplayName'] -and -not [string]::IsNullOrWhiteSpace($_.DisplayName) -and $_.PSObject.Properties['InstallLocation'] -and -not [string]::IsNullOrWhiteSpace($_.InstallLocation) })
            if ($candidates.Count -eq 0) { return }
            $sample = $candidates[0]
            $entries = @(Get-InstalledApplicationEntry -DisplayName $sample.DisplayName)
            $expectedLocation = ([string]$sample.InstallLocation).TrimEnd('\')
            $matched = @($entries | Where-Object { $_.InstallLocation -eq $expectedLocation })
            ($matched.Count -ge 1) | Should -Be $true
        }
    }
}

Describe 'Get-InstalledApplicationEntry (Duplikate)' {
    InModuleScope WinMaintenance {
        It 'liefert bei mehreren Eintraegen die hoechste Version' {
            Mock Get-ItemProperty {
                @(
                    [pscustomobject]@{ DisplayName = 'KeePassXC'; DisplayVersion = '2.7.9'; InstallLocation = 'C:\Program Files\KeePassXC' },
                    [pscustomobject]@{ DisplayName = 'KeePassXC'; DisplayVersion = '2.7.12'; InstallLocation = 'C:\Program Files\KeePassXC' }
                )
            }

            $entries = @(Get-InstalledApplicationEntry -DisplayName 'KeePassXC')
            $entries.Count | Should -Be 1
            $entries[0].DisplayVersion | Should -Be '2.7.12'
        }
    }
}

Describe 'Store-fremde Anwendungen (Plan und Ausfuehrung)' {
    AfterEach {
        InModuleScope WinMaintenance {
            Remove-Item -LiteralPath $script:ExternalTestLog -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $script:ExternalPlanFile -Force -ErrorAction SilentlyContinue
        }
    }

    InModuleScope WinMaintenance {
        BeforeAll {
            function Get-ExternalStoreOutputSample {
                param([string]$Name = 'KeePassXC')
                return @"
External application updates available
┌───────────┬────────────────┬─────────┬────────────┐
│ Name      │ Publisher      │ Version │ Date       │
├───────────┼────────────────┼─────────┼────────────┤
│ $Name │ Team           │ 2.7.12  │ 2026-11-10 │
└───────────┴────────────────┴─────────┴────────────┘
"@
            }

            function Invoke-WingetStub {
                $script:ExternalWingetCalls.Add(@($args)) | Out-Null
                $global:LASTEXITCODE = $script:ExternalWingetExitCode
            }

            function Initialize-ExternalTest {
                param(
                    [string]$Location = (Join-Path $env:ProgramFiles 'KeePassXC'),
                    [string]$AfterLocation = (Join-Path $env:ProgramFiles 'KeePassXC'),
                    [string]$AfterVersion = '2.8.0',
                    [string]$Name = 'KeePassXC',
                    [int]$WingetExitCode = 0
                )
                $script:ExternalTestLog = Join-Path $env:TEMP ('wm_external_' + [guid]::NewGuid().ToString('N') + '.log')
                $script:ExternalPlanFile = Join-Path $env:TEMP ('wm_plan_' + [guid]::NewGuid().ToString('N') + '.txt')
                $script:ExternalWingetCalls = New-Object System.Collections.ArrayList
                $script:ExternalEntryCalls = 0
                $script:ExternalStoreCalls = 0
                $script:ExternalEvents = New-Object System.Collections.ArrayList
                $script:ExternalStoreOutput = Get-ExternalStoreOutputSample -Name $Name
                $script:ExternalLocation = $Location
                $script:ExternalAfterLocation = $AfterLocation
                $script:ExternalAfterVersion = $AfterVersion
                $script:ExternalWingetExitCode = $WingetExitCode
            }

            function Write-ExternalPlan {
                param([string[]]$Names = @('KeePassXC'))
                [IO.File]::WriteAllLines($script:ExternalPlanFile, [string[]]$Names, (New-Object Text.UTF8Encoding $true))
            }
        }

        It 'Plan: schreibt die Namen aus der Store-Suche' {
            Initialize-ExternalTest
            Mock Get-Command { [pscustomobject]@{ CommandType = 'Application'; Source = 'C:\store.exe'; Name = 'store.exe' } } -ParameterFilter { $Name -eq 'store.exe' }
            Mock Invoke-StoreCliCommand { $script:ExternalStoreCalls++; [pscustomobject]@{ ExitCode = 0; Output = $script:ExternalStoreOutput } }

            Get-StoreExternalApplicationPlan -OutputPath $script:ExternalPlanFile -LogPath $script:ExternalTestLog

            $script:ExternalStoreCalls | Should -Be 1
            ([IO.File]::ReadAllLines($script:ExternalPlanFile) -join ',') | Should -Be 'KeePassXC'
        }

        It 'Plan: schreibt einen leeren Plan und warnt, wenn store.exe fehlt' {
            Initialize-ExternalTest
            Mock Get-Command { $null } -ParameterFilter { $Name -eq 'store.exe' }
            Mock Invoke-StoreCliCommand { $script:ExternalStoreCalls++; throw 'darf nicht aufgerufen werden' }
            Mock Write-MaintenanceEvent { $script:ExternalEvents.Add($Message) | Out-Null }

            Get-StoreExternalApplicationPlan -OutputPath $script:ExternalPlanFile -LogPath $script:ExternalTestLog

            $script:ExternalStoreCalls | Should -Be 0
            @([IO.File]::ReadAllLines($script:ExternalPlanFile)).Count | Should -Be 0
            ($script:ExternalEvents -join ' ') -match 'nicht verfuegbar' | Should -Be $true
        }

        It 'Plan: schreibt einen leeren Plan bei fehlgeschlagener Store-Suche' {
            Initialize-ExternalTest
            Mock Get-Command { [pscustomobject]@{ CommandType = 'Application'; Source = 'C:\store.exe'; Name = 'store.exe' } } -ParameterFilter { $Name -eq 'store.exe' }
            Mock Invoke-StoreCliCommand { [pscustomobject]@{ ExitCode = 1; Output = '' } }
            Mock Write-MaintenanceEvent { $script:ExternalEvents.Add($Message) | Out-Null }

            Get-StoreExternalApplicationPlan -OutputPath $script:ExternalPlanFile -LogPath $script:ExternalTestLog

            @([IO.File]::ReadAllLines($script:ExternalPlanFile)).Count | Should -Be 0
            ($script:ExternalEvents -join ' ') -match 'fehlgeschlagen' | Should -Be $true
        }

        It 'Plan: wiederholt die Store-Suche nach einem Store-Neustart (0xC000013A)' {
            Initialize-ExternalTest
            Mock Get-Command { [pscustomobject]@{ CommandType = 'Application'; Source = 'C:\store.exe'; Name = 'store.exe' } } -ParameterFilter { $Name -eq 'store.exe' }
            Mock Start-Sleep { }
            $script:ExternalStoreResponses = @(
                [pscustomobject]@{ ExitCode = -1073741510; Output = '' }
                [pscustomobject]@{ ExitCode = 0; Output = $script:ExternalStoreOutput }
            )
            $script:ExternalStoreIndex = 0
            Mock Invoke-StoreCliCommand {
                $script:ExternalStoreCalls++
                $response = $script:ExternalStoreResponses[$script:ExternalStoreIndex]
                $script:ExternalStoreIndex++
                $response
            }

            Get-StoreExternalApplicationPlan -OutputPath $script:ExternalPlanFile -LogPath $script:ExternalTestLog

            $script:ExternalStoreCalls | Should -Be 2
            ([IO.File]::ReadAllLines($script:ExternalPlanFile) -join ',') | Should -Be 'KeePassXC'
            (Get-Content -LiteralPath $script:ExternalTestLog -Raw) | Should -Match 'Store-Neustart'
        }

        It 'Ausfuehrung: aktualisiert KeePassXC im erhoehten Prozess und behaelt den Installationsort' {
            Initialize-ExternalTest
            Write-ExternalPlan

            Mock Test-IsElevated { $true }
            Mock Get-WingetCommand { 'Invoke-WingetStub' }
            Mock Invoke-ElevatedCommand { throw 'Keine zusaetzliche UAC-Abfrage erlaubt.' }
            Mock Write-MaintenanceEvent { $script:ExternalEvents.Add($Message) | Out-Null }
            Mock Get-InstalledApplicationEntry {
                $script:ExternalEntryCalls++
                if ($script:ExternalEntryCalls -eq 1) {
                    [pscustomobject]@{ DisplayName = 'KeePassXC'; DisplayVersion = '2.7.12'; InstallLocation = $script:ExternalLocation }
                } else {
                    [pscustomobject]@{ DisplayName = 'KeePassXC'; DisplayVersion = $script:ExternalAfterVersion; InstallLocation = $script:ExternalAfterLocation }
                }
            }

            Update-StoreExternalApplication -PlanPath $script:ExternalPlanFile -LogPath $script:ExternalTestLog

            $script:ExternalWingetCalls.Count | Should -Be 1
            $wingetArgs = @($script:ExternalWingetCalls[0])
            ($wingetArgs -contains 'KeePassXCTeam.KeePassXC') | Should -Be $true
            ($wingetArgs -contains 'winget') | Should -Be $true
            $script:ExternalEvents.Count | Should -Be 0
            (Get-Content -LiteralPath $script:ExternalTestLog -Raw) -match 'aktualisiert; Installationsort unveraendert' | Should -Be $true
        }

        It 'Ausfuehrung: ueberspringt ohne erhoehten Prozess und stellt keine UAC-Abfrage' {
            Initialize-ExternalTest
            Write-ExternalPlan

            $script:MaintenanceForceCurrentContext = $false
            Mock Test-IsElevated { $false }
            Mock Get-WingetCommand { 'Invoke-WingetStub' }
            Mock Invoke-ElevatedCommand { throw 'UAC-Abfrage darf nicht ausgeloest werden.' }
            Mock Write-MaintenanceEvent { $script:ExternalEvents.Add($Message) | Out-Null }

            { Update-StoreExternalApplication -PlanPath $script:ExternalPlanFile -LogPath $script:ExternalTestLog } | Should -Not -Throw
            $script:ExternalWingetCalls.Count | Should -Be 0
            ($script:ExternalEvents -join ' ') -match 'nicht erhoeht' | Should -Be $true
        }

        It 'Ausfuehrung: fuehrt kein Update aus, wenn der Installationsort ausserhalb von Program Files liegt' {
            Initialize-ExternalTest -Location 'C:\Programs\KeePassXC' -AfterLocation 'C:\Programs\KeePassXC'
            Write-ExternalPlan

            Mock Test-IsElevated { $true }
            Mock Get-WingetCommand { 'Invoke-WingetStub' }
            Mock Write-MaintenanceEvent { $script:ExternalEvents.Add($Message) | Out-Null }
            Mock Get-InstalledApplicationEntry {
                [pscustomobject]@{ DisplayName = 'KeePassXC'; DisplayVersion = '2.7.12'; InstallLocation = $script:ExternalLocation }
            }

            Update-StoreExternalApplication -PlanPath $script:ExternalPlanFile -LogPath $script:ExternalTestLog

            $script:ExternalWingetCalls.Count | Should -Be 0
            ($script:ExternalEvents -join ' ') -match 'nicht unter Program Files' | Should -Be $true
        }

        It 'Ausfuehrung: meldet eine Aenderung des Installationsorts nach dem Update' {
            Initialize-ExternalTest -AfterLocation 'D:\Andere\KeePassXC'
            Write-ExternalPlan

            Mock Test-IsElevated { $true }
            Mock Get-WingetCommand { 'Invoke-WingetStub' }
            Mock Write-MaintenanceEvent { $script:ExternalEvents.Add($Message) | Out-Null }
            Mock Get-InstalledApplicationEntry {
                $script:ExternalEntryCalls++
                if ($script:ExternalEntryCalls -eq 1) {
                    [pscustomobject]@{ DisplayName = 'KeePassXC'; DisplayVersion = '2.7.12'; InstallLocation = $script:ExternalLocation }
                } else {
                    [pscustomobject]@{ DisplayName = 'KeePassXC'; DisplayVersion = '2.8.0'; InstallLocation = $script:ExternalAfterLocation }
                }
            }

            Update-StoreExternalApplication -PlanPath $script:ExternalPlanFile -LogPath $script:ExternalTestLog

            ($script:ExternalEvents -join ' ') -match 'Installationsort hat sich' | Should -Be $true
        }

        It 'Ausfuehrung: behandelt "kein neueres Paket" (-1978335189) ohne Warnung' {
            Initialize-ExternalTest -WingetExitCode -1978335189
            Write-ExternalPlan

            Mock Test-IsElevated { $true }
            Mock Get-WingetCommand { 'Invoke-WingetStub' }
            Mock Write-MaintenanceEvent { $script:ExternalEvents.Add($Message) | Out-Null }
            Mock Get-InstalledApplicationEntry {
                [pscustomobject]@{ DisplayName = 'KeePassXC'; DisplayVersion = '2.7.12'; InstallLocation = $script:ExternalLocation }
            }

            Update-StoreExternalApplication -PlanPath $script:ExternalPlanFile -LogPath $script:ExternalTestLog

            $script:ExternalWingetCalls.Count | Should -Be 1
            $script:ExternalEvents.Count | Should -Be 0
        }

        It 'Ausfuehrung: meldet unbekannte Store-fremde Anwendungen ohne winget-Aufruf' {
            Initialize-ExternalTest
            Write-ExternalPlan -Names @('Unbekannte App')

            Mock Test-IsElevated { $true }
            Mock Get-WingetCommand { 'Invoke-WingetStub' }
            Mock Write-MaintenanceEvent { $script:ExternalEvents.Add($Message) | Out-Null }

            Update-StoreExternalApplication -PlanPath $script:ExternalPlanFile -LogPath $script:ExternalTestLog

            $script:ExternalWingetCalls.Count | Should -Be 0
            ($script:ExternalEvents -join ' ') -match 'Keine winget-Zuordnung' | Should -Be $true
        }

        It 'Ausfuehrung: meldet einen fehlenden Plan als Warnung und bricht nicht ab' {
            Initialize-ExternalTest

            Mock Test-IsElevated { $true }
            Mock Write-MaintenanceEvent { $script:ExternalEvents.Add($Message) | Out-Null }

            { Update-StoreExternalApplication -PlanPath $script:ExternalPlanFile -LogPath $script:ExternalTestLog } | Should -Not -Throw
            ($script:ExternalEvents -join ' ') -match 'kein Plan' | Should -Be $true
        }
    }
}

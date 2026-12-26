# Unit-Tests fuer die ausgewaehlten winget-Programmupdates
# (Get-WingetUpdateDefinition, Get-WingetInstalledVersion,
# Update-AdditionalProgram), kompatibel mit Pester 6 unter Windows
# PowerShell 5.1 und PowerShell 7. winget, Prozesse, Erhoehung und
# Ereignisprotokoll werden simuliert.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Get-WingetUpdateDefinition' {
    InModuleScope WinMaintenance {
        It 'liefert die 30 ausgewaehlten Programme aus dem Programm-Inventar' {
            $oldTestFlag = $env:WINMAINTENANCE_TEST_WINGET_APPS
            try {
                Remove-Item Env:\WINMAINTENANCE_TEST_WINGET_APPS -ErrorAction SilentlyContinue
                $definitions = @(Get-WingetUpdateDefinition)
                $definitions.Count | Should -Be 30
                $ids = @($definitions | ForEach-Object { $_.WingetId })
                @($ids | Select-Object -Unique).Count | Should -Be 30
                ($ids -contains '7zip.7zip') | Should -Be $true
                ($ids -contains 'MTSD.AllDup') | Should -Be $true
                ($ids -contains 'Anki.Anki') | Should -Be $true
                ($ids -contains 'ArduinoSA.IDE.stable') | Should -Be $true
                ($ids -contains 'calibre.calibre') | Should -Be $true
                ($ids -contains 'voidtools.Everything') | Should -Be $true
                ($ids -contains 'FreeTube.FreeTube') | Should -Be $true
                ($ids -contains 'Futuremark.FuturemarkSystemInfo') | Should -Be $true
                ($ids -contains 'IrfanSkiljan.IrfanView') | Should -Be $true
                ($ids -contains 'kvirc.KVIrc') | Should -Be $true
                ($ids -contains 'FlorianHeidenreich.Mp3tag') | Should -Be $true
                ($ids -contains 'FlipperDevicesInc.qFlipper') | Should -Be $true
                ($ids -contains 'RaspberryPiFoundation.RaspberryPiImager') | Should -Be $true
                ($ids -contains 'SergeyFilippov.RegistryFinder') | Should -Be $true
                ($ids -contains 'AngusJohnson.ResourceHacker') | Should -Be $true
                ($ids -contains 'StepMania.StepMania') | Should -Be $true
                ($ids -contains 'SumatraPDF.SumatraPDF') | Should -Be $true
                ($ids -contains 'Ghisler.TotalCommander') | Should -Be $true
                ($ids -contains 'JohannesPohl.UniversalRadioHacker') | Should -Be $true
                ($ids -contains 'winaero.tweaker') | Should -Be $true
                ($ids -contains 'Winamp.Winamp') | Should -Be $true
                ($ids -contains 'RARLab.WinRAR') | Should -Be $true
                ($ids -contains 'XnSoft.XnViewMP') | Should -Be $true
                ($ids -contains 'MusicBrainz.Picard') | Should -Be $true
                ($ids -contains 'f4exb.sdrangel') | Should -Be $true
                ($ids -contains 'GnuPG.Gpg4win') | Should -Be $true
                ($ids -contains 'Synology.ImageAssistant') | Should -Be $true
                ($ids -contains 'VirtualDesktop.Streamer') | Should -Be $true
                ($ids -contains 'REINERSCT.cyberJackDriverPackage') | Should -Be $true
                ($ids -contains 'EPSON.PrinterDriverSecuritySupportTool') | Should -Be $true
                foreach ($definition in $definitions) {
                    [string]::IsNullOrWhiteSpace($definition.Name) | Should -Be $false
                    @($definition.ProcessNames).Count | Should -BeGreaterThan 0
                }
            }
            finally {
                if ($null -ne $oldTestFlag) {
                    $env:WINMAINTENANCE_TEST_WINGET_APPS = $oldTestFlag
                }
            }
        }

        It 'liefert im Integrationstest eine leere Liste' {
            $oldTestFlag = $env:WINMAINTENANCE_TEST_WINGET_APPS
            try {
                $env:WINMAINTENANCE_TEST_WINGET_APPS = '1'
                @(Get-WingetUpdateDefinition).Count | Should -Be 0
            }
            finally {
                if ($null -eq $oldTestFlag) {
                    Remove-Item Env:\WINMAINTENANCE_TEST_WINGET_APPS -ErrorAction SilentlyContinue
                }
                else {
                    $env:WINMAINTENANCE_TEST_WINGET_APPS = $oldTestFlag
                }
            }
        }
    }
}

Describe 'Get-WingetInstalledVersion' {
    InModuleScope WinMaintenance {
        BeforeAll {
            function Invoke-WingetListStub {
                $global:LASTEXITCODE = $script:WingetListExitCode
                return $script:WingetListOutput
            }
        }

        It 'liest die installierte Version aus der winget-Ausgabe' {
            $script:WingetListExitCode = 0
            $script:WingetListOutput = "Name              ID        Version`r`n-----------------------------------`r`n7-Zip 26.06 (x64) 7zip.7zip 26.06`r`n"
            $state = Get-WingetInstalledVersion -WingetCommand 'Invoke-WingetListStub' -PackageId '7zip.7zip'
            $state.Installed | Should -Be $true
            $state.Version | Should -Be '26.06'
            $state.ExitCode | Should -Be 0
        }

        It 'meldet ein nicht installiertes Paket ueber Exit-Code -1978335212' {
            $script:WingetListExitCode = -1978335212
            $script:WingetListOutput = 'Es wurde kein installiertes Paket gefunden.'
            $state = Get-WingetInstalledVersion -WingetCommand 'Invoke-WingetListStub' -PackageId '7zip.7zip'
            $state.Installed | Should -Be $false
            $state.ExitCode | Should -Be -1978335212
        }

        It 'meldet einen anderen Exit-Code als Fehler' {
            $script:WingetListExitCode = 7
            $script:WingetListOutput = ''
            $state = Get-WingetInstalledVersion -WingetCommand 'Invoke-WingetListStub' -PackageId '7zip.7zip'
            $state.Installed | Should -Be $false
            $state.ExitCode | Should -Be 7
            $state.Error | Should -Match 'Exit-Code 7'
        }
    }
}

Describe 'Update-AdditionalProgram' {
    AfterEach {
        InModuleScope WinMaintenance {
            if ($null -ne $script:WingetTestLog) {
                Remove-Item -LiteralPath $script:WingetTestLog -Force -ErrorAction SilentlyContinue
            }
        }
    }

    InModuleScope WinMaintenance {
        BeforeAll {
            function Invoke-WingetAppsStub {
                param([Parameter(ValueFromRemainingArguments = $true)][object[]]$Arguments)
                $script:WingetCalls.Add(@($Arguments)) | Out-Null
                $global:LASTEXITCODE = $script:WingetExitCode
            }
        }

        BeforeEach {
            $script:WingetTestLog = Join-Path $env:TEMP ('wm_winget_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:WingetCalls = New-Object System.Collections.ArrayList
            $script:WingetEvents = New-Object System.Collections.ArrayList
            $script:WingetExitCode = 0
            $script:WingetRunning = $false
            $script:WingetStateIndex = 0
            $script:WingetStates = @(
                [pscustomobject]@{ Installed = $true; Version = '1.0'; ExitCode = 0; Error = '' },
                [pscustomobject]@{ Installed = $true; Version = '2.0'; ExitCode = 0; Error = '' }
            )
            $script:WingetDefinition = @(
                [pscustomobject]@{ Name = 'TestApp'; WingetId = 'Test.App'; ProcessNames = @('TestApp') }
            )
            $script:MaintenanceForceCurrentContext = $false

            Mock Get-WingetUpdateDefinition { $script:WingetDefinition }
            Mock Get-WingetCommand { 'Invoke-WingetAppsStub' }
            Mock Test-IsElevated { $true }
            Mock Get-Process {
                if ($script:WingetRunning) {
                    [pscustomobject]@{ ProcessName = 'TestApp' }
                }
                else {
                    @()
                }
            }
            Mock Get-WingetInstalledVersion {
                $index = [Math]::Min($script:WingetStateIndex, $script:WingetStates.Count - 1)
                $script:WingetStateIndex++
                return $script:WingetStates[$index]
            }
            Mock Update-LibreOffice { [pscustomobject]@{ Status = 'aktuell'; Updated = $false; Reason = 'aktuell' } }
            Mock Write-MaintenanceEvent {
                param($Message, $EventID, $Type)
                $script:WingetEvents.Add([pscustomobject]@{ Message = $Message; EventID = $EventID; Type = $Type }) | Out-Null
            }
            Mock Write-Warning { }
        }

        It 'aktualisiert ein installiertes Programm und prueft die Version nach' {
            Update-AdditionalProgram -LogPath $script:WingetTestLog

            $script:WingetCalls.Count | Should -Be 1
            $argsText = (@($script:WingetCalls[0]) -join ' ')
            $argsText | Should -Match 'upgrade --id Test\.App --exact --source winget --silent --disable-interactivity --accept-package-agreements --accept-source-agreements'
            @($script:WingetEvents | Where-Object { $_.EventID -eq 10305 }).Count | Should -Be 0
            $log = Get-Content -LiteralPath $script:WingetTestLog -Raw
            $log | Should -Match 'TestApp: aktualisiert \(vorher 1\.0\)'
            $log | Should -Match '1 Programme geprueft, 1 aktualisiert, 0 aktuell, 0 uebersprungen, 0 fehlgeschlagen'
        }

        It 'behandelt "kein neueres Paket" (-1978335189) ohne Warnung' {
            $script:WingetExitCode = -1978335189
            Update-AdditionalProgram -LogPath $script:WingetTestLog

            $script:WingetCalls.Count | Should -Be 1
            @($script:WingetEvents | Where-Object { $_.EventID -eq 10305 }).Count | Should -Be 0
            $log = Get-Content -LiteralPath $script:WingetTestLog -Raw
            $log | Should -Match 'bereits aktuell'
            $log | Should -Match '0 aktualisiert, 1 aktuell'
        }

        It 'meldet einen Update-Fehler als Warnung und macht mit dem naechsten Programm weiter' {
            $script:WingetDefinition = @(
                [pscustomobject]@{ Name = 'ErsteApp'; WingetId = 'Erste.App'; ProcessNames = @('ErsteApp') },
                [pscustomobject]@{ Name = 'ZweiteApp'; WingetId = 'Zweite.App'; ProcessNames = @('ZweiteApp') }
            )
            $script:WingetStates = @(
                [pscustomobject]@{ Installed = $true; Version = '1.0'; ExitCode = 0; Error = '' },
                [pscustomobject]@{ Installed = $true; Version = '1.0'; ExitCode = 0; Error = '' },
                [pscustomobject]@{ Installed = $true; Version = '2.0'; ExitCode = 0; Error = '' }
            )
            $script:WingetExitCodes = @(1, 0)
            $script:WingetCallNumber = 0
            Mock Write-NativeCommandOutput {
                $script:WingetCallNumber++
                $script:WingetCalls.Add(@($ArgumentList)) | Out-Null
                $global:LASTEXITCODE = $script:WingetExitCodes[$script:WingetCallNumber - 1]
            }

            { Update-AdditionalProgram -LogPath $script:WingetTestLog } | Should -Not -Throw

            $script:WingetCalls.Count | Should -Be 2
            $warnings = @($script:WingetEvents | Where-Object { $_.EventID -eq 10305 })
            $warnings.Count | Should -Be 1
            $warnings[0].Message | Should -Match 'ErsteApp.*Exit-Code 1'
            $log = Get-Content -LiteralPath $script:WingetTestLog -Raw
            $log | Should -Match '2 Programme geprueft, 1 aktualisiert, 0 aktuell, 0 uebersprungen, 1 fehlgeschlagen'
        }

        It 'ueberspringt ein laufendes Programm ohne es zu beenden' {
            $script:WingetRunning = $true
            Update-AdditionalProgram -LogPath $script:WingetTestLog

            $script:WingetCalls.Count | Should -Be 0
            $warnings = @($script:WingetEvents | Where-Object { $_.EventID -eq 10305 })
            $warnings.Count | Should -Be 1
            $warnings[0].Message | Should -Match 'TestApp.*laeuft.*TestApp.*nicht beendet'
            $log = Get-Content -LiteralPath $script:WingetTestLog -Raw
            $log | Should -Match '1 uebersprungen'
        }

        It 'ueberspringt ein nicht installiertes Programm ohne Warnung' {
            $script:WingetStates = @(
                [pscustomobject]@{ Installed = $false; Version = ''; ExitCode = -1978335212; Error = '' }
            )
            Update-AdditionalProgram -LogPath $script:WingetTestLog

            $script:WingetCalls.Count | Should -Be 0
            @($script:WingetEvents | Where-Object { $_.EventID -eq 10305 }).Count | Should -Be 0
            $log = Get-Content -LiteralPath $script:WingetTestLog -Raw
            $log | Should -Match 'nicht installiert - uebersprungen'
            $log | Should -Match '1 uebersprungen'
        }

        It 'ueberspringt nur die winget-Liste mit Warnung 10305, wenn winget fehlt' {
            Mock Get-WingetCommand { $null }
            Update-AdditionalProgram -LogPath $script:WingetTestLog

            $script:WingetCalls.Count | Should -Be 0
            $warnings = @($script:WingetEvents | Where-Object { $_.EventID -eq 10305 })
            $warnings.Count | Should -Be 1
            $warnings[0].Message | Should -Match 'winget nicht gefunden'
            (Get-Content -LiteralPath $script:WingetTestLog -Raw) | Should -Match 'winget nicht gefunden'
            Should -Invoke Update-LibreOffice -Times 1 -Exactly
        }

        It 'warnt bei einem LibreOffice-Fehler und schliesst den Schritt erledigt ab' {
            Mock Update-LibreOffice { throw 'LibreOffice kaputt' }
            { Update-AdditionalProgram -LogPath $script:WingetTestLog } | Should -Not -Throw

            @($script:WingetEvents | Where-Object { $_.EventID -eq 10305 -and $_.Message -match 'LibreOffice-Aktualisierung fehlgeschlagen' }).Count | Should -Be 1
            $log = Get-Content -LiteralPath $script:WingetTestLog -Raw
            $log | Should -Match 'LibreOffice-Aktualisierung fehlgeschlagen - LibreOffice kaputt'
        }

        It 'ueberspringt den Schritt ohne Erhoehung mit Warnung 10302' {
            Mock Test-IsElevated { $false }
            Update-AdditionalProgram -LogPath $script:WingetTestLog

            $script:WingetCalls.Count | Should -Be 0
            $skips = @($script:WingetEvents | Where-Object { $_.EventID -eq 10302 })
            $skips.Count | Should -Be 1
            $skips[0].Message | Should -Match 'nicht erhoeht'
        }

        It 'behandelt 3010 als Erfolg mit Neustarthinweis' {
            $script:WingetExitCode = 3010
            Update-AdditionalProgram -LogPath $script:WingetTestLog

            $script:WingetCalls.Count | Should -Be 1
            @($script:WingetEvents | Where-Object { $_.EventID -eq 10305 }).Count | Should -Be 0
            $log = Get-Content -LiteralPath $script:WingetTestLog -Raw
            $log | Should -Match 'Neustart erforderlich \(Exit-Code 3010\)'
            $log | Should -Match '1 aktualisiert'
        }

        It 'warnt, wenn nach Exit-Code 0 keine Versionsaenderung nachweisbar ist' {
            $script:WingetStates = @(
                [pscustomobject]@{ Installed = $true; Version = '1.0'; ExitCode = 0; Error = '' },
                [pscustomobject]@{ Installed = $true; Version = '1.0'; ExitCode = 0; Error = '' }
            )
            Update-AdditionalProgram -LogPath $script:WingetTestLog

            $warnings = @($script:WingetEvents | Where-Object { $_.EventID -eq 10305 })
            $warnings.Count | Should -Be 1
            $warnings[0].Message | Should -Match 'keine Versionsaenderung nachgewiesen'
        }

        It 'ueberspringt einzeln abgewaehlte winget-Programme und aktualisiert die uebrigen' {
            $script:WingetDefinition = @(
                [pscustomobject]@{ Name = 'ErsteApp'; WingetId = 'Erste.App'; ProcessNames = @('ErsteApp') },
                [pscustomobject]@{ Name = 'ZweiteApp'; WingetId = 'Zweite.App'; ProcessNames = @('ZweiteApp') }
            )
            $script:WingetStates = @(
                [pscustomobject]@{ Installed = $true; Version = '1.0'; ExitCode = 0; Error = '' },
                [pscustomobject]@{ Installed = $true; Version = '2.0'; ExitCode = 0; Error = '' }
            )
            Update-AdditionalProgram -LogPath $script:WingetTestLog -ExcludeId 'winget:Erste.App'

            $script:WingetCalls.Count | Should -Be 1
            (@($script:WingetCalls[0]) -join ' ') | Should -Match 'Zweite\.App'
            $log = Get-Content -LiteralPath $script:WingetTestLog -Raw
            $log | Should -Match '1 Programme geprueft'
            Should -Invoke Update-LibreOffice -Times 1 -Exactly
        }

        It 'ueberspringt LibreOffice bei eigener Abwahl' {
            Update-AdditionalProgram -LogPath $script:WingetTestLog -ExcludeId 'libreoffice'

            $script:WingetCalls.Count | Should -Be 1
            Should -Invoke Update-LibreOffice -Times 0 -Exactly
            (Get-Content -LiteralPath $script:WingetTestLog -Raw) | Should -Match 'LibreOffice: in den Detaileinstellungen abgewaehlt'
        }

        It 'ueberspringt den Schritt mit Warnung, wenn alle Programme abgewaehlt sind' {
            Update-AdditionalProgram -LogPath $script:WingetTestLog -ExcludeId 'winget:Test.App', 'libreoffice'

            $script:WingetCalls.Count | Should -Be 0
            Should -Invoke Update-LibreOffice -Times 0 -Exactly
            $skips = @($script:WingetEvents | Where-Object { $_.EventID -eq 10302 })
            $skips.Count | Should -Be 1
            $skips[0].Message | Should -Match 'Alle Programme.*abgewaehlt'
        }
    }
}

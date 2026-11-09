# Unit-Tests für Update-StoreApplication, kompatibel mit Pester 3.4.
# Store-CLI und Appx-Abfragen werden vollständig simuliert; keine echten Updates.

$repoRoot = Split-Path -Parent $PSScriptRoot
$manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'
Import-Module $manifest -Force

Describe 'Update-StoreApplication (Store-CLI und Versionsnachweis)' {
    AfterEach {
        InModuleScope WinMaintenance {
            Remove-Item -LiteralPath $script:StoreTestLog -Force -ErrorAction SilentlyContinue
        }
    }

    InModuleScope WinMaintenance {
        function Initialize-StoreTest {
            $script:StoreTestLog = Join-Path $env:TEMP ('wm_store_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:StoreTestCommandAvailable = $true
            $script:StoreTestAppxCalls = 0
            $script:StoreTestCliCalls = 0
            $script:StoreTestAppxFailureAt = 0
            $script:StoreTestInvocations = New-Object System.Collections.ArrayList
            $script:StoreTestBefore = @(
                [pscustomobject]@{ Name = 'Test.App'; PackageFamilyName = 'Test.App_family'; Version = '1.0.0.0' }
            )
            $script:StoreTestAfter = @(
                [pscustomobject]@{ Name = 'Test.App'; PackageFamilyName = 'Test.App_family'; Version = '2.0.0.0' }
            )
            $script:StoreTestResponses = @(
                [pscustomobject]@{ ExitCode = 0; Output = 'Updates available (1 found)' }
                [pscustomobject]@{ ExitCode = 0; Output = 'Update command completed.' }
                [pscustomobject]@{ ExitCode = 0; Output = 'No updates found.' }
            )

            Mock Write-EventLog { }
            # Nur die Store-Auflösung ersetzen: Pester und Modulimporte benötigen Get-Command selbst.
            Mock Get-Command {
                if ($script:StoreTestCommandAvailable) {
                    [pscustomobject]@{
                        Name = 'store.exe'
                        CommandType = 'Application'
                        Source = 'C:\Store-Test\store.exe'
                    }
                }
            } -ParameterFilter { $Name -eq 'store.exe' }
            Mock Get-AppxPackage {
                $script:StoreTestAppxCalls++
                if ($script:StoreTestAppxCalls -eq $script:StoreTestAppxFailureAt) {
                    throw 'Appx-Testfehler'
                }
                if ($script:StoreTestAppxCalls -eq 1) { $script:StoreTestBefore }
                else { $script:StoreTestAfter }
            }
            Mock Invoke-StoreCliCommand {
                [void]$script:StoreTestInvocations.Add([pscustomobject]@{
                        FilePath = $FilePath
                        Arguments = ($ArgumentList -join ' ')
                        Apply = [bool]$Apply
                        Timeout = $TimeoutSeconds
                    })
                $responseIndex = $script:StoreTestCliCalls
                $script:StoreTestCliCalls++
                if ($responseIndex -ge $script:StoreTestResponses.Count) {
                    throw 'Unerwarteter zusätzlicher Store-Aufruf'
                }
                $script:StoreTestResponses[$responseIndex]
            }
        }

        It 'überspringt bei Exit-Code 0 und keinen Updates die Installation und protokolliert null Updates' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = 'No updates found.'

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should Not Throw

            Assert-MockCalled Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
            Assert-MockCalled Invoke-StoreCliCommand -Times 0 -Exactly -Scope It -ParameterFilter { $Apply }
            Assert-MockCalled Get-AppxPackage -Times 1 -Exactly -Scope It
            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should Match 'Store-Suche Exit-Code: 0'
            $log | Should Match '0 Aktualisierungen durchgefuehrt'
            $log | Should Match 'Microsoft Store Updates uebersprungen'
            $log | Should Not Match 'Microsoft Store Updates erledigt'
            Assert-MockCalled Write-EventLog -Times 0 -Exactly -Scope It -ParameterFilter { $EventId -eq 9910 }
        }

        It 'erkennt eine ANSI-formatierte Meldung ohne verfügbare Updates' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = "$([char]27)[32mKeine Updates verfügbar.$([char]27)[0m"

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should Not Throw

            Assert-MockCalled Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
            Assert-MockCalled Invoke-StoreCliCommand -Times 0 -Exactly -Scope It -ParameterFilter { $Apply }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should Match '0 Aktualisierungen durchgefuehrt'
        }

        It 'warnt mit EventID 9911 und startet nichts, wenn store.exe fehlt' {
            Initialize-StoreTest
            $script:StoreTestCommandAvailable = $false

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false -WarningAction SilentlyContinue } | Should Not Throw

            Assert-MockCalled Invoke-StoreCliCommand -Times 0 -Exactly -Scope It
            Assert-MockCalled Get-AppxPackage -Times 0 -Exactly -Scope It
            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 9911 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
            }
            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should Match 'store.exe.*nicht verfuegbar'
            $log | Should Match 'Microsoft Store Updates uebersprungen'
        }

        It 'startet bei WhatIf weder native Befehle noch Appx-Abfragen' {
            Initialize-StoreTest
            Update-StoreApplication -LogPath $script:StoreTestLog -WhatIf

            Assert-MockCalled Invoke-StoreCliCommand -Times 0 -Exactly -Scope It
            Assert-MockCalled Get-AppxPackage -Times 0 -Exactly -Scope It
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should Match 'Microsoft Store Updates abgebrochen'
        }

        It 'führt Suche, Installation und Nachkontrolle geordnet aus und zählt nur nachgewiesene Versionsanstiege' {
            Initialize-StoreTest
            $script:StoreTestBefore += @(
                [pscustomobject]@{ Name = 'Unchanged'; PackageFamilyName = 'Unchanged_family'; Version = '3.0.0.0' }
                [pscustomobject]@{ Name = 'Downgrade'; PackageFamilyName = 'Downgrade_family'; Version = '3.0.0.0' }
                [pscustomobject]@{ Name = 'Removed'; PackageFamilyName = 'Removed_family'; Version = '1.0.0.0' }
            )
            $script:StoreTestAfter += @(
                [pscustomobject]@{ Name = 'Unchanged'; PackageFamilyName = 'Unchanged_family'; Version = '3.0.0.0' }
                [pscustomobject]@{ Name = 'Downgrade'; PackageFamilyName = 'Downgrade_family'; Version = '2.0.0.0' }
                [pscustomobject]@{ Name = 'New'; PackageFamilyName = 'New_family'; Version = '1.0.0.0' }
            )

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should Not Throw

            $script:StoreTestCliCalls | Should Be 3
            $script:StoreTestAppxCalls | Should Be 2
            ($script:StoreTestInvocations.Arguments -join '|') | Should Be 'updates|updates --apply|updates'
            ($script:StoreTestInvocations.Timeout -join '|') | Should Be '60|300|30'
            $script:StoreTestInvocations[0].Apply | Should Be $false
            $script:StoreTestInvocations[1].Apply | Should Be $true
            $script:StoreTestInvocations[2].Apply | Should Be $false
            Assert-MockCalled Invoke-StoreCliCommand -Times 3 -Exactly -Scope It -ParameterFilter {
                $FilePath -eq 'C:\Store-Test\store.exe'
            }
            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should Match 'Versionsanstieg beobachtet: Test.App 1.0.0.0 -> 2.0.0.0'
            $log | Should Match 'Store: 1 Appx-Paketfamilien mit nachgewiesenem Versionsanstieg'
            $log | Should Match 'Store-Installation Exit-Code: 0'
            $log | Should Match 'Store-Nachkontrolle Exit-Code: 0'
            $log | Should Match 'Microsoft Store Updates erledigt'
            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 2001 -and $Message -like '*Microsoft Store Updates abgeschlossen*'
            }
            Assert-MockCalled Write-EventLog -Times 0 -Exactly -Scope It -ParameterFilter { $EventId -eq 9910 -or $EventId -eq 9911 }
        }

        It 'berechnet für zwei verfügbare Updates ein Installationszeitlimit von 480 Sekunden' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = 'Updates available (2 found)'

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should Not Throw

            ($script:StoreTestInvocations.Timeout -join '|') | Should Be '60|480|30'
        }

        It 'erlaubt für drei verfügbare Updates ein Installationszeitlimit oberhalb von 600 Sekunden' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = 'Updates available (3 found)'

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should Not Throw

            ($script:StoreTestInvocations.Timeout -join '|') | Should Be '60|660|30'
        }

        It 'bricht bei unbekannter Update-Anzahl ohne Installation mit Fehler 9910 ab' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = 'Updates available: Test.App'

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false; 'NO_THROW' | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } catch { 'THREW: ' + $_.Exception.Message | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 }

            Assert-MockCalled Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
            Assert-MockCalled Invoke-StoreCliCommand -Times 0 -Exactly -Scope It -ParameterFilter { $Apply }
            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9910 }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should Not Match 'Microsoft Store Updates erledigt'
        }

        It 'behandelt einen Nichtnull-Exit-Code der Suche als Fehler 9910 ohne Installation' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].ExitCode = 7

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false; 'NO_THROW' | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } catch { 'THREW: ' + $_.Exception.Message | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } 'Store-Update-Suche fehlgeschlagen'

            Assert-MockCalled Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 9910 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -and $Message -like '*Exit-Code 7*'
            }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should Match 'Microsoft Store Updates gescheitert'
        }

        It 'behandelt einen Nichtnull-Exit-Code der Installation als Fehler 9910 ohne Nachkontrolle' {
            Initialize-StoreTest
            $script:StoreTestResponses[1].ExitCode = 8

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false; 'NO_THROW' | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } catch { 'THREW: ' + $_.Exception.Message | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } 'Store-Update-Installation fehlgeschlagen'

            Assert-MockCalled Invoke-StoreCliCommand -Times 2 -Exactly -Scope It
            Assert-MockCalled Get-AppxPackage -Times 1 -Exactly -Scope It
            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 9910 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -and $Message -like '*Exit-Code 8*'
            }
        }

        It 'behandelt einen Nichtnull-Exit-Code der Nachkontrolle als Fehler 9910' {
            Initialize-StoreTest
            $script:StoreTestResponses[2].ExitCode = 9

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false; 'NO_THROW' | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } catch { 'THREW: ' + $_.Exception.Message | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } 'Store-Update-Nachkontrolle fehlgeschlagen'

            Assert-MockCalled Invoke-StoreCliCommand -Times 3 -Exactly -Scope It
            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 9910 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -and $Message -like '*Exit-Code 9*'
            }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should Not Match 'Microsoft Store Updates erledigt'
        }

        It 'wertet eine unbekannte Nachkontrolle trotz Versionsanstieg nicht als vollständigen Erfolg' {
            Initialize-StoreTest
            $script:StoreTestResponses[2].Output = 'Operation completed successfully.'

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false; 'NO_THROW' | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } catch { 'THREW: ' + $_.Exception.Message | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } 'Vollstaendiger Abschluss nicht bestaetigt'

            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9910 }
            Assert-MockCalled Write-EventLog -Times 0 -Exactly -Scope It -ParameterFilter { $EventId -eq 2001 }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should Not Match 'Microsoft Store Updates erledigt'
        }

        It 'erfindet bei erfolgreichen CLI-Aufrufen ohne Versionsänderung keine Aktualisierung' {
            Initialize-StoreTest
            $script:StoreTestAfter = $script:StoreTestBefore

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false -WarningAction SilentlyContinue } | Should Not Throw

            Assert-MockCalled Invoke-StoreCliCommand -Times 3 -Exactly -Scope It
            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 9911 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
            }
            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should Match 'Store: 0 Appx-Paketfamilien mit nachgewiesenem Versionsanstieg'
            $log | Should Match 'kein Appx-Versionsanstieg nachgewiesen'
            $log | Should Match 'Microsoft Store Updates uebersprungen'
            $log | Should Not Match 'Microsoft Store Updates erledigt'
        }

        It 'meldet eine fehlende Suchantwort als Fehler statt sie als keine Updates zu deuten' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false; 'NO_THROW' | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } catch { 'THREW: ' + $_.Exception.Message | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } 'keine auswertbare Antwort'

            Assert-MockCalled Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9910 }
        }

        It 'meldet eine nur aus Leerraum bestehende Suchantwort als Fehler' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = " `r`n`t "

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false; 'NO_THROW' | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } catch { 'THREW: ' + $_.Exception.Message | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } 'keine auswertbare Antwort'

            Assert-MockCalled Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9910 }
        }

        It 'bestätigt bei fehlender Nachkontrollantwort keinen Erfolg' {
            Initialize-StoreTest
            $script:StoreTestResponses[2].Output = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false; 'NO_THROW' | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } catch { 'THREW: ' + $_.Exception.Message | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } 'Vollstaendiger Abschluss nicht bestaetigt'

            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9910 }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should Not Match 'Microsoft Store Updates erledigt'
        }

        It 'bestätigt bei leerer Nachkontrollantwort keinen Erfolg' {
            Initialize-StoreTest
            $script:StoreTestResponses[2].Output = " `r`n`t "

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false; 'NO_THROW' | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } catch { 'THREW: ' + $_.Exception.Message | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } 'Vollstaendiger Abschluss nicht bestaetigt'

            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9910 }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should Not Match 'Microsoft Store Updates erledigt'
        }

        It 'bricht bei fehlgeschlagener erster Appx-Abfrage vor jedem CLI-Aufruf mit Fehler 9910 ab' {
            Initialize-StoreTest
            $script:StoreTestAppxFailureAt = 1

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false; 'NO_THROW' | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } catch { 'THREW: ' + $_.Exception.Message | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } 'Appx-Testfehler'

            Assert-MockCalled Invoke-StoreCliCommand -Times 0 -Exactly -Scope It
            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9910 }
        }

        It 'meldet eine fehlgeschlagene zweite Appx-Abfrage nicht als erfolgreichen Versionsnachweis' {
            Initialize-StoreTest
            $script:StoreTestAppxFailureAt = 2

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false; 'NO_THROW' | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } catch { 'THREW: ' + $_.Exception.Message | Out-File 'C:\Users\Michael\AppData\Local\Temp\opencode\store-debug.txt' -Encoding utf8 } 'Appx-Testfehler'

            Assert-MockCalled Invoke-StoreCliCommand -Times 3 -Exactly -Scope It
            Assert-MockCalled Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 9910 }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should Not Match 'Microsoft Store Updates erledigt'
        }

        It 'beschreibt mögliche parallele Versionsänderungen nur als Beobachtung ohne Ursachenzuschreibung' {
            Initialize-StoreTest
            # Der gleiche Versionsanstieg könnte auch von einem parallelen Store-Lauf stammen.
            $script:StoreTestResponses[1].Output = 'No updates found.'

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should Not Throw

            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should Match 'Versionsanstieg beobachtet: Test.App'
            $log | Should Match '1 Appx-Paketfamilien mit nachgewiesenem Versionsanstieg'
            $log | Should Not Match '(?i)(durch (?:diesen|unseren) (?:Lauf|Aufruf)|von (?:diesem|unserem) (?:Lauf|Aufruf)|durch (?:die )?Store-CLI (?:aktualisiert|installiert))'
            $log | Should Not Match '1 (?:App|Anwendung|Paket)(?:s|en|e)? (?:erfolgreich )?aktualisiert'
        }
    }
}

# Unit-Tests für Update-StoreApplication, kompatibel mit Pester 6.
# Store-CLI und Appx-Abfragen werden vollständig simuliert; keine echten Updates.

# Keine echten Wartezeiten im Unit-Test: Polling und Start-Sleep entfallen.
$env:WINMAINTENANCE_TEST_NO_STORE_WAIT = '1'

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Update-StoreApplication (Store-CLI und Versionsnachweis)' {
    AfterEach {
        InModuleScope WinMaintenance {
            Remove-Item -LiteralPath $script:StoreTestLog -Force -ErrorAction SilentlyContinue
        }
    }

    InModuleScope WinMaintenance {
        BeforeAll {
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
                # Kein echter Scan-Task und keine 15-sekündige Wartezeit je Test: der
                # Task gilt im Test als nicht verfügbar, damit der best-effort-Block
                # weder einen echten Task startet noch wartet. Die Wartezeit selbst
                # ist in den Hilfsfunktions-Tests separat geprüft.
                Mock Get-ScheduledTask { throw 'Store-Scan-Task im Test nicht verfügbar.' }
            }
        }

        It 'beendet bei Exit-Code 0 und keinen Updates den Schritt als erledigt' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = 'No updates found.'

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should -Not -Throw

            Should -Invoke Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
            Should -Invoke Invoke-StoreCliCommand -Times 0 -Exactly -Scope It -ParameterFilter { $Apply }
            Should -Invoke Get-AppxPackage -Times 1 -Exactly -Scope It
            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should -Match 'Store-Suche Exit-Code: 0'
            $log | Should -Match 'Store-CLI meldet keine verfuegbaren Updates'
            $log | Should -Match '0 Aktualisierungen durchgefuehrt'
            $log | Should -Match 'Microsoft Store Updates erledigt'
            $log | Should -Not -Match 'Microsoft Store Updates uebersprungen'
            Should -Invoke Write-EventLog -Times 0 -Exactly -Scope It -ParameterFilter { $EventId -eq 12106 }
        }

        It 'erkennt eine ANSI-formatierte Meldung ohne verfügbare Updates' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = "$([char]27)[32mKeine Updates verfügbar.$([char]27)[0m"

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should -Not -Throw

            Should -Invoke Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
            Should -Invoke Invoke-StoreCliCommand -Times 0 -Exactly -Scope It -ParameterFilter { $Apply }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should -Match '0 Aktualisierungen durchgefuehrt'
        }

        It 'versucht vor der Store-Suche den Scan-Task zu starten' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = 'No updates found.'

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should -Not -Throw

            Should -Invoke Get-ScheduledTask -Times 1 -Exactly -Scope It -ParameterFilter {
                $TaskName -eq 'ScanForUpdatesAsUser' -and $TaskPath -eq '\Microsoft\Windows\InstallService\'
            }
            Should -Invoke Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
        }

        It 'warnt mit EventID 12105 und startet nichts, wenn store.exe fehlt' {
            Initialize-StoreTest
            $script:StoreTestCommandAvailable = $false

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false -WarningAction SilentlyContinue } | Should -Not -Throw

            Should -Invoke Invoke-StoreCliCommand -Times 0 -Exactly -Scope It
            Should -Invoke Get-AppxPackage -Times 0 -Exactly -Scope It
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 12105 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
            }
            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should -Match 'store.exe.*nicht verfuegbar'
            $log | Should -Match 'Microsoft Store Updates uebersprungen'
        }

        It 'startet bei WhatIf weder native Befehle noch Appx-Abfragen' {
            Initialize-StoreTest
            Update-StoreApplication -LogPath $script:StoreTestLog -WhatIf

            Should -Invoke Invoke-StoreCliCommand -Times 0 -Exactly -Scope It
            Should -Invoke Get-AppxPackage -Times 0 -Exactly -Scope It
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should -Match 'Microsoft Store Updates abgebrochen'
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

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should -Not -Throw

            $script:StoreTestCliCalls | Should -Be 3
            $script:StoreTestAppxCalls | Should -Be 2
            ($script:StoreTestInvocations.Arguments -join '|') | Should -Be 'updates|updates --apply|updates'
            ($script:StoreTestInvocations.Timeout -join '|') | Should -Be '60|300|30'
            $script:StoreTestInvocations[0].Apply | Should -Be $false
            $script:StoreTestInvocations[1].Apply | Should -Be $true
            $script:StoreTestInvocations[2].Apply | Should -Be $false
            Should -Invoke Invoke-StoreCliCommand -Times 3 -Exactly -Scope It -ParameterFilter {
                $FilePath -eq 'C:\Store-Test\store.exe'
            }
            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should -Match 'Versionsanstieg beobachtet: Test.App 1.0.0.0 -> 2.0.0.0'
            $log | Should -Match 'Store: 1 Appx-Paketfamilien mit nachgewiesenem Versionsanstieg'
            $log | Should -Match 'Store-Installation Exit-Code: 0'
            $log | Should -Match 'Store-Nachkontrolle Exit-Code: 0'
            $log | Should -Match 'Microsoft Store Updates erledigt'
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 12101 -and $Message -like '*Microsoft Store Updates abgeschlossen*'
            }
            Should -Invoke Write-EventLog -Times 0 -Exactly -Scope It -ParameterFilter { $EventId -eq 12106 -or $EventId -eq 12105 }
        }

        It 'berechnet für zwei verfügbare Updates ein Installationszeitlimit von 480 Sekunden' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = 'Updates available (2 found)'

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should -Not -Throw

            ($script:StoreTestInvocations.Timeout -join '|') | Should -Be '60|480|30'
        }

        It 'erlaubt für drei verfügbare Updates ein Installationszeitlimit oberhalb von 600 Sekunden' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = 'Updates available (3 found)'

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should -Not -Throw

            ($script:StoreTestInvocations.Timeout -join '|') | Should -Be '60|660|30'
        }

        It 'bricht bei unbekannter Update-Anzahl ohne Installation mit Fehler 12106 ab' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = 'Updates available: Test.App'

            $thrown = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Not -BeNullOrEmpty

            Should -Invoke Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
            Should -Invoke Invoke-StoreCliCommand -Times 0 -Exactly -Scope It -ParameterFilter { $Apply }
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 12106 }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should -Not -Match 'Microsoft Store Updates erledigt'
        }

        It 'behandelt einen Nichtnull-Exit-Code der Suche als Fehler 12106 ohne Installation' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].ExitCode = 7

            $thrown = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Not -BeNullOrEmpty

            Should -Invoke Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 12106 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -and $Message -like '*Exit-Code 7*'
            }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should -Match 'Microsoft Store Updates gescheitert'
        }

        It 'behandelt einen Nichtnull-Exit-Code der Installation als Fehler 12106 ohne Nachkontrolle' {
            Initialize-StoreTest
            $script:StoreTestResponses[1].ExitCode = 8

            $thrown = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Not -BeNullOrEmpty

            Should -Invoke Invoke-StoreCliCommand -Times 2 -Exactly -Scope It
            Should -Invoke Get-AppxPackage -Times 1 -Exactly -Scope It
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 12106 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -and $Message -like '*Exit-Code 8*'
            }
        }

        It 'behandelt einen Nichtnull-Exit-Code der Nachkontrolle als Fehler 12106' {
            Initialize-StoreTest
            $script:StoreTestResponses[2].ExitCode = 9

            $thrown = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Not -BeNullOrEmpty

            Should -Invoke Invoke-StoreCliCommand -Times 3 -Exactly -Scope It
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 12106 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -and $Message -like '*Exit-Code 9*'
            }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should -Not -Match 'Microsoft Store Updates erledigt'
        }

        It 'wiederholt die Nachkontrolle nach einem Store-Neustart (0xC000013A)' {
            Initialize-StoreTest
            $script:StoreTestResponses[2].ExitCode = -1073741510
            $script:StoreTestResponses += [pscustomobject]@{ ExitCode = 0; Output = 'No updates found.' }
            Mock Start-Sleep { }

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should -Not -Throw

            Should -Invoke Invoke-StoreCliCommand -Times 4 -Exactly -Scope It
            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should -Match 'Store-Nachkontrolle wurde beim Store-Neustart beendet'
            $log | Should -Match 'No updates found'
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 12101 }
        }

        It 'wertet eine unbekannte Nachkontrolle trotz Versionsanstieg nicht als vollständigen Erfolg' {
            Initialize-StoreTest
            $script:StoreTestResponses[2].Output = 'Operation completed successfully.'

            $thrown = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Not -BeNullOrEmpty

            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 12106 }
            Should -Invoke Write-EventLog -Times 0 -Exactly -Scope It -ParameterFilter { $EventId -eq 12101 }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should -Not -Match 'Microsoft Store Updates erledigt'
        }

        It 'pollt nach der Installation, bis die asynchrone Store-Installation abgeschlossen ist' {
            Initialize-StoreTest
            $bar = [char]0x2502
            $genuine = @(
                'Checking for updates.'
                'Updates available (1 found)'
                'Store-managed update available'
                "$bar Test.App $bar Microsoft Corporation $bar 3.0.0.0 $bar 2026-11-10 $bar"
                'Would you like to install the 1 Store update(s) now? [y/n] (y): '
            ) -join "`r`n"
            $script:StoreTestResponses[2].Output = $genuine
            $script:StoreTestResponses += [pscustomobject]@{ ExitCode = 0; Output = 'No updates found.' }

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false -CompletionTimeoutSeconds 1800 -MaxCompletionChecks 2 -PollIntervalSeconds 0 } |
                Should -Not -Throw

            $script:StoreTestCliCalls | Should -Be 4
            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should -Match 'warte bis zu 1800 Sekunden'
            $log | Should -Match 'Microsoft Store Updates erledigt'
        }

        It 'schliesst bei erfolgreichen CLI-Aufrufen ohne Versionsanstieg als erledigt mit Warnung ab' {
            Initialize-StoreTest
            $script:StoreTestAfter = $script:StoreTestBefore

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false -WarningAction SilentlyContinue } | Should -Not -Throw

            Should -Invoke Invoke-StoreCliCommand -Times 3 -Exactly -Scope It
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 12105 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
            }
            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should -Match 'Store: 0 Appx-Paketfamilien mit nachgewiesenem Versionsanstieg'
            $log | Should -Match 'kein Appx-Versionsanstieg nachgewiesen'
            $log | Should -Match 'Microsoft Store Updates erledigt'
            $log | Should -Not -Match 'Microsoft Store Updates uebersprungen'
        }

        It 'meldet eine fehlende Suchantwort als Fehler statt sie als keine Updates zu deuten' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = $null

            $thrown = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Not -BeNullOrEmpty

            Should -Invoke Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 12106 }
        }

        It 'meldet eine nur aus Leerraum bestehende Suchantwort als Fehler' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = " `r`n`t "

            $thrown = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Not -BeNullOrEmpty

            Should -Invoke Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 12106 }
        }

        It 'bestätigt bei fehlender Nachkontrollantwort keinen Erfolg' {
            Initialize-StoreTest
            $script:StoreTestResponses[2].Output = $null

            $thrown = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Not -BeNullOrEmpty

            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 12106 }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should -Not -Match 'Microsoft Store Updates erledigt'
        }

        It 'bestätigt bei leerer Nachkontrollantwort keinen Erfolg' {
            Initialize-StoreTest
            $script:StoreTestResponses[2].Output = " `r`n`t "

            $thrown = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Not -BeNullOrEmpty

            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 12106 }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should -Not -Match 'Microsoft Store Updates erledigt'
        }

        It 'bricht bei fehlgeschlagener erster Appx-Abfrage vor jedem CLI-Aufruf mit Fehler 12106 ab' {
            Initialize-StoreTest
            $script:StoreTestAppxFailureAt = 1

            $thrown = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Not -BeNullOrEmpty

            Should -Invoke Invoke-StoreCliCommand -Times 0 -Exactly -Scope It
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 12106 }
        }

        It 'meldet eine fehlgeschlagene zweite Appx-Abfrage nicht als erfolgreichen Versionsnachweis' {
            Initialize-StoreTest
            $script:StoreTestAppxFailureAt = 2

            $thrown = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Not -BeNullOrEmpty

            Should -Invoke Invoke-StoreCliCommand -Times 3 -Exactly -Scope It
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 12106 }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should -Not -Match 'Microsoft Store Updates erledigt'
        }

        It 'beschreibt mögliche parallele Versionsänderungen nur als Beobachtung ohne Ursachenzuschreibung' {
            Initialize-StoreTest
            # Der gleiche Versionsanstieg könnte auch von einem parallelen Store-Lauf stammen.
            $script:StoreTestResponses[1].Output = 'No updates found.'

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should -Not -Throw

            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should -Match 'Versionsanstieg beobachtet: Test.App'
            $log | Should -Match '1 Appx-Paketfamilien mit nachgewiesenem Versionsanstieg'
            $log | Should -Not -Match '(?i)(durch (?:diesen|unseren) (?:Lauf|Aufruf)|von (?:diesem|unserem) (?:Lauf|Aufruf)|durch (?:die )?Store-CLI (?:aktualisiert|installiert))'
            $log | Should -Not -Match '1 (?:App|Anwendung|Paket)(?:s|en|e)? (?:erfolgreich )?aktualisiert'
        }

        It 'ueberspringt die Installation, wenn die Suche nur externe Anwendungen meldet' {
            Initialize-StoreTest
            $esc = [char]27
            $headerLine = "$esc[38;5;8m" + '── ' + "$esc[38;5;69m" + 'Updates available (1 found)' + "$esc[38;5;8m" + (' ' + ('─' * 64)) + "$esc[0m"
            # Echte Suchausgabe vom 10.11.2026: KeePassXC wird als "External application" ohne
            # Installationshinweis gelistet; die CLI installiert sie erkennbar nicht.
            $script:StoreTestResponses[0].Output = @(
                'Checking for updates…'
                ''
                $headerLine
                ''
                "$esc[38;5;189m" + 'External application updates available' + "$esc[0m"
                'These applications must be updated manually.'
                '│ KeePassXC │ KeePassXC Team │ 2.7.12  │ 2026-11-10 │'
                ''
            ) -join "`r`n"

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false -WarningAction SilentlyContinue } | Should -Not -Throw

            Should -Invoke Invoke-StoreCliCommand -Times 1 -Exactly -Scope It
            Should -Invoke Invoke-StoreCliCommand -Times 0 -Exactly -Scope It -ParameterFilter { $Apply }
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 12105 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
            }
            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should -Match 'installierbar \(Store-managed\): 0'
            $log | Should -Match 'Microsoft Store Updates uebersprungen'
        }

        It 'berechnet das Installationslimit aus dem installierbaren Store-Anteil (echte gemischte Suche)' {
            Initialize-StoreTest
            $esc = [char]27
            $headerLine = "$esc[38;5;8m" + '── ' + "$esc[38;5;69m" + 'Updates available (2 found)' + "$esc[38;5;8m" + (' ' + ('─' * 64)) + "$esc[0m"
            $script:StoreTestResponses[0].Output = @(
                'Checking for updates…'
                ''
                $headerLine
                ''
                "$esc[38;5;189m" + 'Store-managed update available' + "$esc[0m"
                '│ Windows Web Experience │ Microsoft Windows │ 526.28801.50.0 │ 2026-11-02 │'
                "$esc[38;5;189m" + 'External application updates available' + "$esc[0m"
                '│ KeePassXC │ KeePassXC Team │ 2.7.12  │ 2026-11-10 │'
                ''
                "Would you like to install the 1 Store update(s) now? $esc[38;5;12m" + '[y/n]' + "$esc[0m" + "$esc[38;5;2m" + '(y)' + "$esc[0m" + ': '
            ) -join "`r`n"

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should -Not -Throw

            ($script:StoreTestInvocations.Timeout -join '|') | Should -Be '60|300|30'
        }

        It 'schliesst den Schritt ab, wenn nach der Installation nur externe Anwendungen verbleiben' {
            Initialize-StoreTest
            $esc = [char]27
            $script:StoreTestResponses[2].Output = @(
                'Checking for updates…'
                "$esc[38;5;69m" + 'Updates available (1 found)' + "$esc[0m"
                "$esc[38;5;189m" + 'External application updates available' + "$esc[0m"
                '│ KeePassXC │ KeePassXC Team │ 2.7.12 │ 2026-11-10 │'
            ) -join "`r`n"

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false -WarningAction SilentlyContinue } | Should -Not -Throw

            $script:StoreTestCliCalls | Should -Be 3
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter {
                $EventId -eq 12105 -and $EntryType -eq [System.Diagnostics.EventLogEntryType]::Warning
            }
            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should -Match 'Microsoft Store Updates erledigt'
            $log | Should -Match '1 externe Anwendung\(en\) verbleiben'
        }

        It 'bricht ab, wenn die Nachkontrolle weiterhin installierbare Store-Updates meldet' {
            Initialize-StoreTest
            $script:StoreTestResponses[2].Output = @(
                'Checking for updates…'
                'Updates available (1 found)'
                'Store-managed update available'
                '│ Test.App │ Microsoft Corporation │ 3.0.0.0 │ 2026-11-10 │'
                'Would you like to install the 1 Store update(s) now? [y/n] (y): '
            ) -join "`r`n"

            $thrown = $null

            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Not -BeNullOrEmpty

            $script:StoreTestCliCalls | Should -Be 3
            Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 12106 }
            (Get-Content -LiteralPath $script:StoreTestLog -Raw) | Should -Not -Match 'Microsoft Store Updates erledigt'
        }

        It 'behandelt als veraltetes Angebot, wenn die Nachkontrolle eine gleiche oder aeltere Version listet' {
            Initialize-StoreTest
            $script:StoreTestResponses[2].Output = @(
                'Checking for updates…'
                'Updates available (1 found)'
                'Store-managed update available'
                '│ Test.App │ Microsoft Corporation │ 2.0.0.0 │ 2026-11-10 │'
                'Would you like to install the 1 Store update(s) now? [y/n] (y): '
            ) -join "`r`n"

            $thrown = $null
            try { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } catch { $thrown = $_.Exception.Message }

            $thrown | Should -Be $null

            $script:StoreTestCliCalls | Should -Be 3
            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should -Match 'veraltete'
            $log | Should -Match 'Microsoft Store Updates erledigt'
        }

        It 'entfernt die interaktive Rueckfrage der Store-CLI aus dem Log' {
            Initialize-StoreTest
            $script:StoreTestResponses[0].Output = @(
                'Checking for updates…'
                'Updates available (1 found)'
                'Store-managed update available'
                '│ Microsoft To Do │ Microsoft Corporation │ 0.178.8571.0 │ 2026-09-23 │'
                'Would you like to install the 1 Store update(s) now? [y/n] (y): '
                'Failed to read input in non-interactive mode.'
            ) -join "`r`n"

            { Update-StoreApplication -LogPath $script:StoreTestLog -Confirm:$false } | Should -Not -Throw

            $log = Get-Content -LiteralPath $script:StoreTestLog -Raw
            $log | Should -Not -Match 'Failed to read input'
            $log | Should -Not -Match 'Would you like to install'
            # Der Hinweis erscheint genau einmal, obwohl Suche und Nachkontrolle
            # die Meldung liefern koennten.
            ([regex]::Matches($log, 'nicht-interaktiven Betrieb')).Count | Should -Be 1
            $log | Should -Match 'Microsoft To Do'
        }
    }
}

Describe 'Remove-StoreCliInteractivePrompt' {
    InModuleScope WinMaintenance {
        It 'entfernt Rueckfrage und Nicht-Interaktiv-Meldung' {
            $output = @(
                'Updates available (1 found)'
                'Would you like to install the 1 Store update(s) now? [y/n] (y): '
                'Failed to read input in non-interactive mode.'
                'Ende'
            ) -join "`r`n"

            $cleaned = Remove-StoreCliInteractivePrompt -Output $output

            $cleaned | Should -Match 'Updates available \(1 found\)'
            $cleaned | Should -Match 'Ende'
            $cleaned | Should -Not -Match 'Would you like'
            $cleaned | Should -Not -Match 'Failed to read'
        }

        It 'laesst Ausgaben ohne Rueckfrage unveraendert' {
            $clean = "Checking for updates.`r`n`r`nNo updates found."

            (Remove-StoreCliInteractivePrompt -Output $clean) | Should -Be $clean
        }

        It 'gibt eine leere Ausgabe unveraendert zurueck' {
            (Remove-StoreCliInteractivePrompt -Output '') | Should -Be ''
        }
    }
}

Describe 'Get-StoreManagedUpdateOffer' {
    InModuleScope WinMaintenance {
        It 'liest Name und Version aus der Store-managed-Tabelle' {
            $fixture = @(
                'Updates available (2 found)'
                'Store-managed updates available for bulk installation'
                '│ Name │ Publisher │ Version │ Date │'
                '│ PowerShell │ Microsoft Corporation │ 7.6.9.0 │ 2026-10-26 │'
                '│ Windows Sandbox │ Microsoft Windows │ 0.8.107.0 │ 2026-07-15 │'
                '└────────────────────────────────────────────────────┘'
                'External application updates available'
                '│ KeePassXC │ Team │ 2.7.12 │ 2026-11-10 │'
            ) -join "`r`n"
            $offers = @(Get-StoreManagedUpdateOffer -Output $fixture)
            $offers.Count | Should -Be 2
            $offers[0].Name | Should -Be 'PowerShell'
            $offers[0].Version | Should -Be '7.6.9.0'
            $offers[1].Name | Should -Be 'Windows Sandbox'
            $offers[1].Version | Should -Be '0.8.107.0'
        }

        It 'liefert ohne Abschnitt eine leere Liste' {
            @(Get-StoreManagedUpdateOffer -Output 'No updates found.').Count | Should -Be 0
        }

        It 'ignoriert ANSI-Codes' {
            $esc = [char]27
            $fixture = "$esc[38;5;189mStore-managed update available$esc[0m`r`n│ PowerShell │ Microsoft Corporation │ 7.6.9.0 │ 2026-10-26 │"
            $offers = @(Get-StoreManagedUpdateOffer -Output $fixture)
            $offers.Count | Should -Be 1
            $offers[0].Version | Should -Be '7.6.9.0'
        }
    }
}

Describe 'Test-StoreUpdateOfferStale' {
    InModuleScope WinMaintenance {
        BeforeAll {
            function Get-StaleTestInstalled {
                @(
                    [pscustomobject]@{ Name = 'Microsoft.PowerShell'; Version = '7.7.0.0' }
                    [pscustomobject]@{ Name = 'MicrosoftWindows.WindowsSandbox'; Version = '0.8.114.0' }
                )
            }
        }

        It 'erkennt ein aelteres Angebot als veraltet' {
            Test-StoreUpdateOfferStale -Name 'PowerShell' -Version '7.6.9.0' -InstalledPackage (Get-StaleTestInstalled) | Should -Be $true
        }

        It 'erkennt eine gleiche Version als veraltet' {
            Test-StoreUpdateOfferStale -Name 'PowerShell' -Version '7.7.0.0' -InstalledPackage (Get-StaleTestInstalled) | Should -Be $true
        }

        It 'erkennt ein neueres Angebot als echt' {
            Test-StoreUpdateOfferStale -Name 'PowerShell' -Version '7.8.0.0' -InstalledPackage (Get-StaleTestInstalled) | Should -Be $false
        }

        It 'erkennt Windows Sandbox als veraltet' {
            Test-StoreUpdateOfferStale -Name 'Windows Sandbox' -Version '0.8.107.0' -InstalledPackage (Get-StaleTestInstalled) | Should -Be $true
        }

        # Live-Fall 14.11.2026: Die Store-CLI nennt den deutschen
        # Anzeigenamen, das Appx-Paket heisst englisch. Der vollstaendige
        # Name passt auf keiner Seite, die Wortfolge 'AVC Encoder' schon.
        It 'ordnet einen lokalisierten Anzeigenamen ueber eine Wortfolge zu' {
            $installed = @(
                [pscustomobject]@{ Name = 'Microsoft.AVCEncoderVideoExtension'; Version = '1.1.57.0' }
            )
            Test-StoreUpdateOfferStale -Name 'AVC Encoder-Videoerweiterung' -Version '1.1.47.0' -InstalledPackage $installed | Should -Be $true
        }

        It 'meldet ein lokalisiertes Angebot mit neuerer Version als echt' {
            $installed = @(
                [pscustomobject]@{ Name = 'Microsoft.AVCEncoderVideoExtension'; Version = '1.1.57.0' }
            )
            Test-StoreUpdateOfferStale -Name 'AVC Encoder-Videoerweiterung' -Version '1.1.58.0' -InstalledPackage $installed | Should -Be $false
        }

        It 'meldet ein lokalisiertes Angebot mit aelterer Installation als echt' {
            $installed = @(
                [pscustomobject]@{ Name = 'Microsoft.AVCEncoderVideoExtension'; Version = '1.1.46.0' }
            )
            Test-StoreUpdateOfferStale -Name 'AVC Encoder-Videoerweiterung' -Version '1.1.47.0' -InstalledPackage $installed | Should -Be $false
        }

        It 'ordnet auch eine Wortfolge aus dem hinteren Teil des Namens zu' {
            $installed = @(
                [pscustomobject]@{ Name = 'MicrosoftWindows.Client.WebExperience'; Version = '526.28801.60.0' }
            )
            Test-StoreUpdateOfferStale -Name 'Windows Web Experience' -Version '526.28801.50.0' -InstalledPackage $installed | Should -Be $true
        }

        It 'lehnt eine mehrdeutige Wortfolge ab' {
            $installed = @(
                [pscustomobject]@{ Name = 'Microsoft.AVCEncoderVideoExtension'; Version = '1.2.0.0' }
                [pscustomobject]@{ Name = 'Contoso.AVCEncoderExtra'; Version = '1.2.0.0' }
            )
            Test-StoreUpdateOfferStale -Name 'AVC Encoder-Videoerweiterung' -Version '1.1.0.0' -InstalledPackage $installed | Should -Be $false
        }

        It 'prueft beim vollstaendigen Namen alle Varianten gemeinsam' {
            $installed = @(
                [pscustomobject]@{ Name = 'Microsoft.WindowsTerminal'; Version = '1.22.0.0' }
                [pscustomobject]@{ Name = 'Microsoft.WindowsTerminal.Preview'; Version = '1.23.0.0' }
            )
            Test-StoreUpdateOfferStale -Name 'Windows Terminal' -Version '1.22.0.0' -InstalledPackage $installed | Should -Be $true
        }

        It 'lehnt nicht zuordenbare Angebote ab' {
            Test-StoreUpdateOfferStale -Name 'Unbekannte App' -Version '1.0.0.0' -InstalledPackage (Get-StaleTestInstalled) | Should -Be $false
        }

        It 'lehnt nicht parsebare Versionen ab' {
            Test-StoreUpdateOfferStale -Name 'PowerShell' -Version 'unbekannt' -InstalledPackage (Get-StaleTestInstalled) | Should -Be $false
        }

        It 'lehnt leere Paketlisten ab' {
            Test-StoreUpdateOfferStale -Name 'PowerShell' -Version '7.6.9.0' -InstalledPackage @() | Should -Be $false
        }
    }
}

Describe 'Get-StoreUpdateCount (Suchausgabe-Auswertung)' {
    InModuleScope WinMaintenance {
        BeforeAll {
            $esc = [char]27

            $script:mixedHeader = "$esc[38;5;8m" + '── ' + "$esc[38;5;69m" + 'Updates available (2 found)' + "$esc[38;5;8m" + (' ' + ('─' * 64)) + "$esc[0m"

            $script:bulkHeader = "$esc[38;5;8m" + '── ' + "$esc[38;5;69m" + 'Updates available (14 found)' + "$esc[38;5;8m" + (' ' + ('─' * 62)) + "$esc[0m"

            $script:bulkPrompt = "Would you like to install the 13 Store update(s) now? $esc[38;5;12m" + '[y/n]' + "$esc[0m" + "$esc[38;5;2m" + '(y)' + "$esc[0m" + ': '

            $script:mixedPrompt = "Would you like to install the 1 Store update(s) now? $esc[38;5;12m" + '[y/n]' + "$esc[0m" + "$esc[38;5;2m" + '(y)' + "$esc[0m" + ': '
        }

        # Die gemischte echte Suchausgabe vom 10.11.2026 (Web Experience Pack = Store-managed,
        # KeePassXC = externe Anwendung), mit ANSI-Farbcodes wie in der Live-Aufnahme.

        It 'liest Gesamt- und installierbare Anzahl aus der echten gemischten Suche' {
            $output = @(
                'Checking for updates…'
                ''
                $mixedHeader
                ''
                "$esc[38;5;189m" + 'Store-managed update available' + "$esc[0m"
                '│ Windows Web Experience │ Microsoft Windows │ 526.28801.50.0 │ 2026-11-02 │'
                "$esc[38;5;189m" + 'External application updates available' + "$esc[0m"
                '│ KeePassXC │ KeePassXC Team │ 2.7.12  │ 2026-11-10 │'
                ''
                $mixedPrompt
            ) -join "`r`n"

            $result = Get-StoreUpdateCount -Output $output
            $result.TotalCount | Should -Be 2
            $result.InstallableCount | Should -Be 1
        }

        It 'liest die gleichen Zahlen ohne ANSI-Codes und mit CR/LF gemischt' {
            $output = @(
                'Checking for updates…'
                '── ' + 'Updates available (2 found)' + ' ' + ('─' * 64)
                'Store-managed update available'
                'External application updates available' + "`r"
                'Would you like to install the 1 Store update(s) now? [y/n] (y): '
            ) -join "`r`n"

            $result = Get-StoreUpdateCount -Output $output
            $result.TotalCount | Should -Be 2
            $result.InstallableCount | Should -Be 1
        }

        It 'liest den Bulk-Run mit 13 installierbaren Updates bei 14 gefundenen' {
            $output = @(
                'Checking for updates…'
                ''
                $bulkHeader
                ''
                'Store-managed updates available for bulk installation'
                '│ App-Installer │ Microsoft Corporation │ 1.29.380.0 │ 2026-09-18 │'
                '│ Microsoft Store │ Microsoft Corporation │ 22609.1401.12.0 │ 2026-11-06 │'
                'External application updates available'
                '│ KeePassXC │ KeePassXC Team │ 2.7.12 │ 2026-11-10 │'
                ''
                $bulkPrompt
            ) -join "`r`n"

            $result = Get-StoreUpdateCount -Output $output
            $result.TotalCount | Should -Be 14
            $result.InstallableCount | Should -Be 13
        }

        It 'nimmt ohne Installationshinweis konservativ die Kopfanzahl als installierbar an' {
            $result = Get-StoreUpdateCount -Output 'Updates available (2 found)'
            $result.TotalCount | Should -Be 2
            $result.InstallableCount | Should -Be 2
        }

        It 'erkennt eine rein externe Aufzaelung als nicht installierbar' {
            $output = @(
                'Checking for updates…'
                "$esc[38;5;69m" + 'Updates available (1 found)' + "$esc[0m"
                'External application updates available'
                'These applications must be updated manually.'
                '│ KeePassXC │ KeePassXC Team │ 2.7.12 │ 2026-11-10 │'
            ) -join "`r`n"

            $result = Get-StoreUpdateCount -Output $output
            $result.TotalCount | Should -Be 1
            $result.InstallableCount | Should -Be 0
        }

        It 'liest einen Installationshinweis mit Null installierbaren Updates' {
            $output = @(
                '── ' + 'Updates available (1 found)' + ' ' + ('─' * 60)
                'External application updates available'
                '│ KeePassXC │ KeePassXC Team │ 2.7.12 │ 2026-11-10 │'
                'Would you like to install the 0 Store update(s) now? [y/n] (y): '
            ) -join "`r`n"

            $result = Get-StoreUpdateCount -Output $output
            $result.TotalCount | Should -Be 1
            $result.InstallableCount | Should -Be 0
        }

        It 'meldet 0/0 fuer alle bekannten keine-Updates-Formulierungen' {
            foreach ($text in @('No updates found.', 'No updates were found!', 'Keine Updates gefunden.', 'Keine Aktualisierungen verfügbar.')) {
                $result = Get-StoreUpdateCount -Output $text
                $result.TotalCount | Should -Be 0
                $result.InstallableCount | Should -Be 0
            }
        }

        It 'wirft bei einer Antwort ohne erkennbare Kopfzeile' {
            $thrown = $null
            try { Get-StoreUpdateCount -Output 'Updates available: Test.App' } catch { $thrown = $_.Exception.Message }
            $thrown | Should -Not -BeNullOrEmpty
            # Tabellenzeilen ohne Kopfzeile zaehlen nie.
            $thrown = $null
            try { Get-StoreUpdateCount -Output ('│ Test.App │ 2.0.0.0 │' + "`r`n" + '│ Next.App │ 1.0.0.0 │') } catch { $thrown = $_.Exception.Message }
            $thrown | Should -Not -BeNullOrEmpty
        }

        It 'wirft bei mehr als einem Installationshinweis oder einem widerspruechlichen Anteil' {
            $doubled = @($mixedPrompt, $mixedPrompt) -join "`r`n"
            $thrown = $null
            try { Get-StoreUpdateCount -Output ($mixedHeader + $doubled) } catch { $thrown = $_.Exception.Message }
            $thrown | Should -Not -BeNullOrEmpty

            $overCount = @(
                '── ' + 'Updates available (2 found)' + ' ' + ('─' * 60)
                'Would you like to install the 3 Store update(s) now? [y/n] (y): '
            ) -join "`r`n"
            $thrown = $null
            try { Get-StoreUpdateCount -Output $overCount } catch { $thrown = $_.Exception.Message }
            $thrown | Should -Not -BeNullOrEmpty
        }

        It 'wirft bei leeren oder Leerraum-Antworten' {
            $thrown = $null
            try { Get-StoreUpdateCount -Output '' } catch { $thrown = $_.Exception.Message }
            $thrown | Should -Not -BeNullOrEmpty
            $thrown = $null
            try { Get-StoreUpdateCount -Output " `r`n`t " } catch { $thrown = $_.Exception.Message }
            $thrown | Should -Not -BeNullOrEmpty
        }
    }
}

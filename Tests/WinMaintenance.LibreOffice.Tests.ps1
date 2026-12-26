# Unit-Tests fuer LibreOffice-Updates innerhalb der vorhandenen
# Release-Linie (Get-LibreOfficeLatestPatch, Get-LibreOfficeInstallation,
# Update-LibreOffice), kompatibel mit Pester 6 unter Windows PowerShell 5.1
# und PowerShell 7. Netzwerk, MSI-Installation, Prozesse und Ereignisprotokoll
# werden simuliert.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Get-LibreOfficeLatestPatch' {

    InModuleScope WinMaintenance {

        It 'waehlt die hoechste Patch-Version derselben Release-Linie' {
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    Content = '<a href="26.2.7/">26.2.7/</a><a href="26.8.3/">26.8.3/</a><a href="26.8.4/">26.8.4/</a><a href="25.2.1/">25.2.1/</a>'
                }
            }

            (Get-LibreOfficeLatestPatch -Branch '26.8') | Should -Be '26.8.4'
            (Get-LibreOfficeLatestPatch -Branch '26.2') | Should -Be '26.2.7'
        }

        It 'liefert $null, wenn keine stabile Version der Linie vorliegt' {
            Mock Invoke-WebRequest {
                [pscustomobject]@{
                    Content = '<a href="26.8.4/">26.8.4/</a><a href="26.2.7/">26.2.7/</a>'
                }
            }

            (Get-LibreOfficeLatestPatch -Branch '24.2') | Should -BeNullOrEmpty
        }
    }
}

Describe 'Get-LibreOfficeInstallation' {

    InModuleScope WinMaintenance {

        It 'erkennt Version, Pfad und Help-Pack-Sprachen aus den help-Verzeichnissen' {
            $installDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_lo_inst_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path (Join-Path $installDir 'help\de') -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $installDir 'help\fr') -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $installDir 'help\notizen') -Force | Out-Null
            $script:loTestInstallDir = $installDir
            try {
                Mock Get-ItemProperty {
                    param($Path)
                    if ([string]$Path -like '*WOW6432Node*') {
                        return @(
                            [pscustomobject]@{ DisplayName = 'LibreOffice 26.8.3.1'; InstallLocation = $script:loTestInstallDir },
                            [pscustomobject]@{ DisplayName = 'LibreOffice 26.8 Help Pack (German)' }
                        )
                    }
                    return @()
                }

                $result = Get-LibreOfficeInstallation

                $null -ne $result | Should -Be $true
                [string]$result.Version | Should -Be '26.8.3.1'
                $result.InstallDir | Should -Be $installDir
                ($result.HelpLanguages -join ',') | Should -Be 'de,fr'
            }
            finally {
                Remove-Item -LiteralPath $installDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'leitet Help-Sprachen ersatzweise aus der Registry ab und ignoriert unbekannte Namen' {
            $installDir = Join-Path ([IO.Path]::GetTempPath()) ('wmint_lo_inst_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $installDir -Force | Out-Null
            $script:loTestInstallDir = $installDir
            try {
                Mock Get-ItemProperty {
                    param($Path)
                    if ([string]$Path -like '*WOW6432Node*') {
                        return @(
                            [pscustomobject]@{ DisplayName = 'LibreOffice 26.2.7'; InstallLocation = $script:loTestInstallDir },
                            [pscustomobject]@{ DisplayName = 'LibreOffice 26.2 Help Pack (German)' },
                            [pscustomobject]@{ DisplayName = 'LibreOffice 26.2 Help Pack (French)' },
                            [pscustomobject]@{ DisplayName = 'LibreOffice 26.2 Help Pack (Klingon)' }
                        )
                    }
                    return @()
                }

                $result = Get-LibreOfficeInstallation

                $null -ne $result | Should -Be $true
                [string]$result.Version | Should -Be '26.2.7'
                ($result.HelpLanguages -join ',') | Should -Be 'de,fr'
            }
            finally {
                Remove-Item -LiteralPath $installDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-LibreOffice' {

    InModuleScope WinMaintenance {

        BeforeEach {
            $script:loLog = Join-Path ([IO.Path]::GetTempPath()) ('wmint_lo_' + [guid]::NewGuid().ToString('N') + '.log')
            $script:loEvents = New-Object System.Collections.ArrayList
            $script:loMsiCalls = New-Object System.Collections.ArrayList
            $script:loBranches = New-Object System.Collections.ArrayList
            $script:loMainExit = 0
            $script:loHelpExit = 0
            $script:loRunning = $false
            $script:loInstall = [pscustomobject]@{
                Version = [version]'26.8.3.1'
                InstallDir = 'C:\Test\LibreOffice'
                HelpLanguages = @('de', 'fr')
            }
            $script:loLatest = '26.8.4'

            Mock Write-MaintenanceEvent {
                param($Message, $EventID, $Type)
                $script:loEvents.Add([pscustomobject]@{ Message = [string]$Message; EventID = $EventID; Type = $Type }) | Out-Null
            }
            Mock Write-Warning { }
            Mock Get-LibreOfficeInstallation { $script:loInstall }
            Mock Get-Process {
                if ($script:loRunning) { [pscustomobject]@{ ProcessName = 'soffice.bin' } } else { @() }
            }
            Mock Get-LibreOfficeLatestPatch {
                param($Branch)
                $script:loBranches.Add([string]$Branch) | Out-Null
                return $script:loLatest
            }
            Mock Invoke-WebRequest {
                param($Uri, $OutFile)
                $text = [string]$Uri
                if ($text -match 'helppack_de') {
                    if ($script:loHelpDeFails) { throw 'Help-Download kaputt' }
                }
                if ($null -ne $OutFile) {
                    [IO.File]::WriteAllText($OutFile, $text)
                    return
                }
                return [pscustomobject]@{ Content = '' }
            }
            Mock Invoke-LibreOfficeMsiInstall {
                param($MsiPath)
                $script:loMsiCalls.Add([string]$MsiPath) | Out-Null
                if ($MsiPath -match 'helppack') { return [int]$script:loHelpExit }
                return [int]$script:loMainExit
            }
            $script:loHelpDeFails = $false
        }

        AfterEach {
            Remove-Item -LiteralPath $script:loLog -Force -ErrorAction SilentlyContinue
        }

        It 'aktualisiert Hauptpaket und Help Packs nur in der vorhandenen Linie' {
            Mock Get-LibreOfficeLatestPatch {
                param($Branch)
                $script:loBranches.Add([string]$Branch) | Out-Null
                return '26.8.4'
            }

            $result = Update-LibreOffice -LogPath $script:loLog

            ($script:loBranches -join ',') | Should -Be '26.8'
            $result.Status | Should -Be 'erledigt'
            $result.Updated | Should -Be $true
            $script:loMsiCalls.Count | Should -Be 3
            $names = @($script:loMsiCalls | ForEach-Object { Split-Path -Leaf $_ })
            ($names -contains 'LibreOffice_26.8.4_Win_x86-64.msi') | Should -Be $true
            ($names -contains 'LibreOffice_26.8.4_Win_x86-64_helppack_de.msi') | Should -Be $true
            ($names -contains 'LibreOffice_26.8.4_Win_x86-64_helppack_fr.msi') | Should -Be $true
            @($names | Where-Object { $_ -match 'helppack_' }).Count | Should -Be 2
            @($script:loEvents | Where-Object { $_.EventID -eq 10305 }).Count | Should -Be 0
        }

        It 'meldet keine neue Version derselben Linie als aktuell' {
            $script:loLatest = '26.8.3.1'

            $result = Update-LibreOffice -LogPath $script:loLog

            $result.Status | Should -Be 'aktuell'
            $result.Updated | Should -Be $false
            $script:loMsiCalls.Count | Should -Be 0
        }

        It 'ueberspringt ohne stabile Zielversion mit Warnung 10305' {
            $script:loLatest = $null

            $result = Update-LibreOffice -LogPath $script:loLog

            $result.Status | Should -Be 'uebersprungen'
            $script:loMsiCalls.Count | Should -Be 0
            $warnings = @($script:loEvents | Where-Object { $_.EventID -eq 10305 })
            $warnings.Count | Should -Be 1
            $warnings[0].Message | Should -Match 'keine stabile Patch-Version'
        }

        It 'ueberspringt bei laufendem LibreOffice mit Warnung' {
            $script:loRunning = $true

            $result = Update-LibreOffice -LogPath $script:loLog

            $result.Status | Should -Be 'uebersprungen'
            $script:loBranches.Count | Should -Be 0
            $script:loMsiCalls.Count | Should -Be 0
            @($script:loEvents | Where-Object { $_.EventID -eq 10305 -and $_.Message -match 'laeuft' }).Count | Should -Be 1
        }

        It 'ueberspringt ohne Installation still' {
            Mock Get-LibreOfficeInstallation { $null }

            $result = Update-LibreOffice -LogPath $script:loLog

            $result.Status | Should -Be 'uebersprungen'
            $result.Reason | Should -Match 'nicht installiert'
            @($script:loEvents | Where-Object { $_.EventID -eq 10305 }).Count | Should -Be 0
        }

        It 'meldet einen Download-Fehler als Warnung und installiert nichts' {
            Mock Invoke-WebRequest { throw 'Netzwerk weg' }

            $result = Update-LibreOffice -LogPath $script:loLog

            $result.Status | Should -Be 'fehlgeschlagen'
            $script:loMsiCalls.Count | Should -Be 0
            $warnings = @($script:loEvents | Where-Object { $_.EventID -eq 10305 })
            $warnings.Count | Should -Be 1
            $warnings[0].Message | Should -Match 'Download .* fehlgeschlagen'
        }

        It 'akzeptiert Exit-Code 3010 des Hauptpakets als Erfolg mit Neustarthinweis' {
            $script:loMainExit = 3010

            $result = Update-LibreOffice -LogPath $script:loLog

            $result.Status | Should -Be 'erledigt'
            $result.Updated | Should -Be $true
            $log = Get-Content -LiteralPath $script:loLog -Raw
            $log | Should -Match 'Neustart erforderlich, Exit-Code 3010'
            $script:loMsiCalls.Count | Should -Be 3
        }

        It 'bricht bei MSI-Fehler des Hauptpakets mit Warnung ab' {
            $script:loMainExit = 1603

            $result = Update-LibreOffice -LogPath $script:loLog

            $result.Status | Should -Be 'fehlgeschlagen'
            $result.Reason | Should -Match 'Exit-Code 1603'
            $script:loMsiCalls.Count | Should -Be 1
            @($script:loEvents | Where-Object { $_.EventID -eq 10305 -and $_.Message -match 'Exit-Code 1603' }).Count | Should -Be 1
        }

        It 'aktualisiert die uebrigen Help Packs nach einem Help-Pack-Fehler weiter' {
            $script:loHelpDeFails = $true

            $result = Update-LibreOffice -LogPath $script:loLog

            $result.Status | Should -Be 'erledigt'
            $result.Updated | Should -Be $true
            $names = @($script:loMsiCalls | ForEach-Object { Split-Path -Leaf $_ })
            ($names -contains 'LibreOffice_26.8.4_Win_x86-64_helppack_fr.msi') | Should -Be $true
            @($script:loEvents | Where-Object { $_.EventID -eq 10305 -and $_.Message -match 'Help Pack' }).Count | Should -Be 1
        }

        It 'liefert bei -WhatIf ein Abbruchobjekt ohne Installation' {
            $result = Update-LibreOffice -LogPath $script:loLog -WhatIf

            $result.Status | Should -Be 'abgebrochen'
            $script:loMsiCalls.Count | Should -Be 0
        }
    }
}

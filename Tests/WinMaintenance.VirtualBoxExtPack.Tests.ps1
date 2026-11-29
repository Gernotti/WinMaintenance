# Pester-Tests fuer das Laden und Installieren des VirtualBox-Extension-Packs.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Geprueft wird:
# - Download mit dem Standard-Dateinamen
# - Rueckfall auf den Dateinamen mit Build-Nummer aus der Verzeichnisliste
#   (die Oracle-Distribution liefert je nach Spiegel nur diesen Namen aus)
# - Abbruch mit Status 'uebersprungen', wenn kein Name erreichbar ist
# - Abbruch mit Status 'fehlgeschlagen' bei abweichender Pruefsumme

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Install-VirtualBoxExtensionPack' {

    InModuleScope WinMaintenance {

        BeforeAll {
            function New-TestLogPath {
                [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
                    Justification = 'Testdaten-Factory; veraendert keinen Systemzustand.')]
                param()
                return (Join-Path ([IO.Path]::GetTempPath()) ('wmint_vbox_' + [guid]::NewGuid().ToString('N') + '.log'))
            }
        }

        It 'laedt und installiert das Extension Pack mit Standardnamen' {
            Mock Get-FileHash { [pscustomobject]@{ Hash = ('A' * 64) } }
            Mock Invoke-WebRequest {
                param($Uri, $OutFile)
                if ($Uri -like '*SHA256SUMS') {
                    return [pscustomobject]@{ Content = ('A' * 64) + "  Oracle_VM_VirtualBox_Extension_Pack-7.2.22.vbox-extpack" }
                }
                Set-Content -LiteralPath $OutFile -Value 'extpack' -NoNewline
            }

            $vboxManage = 'wmint_vboxmanage_ok'
            $global:LASTEXITCODE = 0
            function global:wmint_vboxmanage_ok { $global:LASTEXITCODE = 0; return 'Successfully installed' }

            $logFile = New-TestLogPath
            try {
                $result = Install-VirtualBoxExtensionPack -VBoxManagePath $vboxManage -Version '7.2.22' -LogPath $logFile

                $result.Status | Should -Be 'installiert'
                $result.Version | Should -Be '7.2.22'
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'Pruefsumme stimmt'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath 'function:global:wmint_vboxmanage_ok' -Force -ErrorAction SilentlyContinue
            }
        }

        It 'weicht auf den Dateinamen mit Build-Nummer aus' {
            Mock Get-FileHash { [pscustomobject]@{ Hash = ('B' * 64) } }
            Mock Invoke-WebRequest {
                param($Uri, $OutFile)
                if ($Uri -like '*SHA256SUMS') {
                    return [pscustomobject]@{ Content = ('B' * 64) + "  Oracle_VirtualBox_Extension_Pack-7.2.22-175245.vbox-extpack" }
                }
                if ($Uri -like '*/7.2.22/') {
                    $html = '<a href="Oracle_VirtualBox_Extension_Pack-7.2.22.vbox-extpack">a</a>'
                    $html += '<a href="Oracle_VirtualBox_Extension_Pack-7.2.22-175245.vbox-extpack">b</a>'
                    return [pscustomobject]@{ Content = $html }
                }
                if ($Uri -like '*-175245.vbox-extpack') {
                    Set-Content -LiteralPath $OutFile -Value 'extpack' -NoNewline
                    return
                }
                throw '404 Not Found'
            }

            $vboxManage = 'wmint_vboxmanage_ok2'
            function global:wmint_vboxmanage_ok2 { $global:LASTEXITCODE = 0; return 'Successfully installed' }

            $logFile = New-TestLogPath
            try {
                $result = Install-VirtualBoxExtensionPack -VBoxManagePath $vboxManage -Version '7.2.22' -LogPath $logFile

                $result.Status | Should -Be 'installiert'
                $log = Get-Content -LiteralPath $logFile -Raw
                $log | Should -Match 'alternativen Dateinamen: Oracle_VirtualBox_Extension_Pack-7\.2\.22-175245\.vbox-extpack'
                $log | Should -Match 'Pruefsumme stimmt'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath 'function:global:wmint_vboxmanage_ok2' -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet einen nicht erreichbaren Download als uebersprungen' {
            Mock Invoke-WebRequest { throw '404 Not Found' }

            $logFile = New-TestLogPath
            try {
                $result = Install-VirtualBoxExtensionPack -VBoxManagePath 'VBoxManage.exe' -Version '7.2.22' -LogPath $logFile

                $result.Status | Should -Be 'uebersprungen'
                $result.Reason | Should -Match 'Download fehlgeschlagen'
                $result.Reason | Should -Match '404'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'bricht bei abweichender Pruefsumme ab' {
            Mock Get-FileHash { [pscustomobject]@{ Hash = ('C' * 64) } }
            Mock Invoke-WebRequest {
                param($Uri, $OutFile)
                if ($Uri -like '*SHA256SUMS') {
                    return [pscustomobject]@{ Content = ('D' * 64) + "  Oracle_VM_VirtualBox_Extension_Pack-7.2.22.vbox-extpack" }
                }
                Set-Content -LiteralPath $OutFile -Value 'extpack' -NoNewline
            }

            $logFile = New-TestLogPath
            try {
                $result = Install-VirtualBoxExtensionPack -VBoxManagePath 'VBoxManage.exe' -Version '7.2.22' -LogPath $logFile

                $result.Status | Should -Be 'fehlgeschlagen'
                $result.Reason | Should -Match 'Pruefsumme weicht ab'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }

        It 'installiert nicht, wenn die Pruefsumme nicht abrufbar ist' {
            Mock Get-FileHash { [pscustomobject]@{ Hash = ('E' * 64) } }
            Mock Invoke-WebRequest {
                param($Uri, $OutFile)
                if ($Uri -like '*SHA256SUMS') {
                    throw '503 Service Unavailable'
                }
                Set-Content -LiteralPath $OutFile -Value 'extpack' -NoNewline
            }

            $script:wmint_vbox_nosums_called = $false
            function script:wmint_vboxmanage_nosums { $global:LASTEXITCODE = 0; $script:wmint_vbox_nosums_called = $true }

            $logFile = New-TestLogPath
            try {
                $result = Install-VirtualBoxExtensionPack -VBoxManagePath 'wmint_vboxmanage_nosums' -Version '7.2.22' -LogPath $logFile

                $result.Status | Should -Be 'uebersprungen'
                $result.Reason | Should -Match 'Pruefsumme nicht verfuegbar'
                $script:wmint_vbox_nosums_called | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath 'Function:\wmint_vboxmanage_nosums' -Force -ErrorAction SilentlyContinue
                Remove-Variable -Name wmint_vbox_nosums_called -Scope Script -ErrorAction SilentlyContinue
            }
        }

        It 'installiert nicht, wenn die Pruefsummenliste das Paket nicht nennt' {
            Mock Invoke-WebRequest {
                param($Uri, $OutFile)
                if ($Uri -like '*SHA256SUMS') {
                    return [pscustomobject]@{ Content = ('F' * 64) + "  Oracle_VM_VirtualBox_Extension_Pack-7.2.21.vbox-extpack" }
                }
                Set-Content -LiteralPath $OutFile -Value 'extpack' -NoNewline
            }

            $logFile = New-TestLogPath
            try {
                $result = Install-VirtualBoxExtensionPack -VBoxManagePath 'VBoxManage.exe' -Version '7.2.22' -LogPath $logFile

                $result.Status | Should -Be 'uebersprungen'
                $result.Reason | Should -Match 'Pruefsumme nicht verfuegbar'
            }
            finally {
                Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

# Pester-Tests fuer JDownloader und BleachBit (Schritte 20 und 21).
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines.
# Die echten Programme werden nicht gestartet; Installationen liegen in
# temporaeren Ordnern, Prozessabfragen sind gemockt.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'Get-JDownloaderInstallation' {

    InModuleScope WinMaintenance {

        It 'liest Pfad, Revision und Build-Datum' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_jd_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path (Join-Path $root 'update\versioninfo\JD') -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $root 'JDownloader.jar') -Value '' -Encoding Ascii
            Set-Content -LiteralPath (Join-Path $root 'build.json') -Encoding Ascii -Value '{"JDownloaderRevision":50639,"buildDate":"Mon Nov 09 18:18:55 CET 2026"}'
            Set-Content -LiteralPath (Join-Path $root 'update\versioninfo\JD\rev') -Value '19202' -Encoding Ascii
            Mock Get-CimInstance { @() }

            try {
                $installation = Get-JDownloaderInstallation -Path $root

                $installation.Path.TrimEnd('\') | Should -Be ($root.TrimEnd('\'))
                $installation.Revision | Should -Be '19202'
                $installation.BuildDate | Should -Be 'Mon Nov 09 18:18:55 CET 2026'
                $installation.Running | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert ohne JDownloader.jar nichts' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_jd_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            try {
                (Get-JDownloaderInstallation -Path $root) | Should -Be $null
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-JDownloader' {

    InModuleScope WinMaintenance {

        It 'ueberspringt den Schritt ohne Installation' {
            Mock Get-JDownloaderInstallation { $null }
            Mock Write-EventLog { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_jd_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-JDownloader -LogPath $log -WarningAction SilentlyContinue

                (Get-Content -LiteralPath $log -Raw) | Should -Match 'JDownloader nicht gefunden'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11305 }
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt den Schritt bei laufender Sitzung' {
            Mock Get-JDownloaderInstallation {
                [pscustomobject]@{
                    Path = 'C:\JD'; JarPath = 'C:\JD\JDownloader.jar'; JavaPath = 'java.exe'
                    Revision = '1'; BuildDate = ''; Running = $true
                }
            }
            Mock Write-EventLog { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_jd_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-JDownloader -LogPath $log -WarningAction SilentlyContinue

                (Get-Content -LiteralPath $log -Raw) | Should -Match 'JDownloader laeuft bereits'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11305 }
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Stop-JDownloaderAfterUpdateProcess' {

    InModuleScope WinMaintenance {

        It 'beendet nur Nachfolgeprozesse mit -afterupdate' {
            Mock Get-CimInstance {
                @(
                    [pscustomobject]@{ ProcessId = 100; CommandLine = 'java.exe -jar JDownloader.jar -forceupdate' }
                    [pscustomobject]@{ ProcessId = 200; CommandLine = 'javaw.exe -Djava.awt.headless=true -jar JDownloader.jar -afterupdate' }
                    [pscustomobject]@{ ProcessId = 300; CommandLine = 'javaw.exe -jar JDownloader.jar -afterupdate' }
                    [pscustomobject]@{ ProcessId = 400; CommandLine = 'javaw.exe -jar Andere.jar -afterupdate' }
                )
            }
            Mock Stop-Process { }

            $stopped = Stop-JDownloaderAfterUpdateProcess -ExcludeProcessId @(200)

            $stopped | Should -Be 1
            Should -Invoke Stop-Process -Times 1 -Exactly -Scope It -ParameterFilter { $Id -eq 300 }
        }

        It 'meldet ohne Treffer null beendete Prozesse' {
            Mock Get-CimInstance { @() }
            Mock Stop-Process { }

            (Stop-JDownloaderAfterUpdateProcess) | Should -Be 0
            Should -Invoke Stop-Process -Times 0 -Exactly -Scope It
        }
    }
}

Describe 'Get-JDownloaderUpdateLogState' {

    InModuleScope WinMaintenance {

        It 'erkennt eine abgeschlossene Pruefung trotz zwischenzeitlicher 400-Antwort' {
            $text = @'
POST /jcgi/batch?jobs=SESSION_INIT HTTP/1.1
HTTP/1.1 400 Bad Request
Invalid Response Code: org.appwork.utils.net.BasicHTTP.InvalidResponseCode: Invalid ResponseCode: 400
Session Init: Unsupported Server:update.jdownloader.org
GET /jcgi/pkg?st=0 HTTP/1.1
HTTP/1.1 200 OK
 "status"       : "OK"
[org.jdownloader.update.DefaultCallbackHandler(onResults)] -> Confirmed: false
[org.jdownloader.update.DefaultCallbackHandler(onResults)] -> empty
'@

            $state = Get-JDownloaderUpdateLogState -Text $text

            $state.Completed | Should -Be $true
            $state.ServerRejected | Should -Be '400'
        }

        It 'meldet eine Ablehnung ohne abgeschlossene Pruefung' {
            $text = @'
POST /jcgi/batch?jobs=SESSION_INIT HTTP/1.1
HTTP/1.1 503 Service Unavailable
Invalid Response Code: org.appwork.utils.net.BasicHTTP.InvalidResponseCode: Invalid ResponseCode: 503
'@

            $state = Get-JDownloaderUpdateLogState -Text $text

            $state.Completed | Should -Be $false
            $state.ServerRejected | Should -Be '503'
        }

        It 'liefert ohne Treffer weder Abschluss noch Ablehnung' {
            $state = Get-JDownloaderUpdateLogState -Text 'HTTP/1.1 200 OK'

            $state.Completed | Should -Be $false
            $state.ServerRejected | Should -BeNullOrEmpty
        }

        It 'wertet ein leeres Log ohne Fehler aus' {
            $state = Get-JDownloaderUpdateLogState -Text ''

            $state.Completed | Should -Be $false
            $state.ServerRejected | Should -BeNullOrEmpty
        }
    }
}

Describe 'Get-BleachBitInstallation' {

    InModuleScope WinMaintenance {

        It 'erkennt bleachbit_console.exe und die winapp2.ini im Benutzerprofil' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bb_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $root 'bleachbit_console.exe') -Value '' -Encoding Ascii

            try {
                $installation = Get-BleachBitInstallation -Path $root

                $installation.ConsolePath | Should -Be (Join-Path $root 'bleachbit_console.exe')
                $installation.Winapp2Path | Should -Match 'BleachBit\\cleaners\\winapp2.ini$'
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert ohne bleachbit_console.exe nichts' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bb_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $root -Force | Out-Null
            try {
                (Get-BleachBitInstallation -Path $root) | Should -Be $null
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Update-BleachBitWinapp2' {

    InModuleScope WinMaintenance {

        It 'ueberspringt den Schritt ohne BleachBit' {
            Mock Get-BleachBitInstallation { $null }
            Mock Write-EventLog { }

            $log = Join-Path ([IO.Path]::GetTempPath()) ('wmint_bb_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                Update-BleachBitWinapp2 -LogPath $log -WarningAction SilentlyContinue

                (Get-Content -LiteralPath $log -Raw) | Should -Match 'BleachBit nicht gefunden'
                Should -Invoke Write-EventLog -Times 1 -Exactly -Scope It -ParameterFilter { $EventId -eq 11305 }
            }
            finally {
                Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

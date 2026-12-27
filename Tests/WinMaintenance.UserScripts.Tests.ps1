#pester:no-parallel
# Pester-Tests fuer benutzereigene Skripte (Step 16).

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'
    Import-Module $manifest -Force
}

Describe 'Benutzereigene Skripte: Pfad und Interpreter' {

    InModuleScope WinMaintenance {

        It 'akzeptiert PowerShell- und Windows-Shell-Dateien' {
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_uspath_' + [guid]::NewGuid().ToString('N'))
            try {
                New-Item -ItemType Directory -Path $base -Force | Out-Null
                $ps1 = Join-Path $base 'test.ps1'
                $cmd = Join-Path $base 'test.cmd'
                $vbs = Join-Path $base 'test.vbs'
                Set-Content -LiteralPath $ps1, $cmd, $vbs -Value 'test'
                (Test-UserScriptPath -Path $ps1).Valid | Should -BeTrue
                (Test-UserScriptPath -Path $cmd).Valid | Should -BeTrue
                (Test-UserScriptPath -Path $vbs).Valid | Should -BeTrue
                (Get-UserScriptCommand -Path $ps1).Interpreter | Should -Be 'PowerShell'
                (Get-UserScriptCommand -Path $cmd).Interpreter | Should -Be 'Windows-Batch'
                (Get-UserScriptCommand -Path $vbs).Interpreter | Should -Be 'Windows Script Host'
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'lehnt unbekannte Endungen, Verzeichnisse und Platzhalter ab' {
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_uspath_' + [guid]::NewGuid().ToString('N'))
            try {
                New-Item -ItemType Directory -Path $base -Force | Out-Null
                $txt = Join-Path $base 'test.txt'
                Set-Content -LiteralPath $txt -Value 'test'
                (Test-UserScriptPath -Path $txt).Valid | Should -BeFalse
                (Test-UserScriptPath -Path $base).Valid | Should -BeFalse
                (Test-UserScriptPath -Path (Join-Path $base '*.ps1')).Valid | Should -BeFalse
                (Test-UserScriptPath -Path (Join-Path $base 'fehlt.ps1')).Valid | Should -BeFalse
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Invoke-UserScript: Ausfuehrung' {

    InModuleScope WinMaintenance {

        It 'fuehrt ein PowerShell-Skript im Benutzerkontext aus und protokolliert es' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_usrun_' + [guid]::NewGuid().ToString('N'))
            $logPath = Join-Path $base 'test.log'
            $marker = Join-Path $base 'marker.txt'
            $scriptPath = Join-Path $base 'run.ps1'
            $previousEncoding = [Console]::OutputEncoding
            try {
                New-Item -ItemType Directory -Path $base -Force | Out-Null
                Set-Content -LiteralPath $scriptPath -Encoding UTF8 -Value @(
                    "Set-Content -LiteralPath '$marker' -Value (Get-Location).Path",
                    "Write-Output 'Skript-Ausgabe: Änderung übersprungen'",
                    'exit 0'
                )
                $entries = @([pscustomobject]@{ name = 'Testskript'; path = $scriptPath; admin = $false; enabled = $true })
                # Der Kindprozess schreibt in der OEM-Codepage; ohne echte Konsole
                # wuerde Invoke-ExternalCommandWithTimeout sonst mit der geerbten
                # Console.OutputEncoding des Testhosts dekodieren.
                [Console]::OutputEncoding = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
                $result = Invoke-UserScript -Scripts $entries -LogPath $logPath -TimeoutMinutes 1
                Test-Path -LiteralPath $marker | Should -BeTrue
                (Get-Content -LiteralPath $marker -Raw).Trim() | Should -Be (Get-Item -LiteralPath $base).FullName
                $result.Executed | Should -Be 1
                $result.Failed | Should -Be 0
                $log = [IO.File]::ReadAllText($logPath, [Text.Encoding]::UTF8)
                $log | Should -Match 'Benutzereigenes Skript'
                $log | Should -Match 'Skript-Ausgabe: Änderung übersprungen'
                $log.Contains([char]0xFFFD) | Should -BeFalse
                $log | Should -Match 'Exit-Code 0'
            }
            finally {
                [Console]::OutputEncoding = $previousEncoding
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'uebergibt optionale Parameter mit Leerzeichen und Schaltern an das Skript' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_usparam_' + [guid]::NewGuid().ToString('N'))
            $logPath = Join-Path $base 'test.log'
            $marker = Join-Path $base 'marker.txt'
            $scriptPath = Join-Path $base 'params.ps1'
            try {
                New-Item -ItemType Directory -Path $base -Force | Out-Null
                Set-Content -LiteralPath $scriptPath -Encoding UTF8 -Value @(
                    'param([string]$Name, [switch]$Flag)',
                    "Set-Content -LiteralPath '$marker' -Value (`$Name + '|' + `$Flag)"
                )
                $entries = @([pscustomobject]@{
                        name = 'Parametertest'; path = $scriptPath; admin = $false; enabled = $true
                        parameters = '-Name "Wert mit Leerzeichen" -Flag'
                    })
                $result = Invoke-UserScript -Scripts $entries -LogPath $logPath -TimeoutMinutes 1
                $result.Executed | Should -Be 1
                (Get-Content -LiteralPath $marker -Raw).Trim() | Should -Be 'Wert mit Leerzeichen|True'
                (Get-Content -LiteralPath $logPath -Raw) | Should -Match 'Parameter: -Name "Wert mit Leerzeichen" -Flag'
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fuehrt eine Batchdatei aus' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_usrun_' + [guid]::NewGuid().ToString('N'))
            $logPath = Join-Path $base 'test.log'
            $marker = Join-Path $base 'marker.txt'
            $scriptPath = Join-Path $base 'run.cmd'
            try {
                New-Item -ItemType Directory -Path $base -Force | Out-Null
                Set-Content -LiteralPath $scriptPath -Encoding Ascii -Value @(
                    '@echo off',
                    "echo ok> `"$marker`"",
                    'echo Batch-Ausgabe',
                    'exit /b 0'
                )
                $entries = @([pscustomobject]@{ name = 'Batchskript'; path = $scriptPath; admin = $false; enabled = $true })
                $result = Invoke-UserScript -Scripts $entries -LogPath $logPath -TimeoutMinutes 1
                Test-Path -LiteralPath $marker | Should -BeTrue
                $result.Executed | Should -Be 1
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'fuehrt nach einem Fehler die uebrigen Skripte weiter und scheitert am Ende' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_usrun_' + [guid]::NewGuid().ToString('N'))
            $logPath = Join-Path $base 'test.log'
            $marker = Join-Path $base 'second.txt'
            $first = Join-Path $base 'first.ps1'
            $second = Join-Path $base 'second.ps1'
            try {
                New-Item -ItemType Directory -Path $base -Force | Out-Null
                Set-Content -LiteralPath $first -Encoding UTF8 -Value 'exit 3'
                Set-Content -LiteralPath $second -Encoding UTF8 -Value "Set-Content -LiteralPath '$marker' -Value 'ok'"
                $entries = @(
                    [pscustomobject]@{ name = 'Erstes'; path = $first; admin = $false; enabled = $true },
                    [pscustomobject]@{ name = 'Zweites'; path = $second; admin = $false; enabled = $true }
                )
                $thrown = $null
                try { Invoke-UserScript -Scripts $entries -LogPath $logPath -TimeoutMinutes 1 | Out-Null } catch { $thrown = $_.Exception.Message }
                $thrown | Should -Match 'Erstes'
                Test-Path -LiteralPath $marker | Should -BeTrue
                $log = Get-Content -LiteralPath $logPath -Raw
                $log | Should -Match '1 ausgefuehrt, 1 fehlgeschlagen'
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 11606 }
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'ueberspringt ein Admin-Skript ohne Erhoehung mit Warnung' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_usrun_' + [guid]::NewGuid().ToString('N'))
            $logPath = Join-Path $base 'test.log'
            $marker = Join-Path $base 'marker.txt'
            $scriptPath = Join-Path $base 'admin.ps1'
            try {
                New-Item -ItemType Directory -Path $base -Force | Out-Null
                Set-Content -LiteralPath $scriptPath -Encoding UTF8 -Value "Set-Content -LiteralPath '$marker' -Value 'ok'"
                $entries = @([pscustomobject]@{ name = 'Admins'; path = $scriptPath; admin = $true; enabled = $true })
                $result = Invoke-UserScript -Scripts $entries -LogPath $logPath -TimeoutMinutes 1
                Test-Path -LiteralPath $marker | Should -BeFalse
                $result.Skipped | Should -Be 1
                $result.Executed | Should -Be 0
                Should -Invoke Write-EventLog -Times 1 -Exactly -ParameterFilter { $EventId -eq 11605 }
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'de-eleviert ein Benutzer-Skript bei erhoehtem Lauf' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $true }
            Mock Invoke-UnelevatedCommand { return 0 }
            $script:MaintenanceForceCurrentContext = $false
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_usrun_' + [guid]::NewGuid().ToString('N'))
            $logPath = Join-Path $base 'test.log'
            $scriptPath = Join-Path $base 'user.ps1'
            try {
                New-Item -ItemType Directory -Path $base -Force | Out-Null
                Set-Content -LiteralPath $scriptPath -Encoding UTF8 -Value 'exit 0'
                $entries = @([pscustomobject]@{ name = 'Benutzers'; path = $scriptPath; admin = $false; enabled = $true })
                $result = Invoke-UserScript -Scripts $entries -LogPath $logPath -TimeoutMinutes 1
                $result.Executed | Should -Be 1
                Should -Invoke Invoke-UnelevatedCommand -Times 1 -Exactly -ParameterFilter { $WorkingDirectory -eq $base }
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'beendet ein Skript nach Zeitlimit und zaehlt den Timeout' {
            Mock Write-EventLog { }
            Mock Test-IsElevated { $false }
            $script:MaintenanceForceCurrentContext = $false
            $base = Join-Path ([IO.Path]::GetTempPath()) ('wmint_usrun_' + [guid]::NewGuid().ToString('N'))
            $logPath = Join-Path $base 'test.log'
            $scriptPath = Join-Path $base 'langsam.ps1'
            try {
                New-Item -ItemType Directory -Path $base -Force | Out-Null
                Set-Content -LiteralPath $scriptPath -Encoding UTF8 -Value 'Start-Sleep -Seconds 30'
                $entries = @([pscustomobject]@{ name = 'Langsam'; path = $scriptPath; admin = $false; enabled = $true })
                $thrown = $null
                try { Invoke-UserScript -Scripts $entries -LogPath $logPath -TimeoutMinutes 0.005 | Out-Null } catch { $thrown = $_.Exception.Message }
                $thrown | Should -Match 'Langsam'
                $log = Get-Content -LiteralPath $logPath -Raw
                $log | Should -Match 'Zeitlimit'
                $log | Should -Match '1 mit Zeitueberschreitung'
            }
            finally {
                Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

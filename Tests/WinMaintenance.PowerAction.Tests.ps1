# Pester-Tests fuer die Abschlussaktion (Herunterfahren/Neustart) des Moduls.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").
#
# Invoke-MaintenancePowerAction ist eine Private-Funktion des Moduls und wird
# ueber InModuleScope getestet. Statt shutdown.exe laeuft ein Batch-Hilfsprogramm,
# das die Argumente mitschreibt; der Test fuehrt also nie ein echtes
# Herunterfahren oder einen Neustart aus.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $moduleRoot = Join-Path $repoRoot 'WinMaintenance'

    $manifest = Join-Path $moduleRoot 'WinMaintenance.psd1'

    Import-Module $manifest -Force
}

Describe 'Abschlussaktion nach der Vollwartung' {

    InModuleScope WinMaintenance {

        It 'uebergibt /s fuer Shutdown als einzelnes Argument' {
            $probeDirectory = Join-Path ([IO.Path]::GetTempPath()) ('wmint_power_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $probeDirectory -Force | Out-Null
            try {
                $probePath = Join-Path $probeDirectory 'probe.cmd'
                $argumentPath = Join-Path $probeDirectory 'args.txt'
                Set-Content -LiteralPath $probePath -Encoding ASCII -Value @(
                    '@echo off',
                    ('break > "{0}"' -f $argumentPath),
                    ':again',
                    'if "%~1"=="" goto done',
                    ('echo %~1>>"{0}"' -f $argumentPath),
                    'shift',
                    'goto again',
                    ':done',
                    'exit /b 0'
                )

                $exitCode = Invoke-MaintenancePowerAction -Action Shutdown -DelaySeconds 60 -Comment 'Testkommentar.' -FilePath $probePath

                $exitCode | Should -Be 0
                $arguments = @(Get-Content -LiteralPath $argumentPath)
                $arguments.Count | Should -Be 5
                $arguments[0] | Should -Be '/s'
                $arguments[1] | Should -Be '/t'
                $arguments[2] | Should -Be '60'
                $arguments[3] | Should -Be '/c'
                $arguments[4] | Should -Be 'Testkommentar.'
            }
            finally {
                Remove-Item -LiteralPath $probeDirectory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'uebergibt /r fuer Reboot als einzelnes Argument' {
            $probeDirectory = Join-Path ([IO.Path]::GetTempPath()) ('wmint_power_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $probeDirectory -Force | Out-Null
            try {
                $probePath = Join-Path $probeDirectory 'probe.cmd'
                $argumentPath = Join-Path $probeDirectory 'args.txt'
                Set-Content -LiteralPath $probePath -Encoding ASCII -Value @(
                    '@echo off',
                    ('break > "{0}"' -f $argumentPath),
                    ':again',
                    'if "%~1"=="" goto done',
                    ('echo %~1>>"{0}"' -f $argumentPath),
                    'shift',
                    'goto again',
                    ':done',
                    'exit /b 0'
                )

                $exitCode = Invoke-MaintenancePowerAction -Action Reboot -DelaySeconds 120 -Comment 'Neustart.' -FilePath $probePath

                $exitCode | Should -Be 0
                $arguments = @(Get-Content -LiteralPath $argumentPath)
                $arguments[0] | Should -Be '/r'
                $arguments[2] | Should -Be '120'
            }
            finally {
                Remove-Item -LiteralPath $probeDirectory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'gibt den Exit-Code des Aufrufs zurueck, wenn shutdown.exe ablehnt' {
            $probeDirectory = Join-Path ([IO.Path]::GetTempPath()) ('wmint_power_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $probeDirectory -Force | Out-Null
            try {
                $probePath = Join-Path $probeDirectory 'reject.cmd'
                Set-Content -LiteralPath $probePath -Encoding ASCII -Value @(
                    '@echo off',
                    'exit /b 3'
                )

                $exitCode = Invoke-MaintenancePowerAction -Action Shutdown -FilePath $probePath

                $exitCode | Should -Be 3
            }
            finally {
                Remove-Item -LiteralPath $probeDirectory -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'formuliert die Logzeile fuer den Shutdown mit Befehl und Zeitpunkt' {
            $line = Format-MaintenancePowerActionLogLine -Action Shutdown -DelaySeconds 60

            $line | Should -Be 'Auf Benutzerwunsch wird der Rechner 1 Minute nach Wartungsabschluss heruntergefahren (shutdown /s /t 60 /c "WinMaintenance abgeschlossen.").'
        }

        It 'formuliert die Logzeile fuer den Neustart analog mit /r' {
            $line = Format-MaintenancePowerActionLogLine -Action Reboot -DelaySeconds 60

            $line | Should -Be 'Auf Benutzerwunsch wird der Rechner 1 Minute nach Wartungsabschluss neu gestartet (shutdown /r /t 60 /c "WinMaintenance abgeschlossen.").'
        }
    }
}

#pester:no-parallel
# Pester-Tests fuer das temporaere Arbeitsverzeichnis temp_WinMaintenance.
# Die Datei setzt prozessweite Umgebungsvariablen und laeuft deshalb einzeln.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'
    Import-Module $manifest -Force
}

Describe 'Temporaeres Arbeitsverzeichnis des Laufs' {

    InModuleScope WinMaintenance {

        It 'legt temp_WinMaintenance neben dem Hauptskript an und setzt die Umgebungsvariable' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_temproot_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $previousEnv = $env:WINMAINTENANCE_TEMP_ROOT
            try {
                $root = Initialize-MaintenanceTempRoot -ScriptDirectory $work -SystemTempDirectory (Join-Path $work 'systemtemp')

                $root | Should -Be (Join-Path $work 'temp_WinMaintenance')
                (Test-Path -LiteralPath $root) | Should -Be $true
                $env:WINMAINTENANCE_TEMP_ROOT | Should -Be $root
                (Get-MaintenanceTempRoot) | Should -Be $root
            }
            finally {
                Remove-MaintenanceTempRoot -RootPath (Join-Path $work 'temp_WinMaintenance') | Out-Null
                if ($null -eq $previousEnv) { Remove-Item Env:\WINMAINTENANCE_TEMP_ROOT -ErrorAction SilentlyContinue }
                else { $env:WINMAINTENANCE_TEMP_ROOT = $previousEnv }
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'entfernt das Arbeitsverzeichnis beim Aufraeumen vollstaendig und setzt die Umgebungsvariable zurueck' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_temproot_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $previousEnv = $env:WINMAINTENANCE_TEMP_ROOT
            try {
                $root = Initialize-MaintenanceTempRoot -ScriptDirectory $work -SystemTempDirectory (Join-Path $work 'systemtemp')
                New-Item -ItemType Directory -Path (Join-Path $root 'unterordner') -Force | Out-Null
                Set-Content -LiteralPath (Join-Path $root 'unterordner\datei.txt') -Value 'x' -Encoding Ascii

                (Remove-MaintenanceTempRoot) | Should -Be $true

                (Test-Path -LiteralPath $root) | Should -Be $false
                [string]::IsNullOrEmpty($env:WINMAINTENANCE_TEMP_ROOT) | Should -Be $true
            }
            finally {
                if ($null -eq $previousEnv) { Remove-Item Env:\WINMAINTENANCE_TEMP_ROOT -ErrorAction SilentlyContinue }
                else { $env:WINMAINTENANCE_TEMP_ROOT = $previousEnv }
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'faellt auf das systemeigene Temp-Verzeichnis zurueck, wenn der Skriptort nicht beschreibbar ist' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_temproot_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $blocked = Join-Path $work 'blockiert'
            Set-Content -LiteralPath $blocked -Value 'Datei statt Verzeichnis' -Encoding Ascii
            $systemTemp = Join-Path $work 'systemtemp'
            New-Item -ItemType Directory -Path $systemTemp -Force | Out-Null
            $previousEnv = $env:WINMAINTENANCE_TEMP_ROOT
            try {
                $root = Initialize-MaintenanceTempRoot -ScriptDirectory $blocked -SystemTempDirectory $systemTemp

                $root | Should -Be (Join-Path $systemTemp 'temp_WinMaintenance')
                (Test-Path -LiteralPath $root) | Should -Be $true
                $env:WINMAINTENANCE_TEMP_ROOT | Should -Be $root
            }
            finally {
                Remove-MaintenanceTempRoot -RootPath (Join-Path $systemTemp 'temp_WinMaintenance') | Out-Null
                if ($null -eq $previousEnv) { Remove-Item Env:\WINMAINTENANCE_TEMP_ROOT -ErrorAction SilentlyContinue }
                else { $env:WINMAINTENANCE_TEMP_ROOT = $previousEnv }
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'loescht das systemeigene Temp-Verzeichnis selbst niemals' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_temproot_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $previousEnv = $env:WINMAINTENANCE_TEMP_ROOT
            try {
                $env:WINMAINTENANCE_TEMP_ROOT = $work

                (Remove-MaintenanceTempRoot -RootPath $work) | Should -Be $true

                (Test-Path -LiteralPath $work) | Should -Be $true
                [string]::IsNullOrEmpty($env:WINMAINTENANCE_TEMP_ROOT) | Should -Be $true
            }
            finally {
                if ($null -eq $previousEnv) { Remove-Item Env:\WINMAINTENANCE_TEMP_ROOT -ErrorAction SilentlyContinue }
                else { $env:WINMAINTENANCE_TEMP_ROOT = $previousEnv }
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'legt Staging, Signale und Kontext-Wrapper im Arbeitsverzeichnis an' {
            $work = Join-Path ([IO.Path]::GetTempPath()) ('wmint_temproot_' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $work -Force | Out-Null
            $previousEnv = $env:WINMAINTENANCE_TEMP_ROOT
            try {
                $root = Initialize-MaintenanceTempRoot -ScriptDirectory $work -SystemTempDirectory (Join-Path $work 'systemtemp')

                $staging = Get-MaintenanceStagingRoot
                $staging.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase) | Should -Be $true

                $context = New-ContextCommandWrapper -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') -ArgumentList @('/c', 'exit 0') -WorkingDirectory $work
                try {
                    $context.Directory.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase) | Should -Be $true
                    (Test-Path -LiteralPath (Join-Path $context.Directory 'run.cmd')) | Should -Be $true
                }
                finally {
                    Remove-Item -LiteralPath $context.Directory -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
            finally {
                Remove-MaintenanceTempRoot | Out-Null
                if ($null -eq $previousEnv) { Remove-Item Env:\WINMAINTENANCE_TEMP_ROOT -ErrorAction SilentlyContinue }
                else { $env:WINMAINTENANCE_TEMP_ROOT = $previousEnv }
                Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Hauptskript nutzt und entfernt das Arbeitsverzeichnis' {

    It 'initialisiert das Verzeichnis und raeumt es am Laufende auf' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText | Should -Match 'Initialize-MaintenanceTempRoot -ScriptDirectory \$ScriptDirectory'
        $scriptText | Should -Match 'Remove-MaintenanceTempRoot'
        $scriptText | Should -Match 'function Invoke-MaintenanceTempRootCleanup'
        $scriptText | Should -Match '(?m)^trap \{'
        $scriptText | Should -Match '\$userContextDirectory = Join-Path \$maintenanceTempRoot'
        $scriptText | Should -Not -Match 'Join-Path \$env:TEMP'
    }

    It 'entfernt das Arbeitsverzeichnis im Integrationstest nach dem Lauf' {
        $testText = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'WinMaintenance.Integration.AllSteps.Tests.ps1') -Raw
        $testText | Should -Match 'Scripts\\temp_WinMaintenance'
    }
}

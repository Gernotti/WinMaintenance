# Pester-Tests fuer den eingeschraenkten Benutzermodus (ohne UAC-Freigabe).
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Geprueft wird: die zentrale Rechtebedarf-Tabelle des Moduls stimmt mit den
# TUI-Schrittdefinitionen ueberein; ohne UAC sind erhoehte Schritte wirksam
# aus und lassen sich nicht einschalten, Schritte im Benutzerkontext bleiben
# bedienbar.

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $repoRoot 'TUI\TUI.State.ps1')

    function global:New-ElevationTestKey {
        param([string]$Name)
        $character = [char]0
        if ($Name -eq 'Spacebar') { $character = [char]32 }
        return New-Object System.ConsoleKeyInfo($character, $Name, $false, $false, $false)
    }
}

Describe 'Rechtebedarf je Wartungsschritt' {

    It 'stimmt mit den TUI-Schrittdefinitionen ueberein' {
        $map = & (Get-Module WinMaintenance) { Get-MaintenanceStepElevation }

        foreach ($step in (Get-TuiStepDefinition)) {
            $map.ContainsKey($step.id) | Should -Be $true
            [bool]$map[$step.id] | Should -Be ([bool]$step.requiresElevation)
        }
    }

    InModuleScope WinMaintenance {

        It 'kennzeichnet die erhoehten und die freien Schritte' {
            $map = Get-MaintenanceStepElevation
            $map['DiskCleanup'] | Should -Be $true
            $map['Sfc1'] | Should -Be $true
            $map['Dism'] | Should -Be $true
            $map['ComponentCleanup'] | Should -Be $true
            $map['Choco'] | Should -Be $true
            $map['VirtualBox'] | Should -Be $true
            $map['WinUpdate'] | Should -Be $true
            $map['Games'] | Should -Be $false
            $map['CliTools'] | Should -Be $false
            $map['Conda'] | Should -Be $false
            $map['DevCache'] | Should -Be $false
            $map['LinuxSystems'] | Should -Be $false
            $map['AvDefinitions'] | Should -Be $false
            $map['UserScripts'] | Should -Be $false
            $map['Store'] | Should -Be $false
        }

        It 'stuft ein MiKTeX-Benutzer-Setup als Benutzerkontext ein' {
            (Get-MaintenanceStepElevation -MikTexSetup 'User')['MikTex'] | Should -Be $false
            (Get-MaintenanceStepElevation -MikTexSetup 'NotInstalled')['MikTex'] | Should -Be $false
        }

        It 'verlangt fuer ein MiKTeX-Shared-Setup weiterhin Erhoehung' {
            (Get-MaintenanceStepElevation -MikTexSetup 'Shared')['MikTex'] | Should -Be $true
            (Get-MaintenanceStepElevation -MikTexSetup 'Unknown')['MikTex'] | Should -Be $true
        }
    }
}

Describe 'TUI ohne UAC-Freigabe' {

    It 'meldet alle Schritte als verfuegbar, solange die Erhoehung da ist' {
        $state = New-TuiState
        foreach ($index in 0..($state.steps.Count - 1)) {
            (Test-TuiStepAvailable -State $state -Index $index) | Should -Be $true
        }
    }

    It 'macht erhoehte Schritte wirksam aus, ohne die Auswahl zu veraendern' {
        $state = New-TuiState -ElevationAvailable $false
        $sfc = Find-TuiStepIndex -State $state -Id 'Sfc1'
        $games = Find-TuiStepIndex -State $state -Id 'Games'

        (Test-TuiStepAvailable -State $state -Index $sfc) | Should -Be $false
        (Test-TuiStepAvailable -State $state -Index $games) | Should -Be $true
        # Gespeicherte Auswahl bleibt erhalten (gilt beim naechsten Lauf).
        $state.steps[$sfc].enabled | Should -Be $true
    }

    It 'laesst ein MiKTeX-Benutzer-Setup ohne UAC zu' {
        $state = New-TuiState -ElevationAvailable $false -MikTexRequiresElevation $false
        $mikTex = Find-TuiStepIndex -State $state -Id 'MikTex'

        (Test-TuiStepAvailable -State $state -Index $mikTex) | Should -Be $true
    }

    It 'sperrt ein MiKTeX-Shared-Setup ohne UAC' {
        $state = New-TuiState -ElevationAvailable $false -MikTexRequiresElevation $true
        $mikTex = Find-TuiStepIndex -State $state -Id 'MikTex'

        (Test-TuiStepAvailable -State $state -Index $mikTex) | Should -Be $false
    }

    It 'laesst einen erhoehten Schritt nicht mit der Leertaste einschalten' {
        $state = New-TuiState -ElevationAvailable $false
        $sfc = Find-TuiStepIndex -State $state -Id 'Sfc1'
        $state.steps[$sfc].enabled = $false
        $state.cursor = $sfc
        $state.pane = 0

        Invoke-TuiKey -State $state -Key (New-ElevationTestKey 'Spacebar') | Out-Null

        $state.steps[$sfc].enabled | Should -Be $false
    }

    It 'schaltet Schritte ohne Rechtebedarf weiterhin um' {
        $state = New-TuiState -ElevationAvailable $false
        $games = Find-TuiStepIndex -State $state -Id 'Games'
        $state.cursor = $games
        $state.pane = 0
        $state.steps[$games].enabled = $false

        Invoke-TuiKey -State $state -Key (New-ElevationTestKey 'Spacebar') | Out-Null

        $state.steps[$games].enabled | Should -Be $true
    }

    It 'markiert die Unteroption eines erhoehten Schritts als nicht bedienbar' {
        $state = New-TuiState -ElevationAvailable $false
        $index = Find-TuiStepIndex -State $state -Id 'Java'
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $index
        $descriptor.Gated | Should -Be $true
        $descriptor.Usable | Should -Be $false
    }

    It 'behaelt die fehlende Erhoehung bei F5' {
        $state = New-TuiState -ElevationAvailable $false
        Invoke-TuiKey -State $state -Key ([System.ConsoleKeyInfo]::new([char]0, 'F5', $false, $false, $false)) | Out-Null

        $state.elevationAvailable | Should -Be $false
    }

    It 'sperrt den Systemscan ohne UAC, laesst die Definitionsupdates aber zu' {
        $state = New-TuiState -ElevationAvailable $false
        $av = Find-TuiStepIndex -State $state -Id 'AvDefinitions'

        (Test-TuiStepAvailable -State $state -Index $av) | Should -Be $true

        $state.avSystemScan = $true
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $av
        $descriptor.RequiresElevation | Should -Be $true
        $descriptor.Usable | Should -Be $false
        $descriptor.Effective | Should -Be $false
        # Gespeicherte Auswahl bleibt erhalten.
        $descriptor.Enabled | Should -Be $true

        $updates = Get-TuiDetailOptionDescriptor -State $state -StepId 'AvDefinitions' -Index 0
        $updates.Usable | Should -Be $true
        $updates.Effective | Should -Be $true
        $scan = Get-TuiDetailOptionDescriptor -State $state -StepId 'AvDefinitions' -Index 2
        $scan.Usable | Should -Be $false
        $scan.Effective | Should -Be $false
    }

    It 'laesst AV- und Spyware-Definitionen ohne UAC verfuegbar' {
        $state = New-TuiState -ElevationAvailable $false
        $av = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        (Test-TuiStepAvailable -State $state -Index $av) | Should -Be $true
    }

    It 'laesst Linux-Systeme ohne UAC verfuegbar, sperrt aber VirtualBox' {
        $state = New-TuiState -ElevationAvailable $false
        $linux = Find-TuiStepIndex -State $state -Id 'LinuxSystems'
        (Test-TuiStepAvailable -State $state -Index $linux) | Should -Be $true

        $virtualBox = Get-TuiDetailOptionDescriptor -State $state -StepId 'LinuxSystems' -Index 0
        $virtualBox.RequiresElevation | Should -Be $true
        $virtualBox.Usable | Should -Be $false
        $virtualBox.Effective | Should -Be $false
        $remote = Get-TuiDetailOptionDescriptor -State $state -StepId 'LinuxSystems' -Index 1
        $remote.Usable | Should -Be $true
        $remote.Effective | Should -Be $true
    }

    It 'laesst die Log-Aufraeum-Unteroption unabhaengig von der Datentraegerbereinigung zu' {
        $state = New-TuiState -ElevationAvailable $false
        $disk = Find-TuiStepIndex -State $state -Id 'DiskCleanup'

        # Der Schritt selbst braucht UAC ...
        (Test-TuiStepAvailable -State $state -Index $disk) | Should -Be $false

        # ... die entkoppelte Unteroption bleibt bedienbar.
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $disk
        $descriptor.Gated | Should -Be $false
        $descriptor.Usable | Should -Be $true
        $descriptor.Effective | Should -Be $false

        $state.pane = 1
        $state.cursor = $disk
        Invoke-TuiKey -State $state -Key (New-ElevationTestKey 'Spacebar') | Out-Null

        $state.cleanupOldLogs | Should -Be $true
        (Get-TuiOptionDescriptor -State $state -Index $disk).Effective | Should -Be $true
    }

    It 'sperrt die Bloatware-Autostart-Unteroption ohne UAC' {
        $state = New-TuiState -ElevationAvailable $false
        $bloat = Find-TuiStepIndex -State $state -Id 'Bloatware'

        $descriptor = Get-TuiOptionDescriptor -State $state -Index $bloat
        $descriptor.RequiresElevation | Should -Be $true
        $descriptor.Usable | Should -Be $false
        $descriptor.Effective | Should -Be $false
        # Gespeicherte Auswahl bleibt erhalten.
        $descriptor.Enabled | Should -Be $true
    }
}

Describe 'MiKTeX-Sonderfall ohne UAC' {

    It 'schaltet ein MiKTeX-Benutzer-Setup ohne UAC mit der Leertaste um' {
        $state = New-TuiState -ElevationAvailable $false -MikTexRequiresElevation $false
        $mikTex = Find-TuiStepIndex -State $state -Id 'MikTex'
        $state.steps[$mikTex].enabled = $false
        $state.cursor = $mikTex
        $state.pane = 0

        Invoke-TuiKey -State $state -Key (New-ElevationTestKey 'Spacebar') | Out-Null

        $state.steps[$mikTex].enabled | Should -Be $true
    }

    It 'behaelt die MiKTeX-Verfuegbarkeit bei F5' {
        $state = New-TuiState -ElevationAvailable $false -MikTexRequiresElevation $false
        Invoke-TuiKey -State $state -Key ([System.ConsoleKeyInfo]::new([char]0, 'F5', $false, $false, $false)) | Out-Null

        $state.mikTexRequiresElevation | Should -Be $false
        $mikTex = Find-TuiStepIndex -State $state -Id 'MikTex'
        (Test-TuiStepAvailable -State $state -Index $mikTex) | Should -Be $true
    }

    It 'ermittelt das MiKTeX-Setup vor TUI und Rechtepruefung' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $erkennung = $scriptText.IndexOf('$mikTexSetup = & $maintenanceModule {')
        $tuiStart = $scriptText.IndexOf("`$tuiScript = Join-Path `$PSScriptRoot '..\TUI\TUI.ps1'")
        $deaktivierung = $scriptText.IndexOf('Get-MaintenanceStepElevation -MikTexSetup $MikTexSetup')

        $erkennung | Should -BeGreaterThan -1
        $erkennung | Should -BeLessThan $tuiStart
        $erkennung | Should -BeLessThan $deaktivierung
        $scriptText.Contains("'-MikTexNoElevation'") | Should -Be $true
        $scriptText.Contains('MiKTeX: Benutzer-Setup erkannt') | Should -Be $true
        $scriptText.Contains('MiKTeX: Shared-Setup erkannt') | Should -Be $true
    }

    It 'reicht den eingeschraenkten Modus an Spiele und MiKTeX weiter' {
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains('Update-GameLauncher -TimeoutMinutes $script:gamesTimeoutMinutes -RestrictedMode:$script:restrictedMode') | Should -Be $true
        $scriptText.Contains('Update-MikTexPackage -RestrictedMode:$script:restrictedMode') | Should -Be $true
    }
}

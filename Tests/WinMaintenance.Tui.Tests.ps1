# Pester-Tests fuer die Zustands- und Tastenlogik der TUI.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).
#
# Geprueft wird:
# - Standardliste der Schritte und ihre Reihenfolge
# - Zuordnung von Unteroptionen zu Zeilen (Schritt-Id statt fester Nummer)
# - Sprunglogik beim Wechsel in die Unteroptionen-Spalte
# - Umschalten von Hauptpunkten und Unteroptionen inklusive Abhaengigkeiten
# - Verhalten von Enter, F2, F5, Escape und unbekannten Tasten
# - Lesen und Schreiben der JSON-Konfiguration

BeforeAll {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    . (Join-Path $repoRoot 'TUI\TUI.State.ps1')

    function global:New-TestKey {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
            Justification = 'Testdaten-Factory; veraendert keinen Systemzustand.')]
        param([string]$Name, [switch]$Control)
        $character = [char]0
        switch ($Name) {
            'Enter' { $character = [char]13 }
            'Tab' { $character = [char]9 }
            'Spacebar' { $character = [char]32 }
            'Escape' { $character = [char]27 }
            'J' { $character = [char]74 }
            'S' { $character = [char]83 }
            'C' { $character = [char]67 }
        }
        return New-Object System.ConsoleKeyInfo($character, $Name, $false, $false, $Control.IsPresent)
    }
}

Describe 'TUI: Build-Kennung' {

    It 'laesst die Repository-Version ohne Endung' {
        (Get-TuiBuildSuffix -ModuleManifest 'C:\repo\WinMaintenance\WinMaintenance.psd1') | Should -Be ''
    }

    It 'kennzeichnet das Deploy-Bundle mit sf' {
        (Get-TuiBuildSuffix -ModuleManifest 'C:\app\Deploy\.module\WinMaintenance.psd1') | Should -Be 'sf'
    }
}

Describe 'TUI: Schrittliste und Unteroptionen' {

    It 'ordnet die Schritte in der finalen TUI-Reihenfolge an' {
        $ids = @(Get-TuiStepDefinition | ForEach-Object { $_.id })
        ($ids -join ',') | Should -Be 'Sfc1,Choco,AdditionalPrograms,Bloatware,Java,MikTex,ArtCraft,Games,Conda,CliTools,DiskCleanup,ComponentCleanup,LinuxSystems,Defrag,AvDefinitions,Store,WinUpdate,UserScripts'
    }

    It 'enthaelt 18 Schritte mit eindeutigen Ids' {
        $steps = Get-TuiStepDefinition
        $steps.Count | Should -Be 18
        ($steps | ForEach-Object { $_.id } | Select-Object -Unique).Count | Should -Be 18
    }

    It 'verwendet dieselben Anzeigenamen wie Konsole und Log' {
        $scriptPath = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
        $scriptText = Get-Content -LiteralPath $scriptPath -Raw
        $displayNames = [regex]::Matches($scriptText, "Invoke-MaintenanceStep -DisplayName '([^']+)'") |
            ForEach-Object { $_.Groups[1].Value } |
            Where-Object { $_ -notin @('DISM RestoreHealth', 'SFC (zweiter Durchlauf)', 'Entwickler-Caches leeren', 'Benutzerdefinierte Verzeichnisse') }
        $expected = @($displayNames) + 'Microsoft Store Updates'
        $names = @(Get-TuiStepDefinition | ForEach-Object { $_.name })
        (($names | Sort-Object) -join '|') | Should -Be (($expected | Sort-Object) -join '|')
        @(Get-TuiOptionDefinition | Where-Object { $_.Flag -eq 'devCache' }) | Should -BeNullOrEmpty
    }

    It 'verwendet die erwarteten Gruppennamen' {
        $groups = @(Get-TuiStepDefinition | ForEach-Object { $_.group } | Select-Object -Unique)
        ($groups -join ',') | Should -Be 'Reparatur,Updates,Bereinigung,Sicherheit'
    }

    It 'ordnet Java vor MiKTeX, Linux-Systeme vor AV-Definitionen sowie Store vor Windows Update und Benutzereigene Skripte zuletzt an' {
        $steps = Get-TuiStepDefinition
        $ids = @($steps | ForEach-Object { $_.id })
        [Array]::IndexOf($ids, 'Java') | Should -Be 4
        [Array]::IndexOf($ids, 'MikTex') | Should -Be 5
        [Array]::IndexOf($ids, 'ArtCraft') | Should -Be 6
        [Array]::IndexOf($ids, 'Games') | Should -Be 7
        [Array]::IndexOf($ids, 'Conda') | Should -Be 8
        [Array]::IndexOf($ids, 'CliTools') | Should -Be 9
        [Array]::IndexOf($ids, 'DiskCleanup') | Should -Be 10
        [Array]::IndexOf($ids, 'ComponentCleanup') | Should -Be 11
        [Array]::IndexOf($ids, 'LinuxSystems') | Should -Be 12
        [Array]::IndexOf($ids, 'Defrag') | Should -Be 13
        [Array]::IndexOf($ids, 'AvDefinitions') | Should -Be 14
        [Array]::IndexOf($ids, 'Store') | Should -Be 15
        [Array]::IndexOf($ids, 'WinUpdate') | Should -Be 16
        [Array]::IndexOf($ids, 'UserScripts') | Should -Be 17
        $steps[12].name | Should -Be 'Linux-Systeme aktualisieren'
        $steps[14].name | Should -Be 'AV- und Spyware-Definitionen'
        $steps[17].name | Should -Be 'Benutzereigene Skripte'
    }

    It 'setzt die Standard-Timeouts fuer ArtCraft, Spiele, Linux-Systeme und AV-Definitionen' {
        $state = New-TuiState

        $state.steps[(Find-TuiStepIndex -State $state -Id 'ArtCraft')].timeout | Should -Be 25
        $state.steps[(Find-TuiStepIndex -State $state -Id 'Games')].timeout | Should -Be 29
        $state.steps[(Find-TuiStepIndex -State $state -Id 'LinuxSystems')].timeout | Should -Be 33
        $state.steps[(Find-TuiStepIndex -State $state -Id 'AvDefinitions')].timeout | Should -Be 11
    }

    It 'setzt die Unteroptionen auf die erwarteten Zeilen' {
        $state = New-TuiState
        $rows = Get-TuiOptionRow -State $state
        ($rows -join ',') | Should -Be '0,3,4,8,10,12,14,15,16'
    }

    It 'bietet DISM als standardmaessig deaktivierte Unteroption von SFC ScanNow an' {
        $state = New-TuiState
        $index = Find-TuiStepIndex -State $state -Id 'Sfc1'
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $index

        $state.steps[$index].name | Should -Be 'SFC ScanNow'
        $descriptor.Flag | Should -Be 'dismRestoreHealth'
        $descriptor.Enabled | Should -BeFalse
        $descriptor.Usable | Should -BeTrue
    }

    It 'enthaelt den neuen Komponentenbereinigungsschritt standardmaessig aus' {
        $state = New-TuiState
        $index = Find-TuiStepIndex -State $state -Id 'ComponentCleanup'

        $index | Should -Be 11
        $state.steps[$index].name | Should -Be 'DISM WinSxS-Bereinigung'
        $state.steps[$index].enabled | Should -BeFalse
        $state.steps[$index].requiresElevation | Should -BeTrue
        $state.steps[$index].timeout | Should -Be 41
    }

    It 'setzt den SFC-Standardtimeout auf 6 Minuten' {
        $state = New-TuiState
        $index = Find-TuiStepIndex -State $state -Id 'Sfc1'
        $state.steps[$index].timeout | Should -Be 6
    }

    It 'schaltet DISM ein und laesst SFC davor aktiv' {
        $state = New-TuiState
        $index = Find-TuiStepIndex -State $state -Id 'Sfc1'
        $state.pane = 1
        $state.cursor = $index

        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null

        $state.dismRestoreHealth | Should -BeTrue
        $state.steps[$index].enabled | Should -BeTrue
    }

    It 'laesst DISM aktiv, wenn SFC danach manuell abgewaehlt wird' {
        $state = New-TuiState
        $index = Find-TuiStepIndex -State $state -Id 'Sfc1'
        $state.dismRestoreHealth = $true
        $state.steps[$index].enabled = $true
        $state.pane = 0
        $state.cursor = $index

        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null

        $state.steps[$index].enabled | Should -BeFalse
        $state.dismRestoreHealth | Should -BeTrue
    }

    It 'sperrt die DISM-Unteroption bei aktivem Windows-Servicing' {
        $state = New-TuiState -BlockedSteps @{ Sfc1 = 'Windows-Servicing aktiv' }
        $index = Find-TuiStepIndex -State $state -Id 'Sfc1'
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $index

        $descriptor.Usable | Should -BeFalse
        $descriptor.Effective | Should -BeFalse
        $state.pane = 1
        $state.cursor = $index
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.dismRestoreHealth | Should -BeFalse
    }

    It 'beschreibt die AV-Zeile mit der Unteroption Systemscan durchführen' {
        $state = New-TuiState
        $index = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $index
        $descriptor.Id | Should -Be 'AvDefinitions'
        $descriptor.Flag | Should -Be 'avSystemScan'
        $descriptor.Label | Should -Be 'Systemscan durchführen'
        $descriptor.Enabled | Should -Be $false
        $descriptor.Usable | Should -Be $true
        $descriptor.Gated | Should -Be $true
    }

    It 'beschreibt die Store-Zeile als Unteroption' {
        $state = New-TuiState
        $index = Find-TuiStepIndex -State $state -Id 'Store'
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $index
        $descriptor.Flag | Should -Be 'storeExt'
        $descriptor.Label | Should -Match 'Store-fremde Apps'
    }

    It 'beschreibt die Linux-Systeme-Zeile als Unteroption fuer den Neustart' {
        $state = New-TuiState
        $index = Find-TuiStepIndex -State $state -Id 'LinuxSystems'
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $index
        $descriptor.Id | Should -Be 'LinuxSystems'
        $descriptor.Flag | Should -Be 'remoteLinuxRebootForce'
        $descriptor.Label | Should -Be 'Neustart Remote-Geräte'
        $descriptor.Enabled | Should -Be $false
        $descriptor.Gated | Should -Be $true
        $descriptor.Usable | Should -Be $true

        $state.pane = 1
        $state.cursor = $index
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.remoteLinuxRebootForce | Should -Be $true

        # Hauptpunkt abwaehlen setzt die gekoppelte Unteroption zurueck.
        $state.pane = 0
        $state.cursor = $index
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.steps[$index].enabled | Should -Be $false
        $state.remoteLinuxRebootForce | Should -Be $false
    }

    It 'beschreibt die Conda-Zeile als Unteroption fuer die Environments' {
        $state = New-TuiState
        $index = Find-TuiStepIndex -State $state -Id 'Conda'
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $index
        $descriptor.Flag | Should -Be 'condaAllEnvironments'
        $descriptor.Label | Should -Be 'Alle Environments vollstaendig aktualisieren'
        $descriptor.Enabled | Should -Be $true
        $descriptor.Usable | Should -Be $true
        $descriptor.Gated | Should -Be $true
    }

    It 'beschreibt die Datentraegerbereinigung als Unteroption fuer alte Logs' {
        $state = New-TuiState
        $index = Find-TuiStepIndex -State $state -Id 'DiskCleanup'
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $index
        $descriptor.Id | Should -Be 'DiskCleanup'
        $descriptor.Flag | Should -Be 'cleanupOldLogs'
        $descriptor.Label | Should -Match 'Alte WinMaintenance-Logs'
        $descriptor.Enabled | Should -Be $false
        $descriptor.Usable | Should -Be $true
        $descriptor.Gated | Should -Be $false
    }

    It 'liefert fuer Zeilen ohne Unteroption nichts' {
        $state = New-TuiState
        Get-TuiOptionDescriptor -State $state -Index 1 | Should -Be $null
        Get-TuiOptionDescriptor -State $state -Index 99 | Should -Be $null
    }
}

Describe 'TUI: Sprung in die Unteroptionen-Spalte' {

    It 'springt auf die naechste Zeile mit Unteroption' {
        $rows = @(6, 8, 16, 18, 19)
        Get-NearestOptionRow -Cursor 0 -OptionRows $rows | Should -Be 6
        Get-NearestOptionRow -Cursor 5 -OptionRows $rows | Should -Be 6
        Get-NearestOptionRow -Cursor 6 -OptionRows $rows | Should -Be 6
        Get-NearestOptionRow -Cursor 7 -OptionRows $rows | Should -Be 8
        Get-NearestOptionRow -Cursor 13 -OptionRows $rows | Should -Be 16
    }

    It 'faellt hinter der letzten Zeile auf die letzte zurueck' {
        Get-NearestOptionRow -Cursor 19 -OptionRows @(6, 8, 16, 18, 19) | Should -Be 19
    }

    It 'wechselt mit Tab auf die naechste Zeile mit Unteroption' {
        $state = New-TuiState
        $state.cursor = 13
        Invoke-TuiKey -State $state -Key (New-TestKey 'Tab') | Should -Be 'weiter'
        $state.pane | Should -Be 1
        $state.cursor | Should -Be 14
        $state.prevCursor | Should -Be 13
    }

    It 'springt in der rechten Spalte zyklisch weiter' {
        $state = New-TuiState
        $state.pane = 1
        $state.cursor = 16
        Invoke-TuiKey -State $state -Key (New-TestKey 'DownArrow') | Out-Null
        $state.cursor | Should -Be 0
        Invoke-TuiKey -State $state -Key (New-TestKey 'UpArrow') | Out-Null
        $state.cursor | Should -Be 16
    }

    It 'kehrt mit Tab in die linke Spalte zurueck' {
        $state = New-TuiState
        $state.cursor = 15
        Invoke-TuiKey -State $state -Key (New-TestKey 'Tab') | Out-Null
        Invoke-TuiKey -State $state -Key (New-TestKey 'Tab') | Out-Null
        $state.pane | Should -Be 0
        $state.cursor | Should -Be 15
    }

    It 'kehrt mit der linken Pfeiltaste aus der rechten Spalte zurueck' {
        $state = New-TuiState
        $state.pane = 1
        $state.prevCursor = 12
        $state.cursor = 13
        Invoke-TuiKey -State $state -Key (New-TestKey 'LeftArrow') | Out-Null
        $state.pane | Should -Be 0
        $state.cursor | Should -Be 12
    }
}

Describe 'TUI: Umschalten und Abhaengigkeiten' {

    It 'sperrt SFC und WinSxS bei aktivem Windows-Servicing' {
        $state = New-TuiState -BlockedSteps @{
            Sfc1 = 'Windows-Servicing aktiv'
            ComponentCleanup = 'Windows-Servicing aktiv'
        }

        foreach ($id in @('Sfc1', 'ComponentCleanup')) {
            $index = Find-TuiStepIndex -State $state -Id $id
            (Test-TuiStepAvailable -State $state -Index $index) | Should -BeFalse

            $state.cursor = $index
            $state.pane = 0
            $before = [bool]$state.steps[$index].enabled
            Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
            [bool]$state.steps[$index].enabled | Should -Be $before
        }
    }

    It 'behaelt die Servicing-Sperre bei F5 und in der gespeicherten Auswahl' {
        $state = New-TuiState -BlockedSteps @{ Sfc1 = 'Windows-Servicing aktiv' }
        $state.steps[(Find-TuiStepIndex -State $state -Id 'Sfc1')].enabled = $true

        Reset-TuiState -State $state

        $state.blockedSteps.ContainsKey('Sfc1') | Should -BeTrue
        $state.steps[(Find-TuiStepIndex -State $state -Id 'Sfc1')].enabled | Should -BeTrue
        (Test-TuiStepAvailable -State $state -Index (Find-TuiStepIndex -State $state -Id 'Sfc1')) | Should -BeFalse
    }

    It 'schaltet eine Unteroption um, solange der Hauptpunkt aktiv ist' {
        $state = New-TuiState
        $state.pane = 1
        $state.cursor = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.avSystemScan | Should -Be $true
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.avSystemScan | Should -Be $false
    }

    It 'schaltet die Store-Unteroption um' {
        $state = New-TuiState
        $state.pane = 1
        $state.cursor = Find-TuiStepIndex -State $state -Id 'Store'
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.storeExt | Should -Be $true
    }

    It 'schaltet die Log-Aufraeum-Unteroption der Datentraegerbereinigung um' {
        $state = New-TuiState
        $state.pane = 1
        $state.cursor = Find-TuiStepIndex -State $state -Id 'DiskCleanup'
        $state.cleanupOldLogs | Should -Be $false
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.cleanupOldLogs | Should -Be $true
    }

    It 'koppelt Entwickler-Caches an die Datentraegerbereinigung ohne eigenen Schalter' {
        $state = New-TuiState
        $objekt = ConvertTo-TuiConfigObject -State $state
        $objekt.devCache | Should -Be 'auto'
        @($objekt.steps | Where-Object { $_.id -eq 'DevCache' }).Count | Should -Be 0
        @(Get-TuiOptionDefinition | Where-Object { $_.Flag -eq 'devCache' }) | Should -BeNullOrEmpty
        @($state.steps | Where-Object { $_.id -eq 'DevCache' }).Count | Should -Be 0

        $state.steps[(Find-TuiStepIndex -State $state -Id 'DiskCleanup')].enabled = $false
        $objekt = ConvertTo-TuiConfigObject -State $state
        $objekt.devCache | Should -Be 'auto'
        $state.cleanupOldLogs = $true
        $objekt = ConvertTo-TuiConfigObject -State $state
        $objekt.devCache | Should -Be 'auto'
    }

    It 'schaltet die Conda-Environments-Unteroption um' {
        $state = New-TuiState
        $state.pane = 1
        $state.cursor = Find-TuiStepIndex -State $state -Id 'Conda'
        $state.condaAllEnvironments | Should -Be $true
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.condaAllEnvironments | Should -Be $false
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.condaAllEnvironments | Should -Be $true
    }

    It 'ignoriert eine Unteroption, wenn der Hauptpunkt abgewaehlt ist' {
        $state = New-TuiState
        $av = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        $state.steps[$av].enabled = $false
        $state.avSystemScan = $false
        $state.pane = 1
        $state.cursor = $av
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.avSystemScan | Should -Be $false
    }

    It 'schaltet Bloatware-Autostarts unabhaengig vom Hauptpunkt um' {
        $state = New-TuiState
        $bloat = Find-TuiStepIndex -State $state -Id 'Bloatware'
        $state.steps[$bloat].enabled = $false
        $state.pane = 1
        $state.cursor = $bloat
        $state.bloatwareJavaAutoUpdater | Should -Be $true
        $state.bloatwareJackettService | Should -Be $true
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.bloatwareJavaAutoUpdater | Should -Be $false
        $state.bloatwareJackettService | Should -Be $false
    }

    It 'zeigt die summierende Autostart-Option bei Teilbelegung als teilweise aktiv' {
        $state = New-TuiState
        $state.bloatwareJavaAutoUpdater = $true
        $state.bloatwareJackettService = $false
        $bloat = Find-TuiStepIndex -State $state -Id 'Bloatware'
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $bloat

        $descriptor.Enabled | Should -Be $true
        $descriptor.Partial | Should -Be $true
        $descriptor.Effective | Should -Be $true
        $descriptor.Usable | Should -Be $true
    }

    It 'rotiert die summierende Autostart-Option ueber [x], [ ], [·] und zurueck nach [x]' {
        $state = New-TuiState
        $state.bloatwareJavaAutoUpdater = $true
        $state.bloatwareJackettService = $false
        Update-TuiPartialSnapshots -State $state
        $bloat = Find-TuiStepIndex -State $state -Id 'Bloatware'
        $state.pane = 1
        $state.cursor = $bloat

        # [·] -> [x]: bei Teilbelegung werden beide Autostart-Optionen an.
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.bloatwareJavaAutoUpdater | Should -Be $true
        $state.bloatwareJackettService | Should -Be $true
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $bloat
        $descriptor.Effective | Should -Be $true
        $descriptor.Partial | Should -Be $false

        # [x] -> [ ]: alle aus.
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.bloatwareJavaAutoUpdater | Should -Be $false
        $state.bloatwareJackettService | Should -Be $false
        (Get-TuiOptionDescriptor -State $state -Index $bloat).Effective | Should -Be $false

        # [ ] -> [·]: zuletzt gemischte Auswahl wird wiederhergestellt.
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.bloatwareJavaAutoUpdater | Should -Be $true
        $state.bloatwareJackettService | Should -Be $false
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $bloat
        $descriptor.Effective | Should -Be $true
        $descriptor.Partial | Should -Be $true
    }

    It 'schaltet eine anfaenglich reine Autostart-Option nur zwischen [ ] und [x]' {
        $state = New-TuiState
        $bloat = Find-TuiStepIndex -State $state -Id 'Bloatware'
        $state.pane = 1
        $state.cursor = $bloat

        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.bloatwareJavaAutoUpdater | Should -Be $false
        $state.bloatwareJackettService | Should -Be $false
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.bloatwareJavaAutoUpdater | Should -Be $true
        $state.bloatwareJackettService | Should -Be $true
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.bloatwareJavaAutoUpdater | Should -Be $false
        $state.bloatwareJackettService | Should -Be $false
    }

    It 'schaltet die Autostart-Unterpunkte in den Detaileinstellungen einzeln' {
        $state = New-TuiState
        $bloat = Find-TuiStepIndex -State $state -Id 'Bloatware'
        $state.page = 'detail'
        $state.detailStep = 'Bloatware'
        $state.detailCursor = 0

        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.bloatwareJavaAutoUpdater | Should -Be $false
        $state.bloatwareJackettService | Should -Be $true
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $bloat
        $descriptor.Partial | Should -Be $true

        $state.detailCursor = 1
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.bloatwareJackettService | Should -Be $false
        (Get-TuiOptionDescriptor -State $state -Index $bloat).Effective | Should -Be $false
    }

    It 'zeigt Systemscan durchfuehren bei nur einer aktiven Scanart als teilweise' {
        $state = New-TuiState
        $av = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        $state.avSystemScan = $true
        $state.defenderQuickScan = $true
        $state.spybotScan = $false
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $av
        $descriptor.Enabled | Should -Be $true
        $descriptor.Partial | Should -Be $true
        $descriptor.Effective | Should -Be $true

        $state.spybotScan = $true
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $av
        $descriptor.Enabled | Should -Be $true
        $descriptor.Partial | Should -Be $false
        $descriptor.Effective | Should -Be $true

        $state.defenderQuickScan = $false
        $state.spybotScan = $false
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $av
        $descriptor.Enabled | Should -Be $false
        $descriptor.Partial | Should -Be $false
        $descriptor.Effective | Should -Be $false

        $state.avSystemScan = $false
        $state.defenderQuickScan = $true
        $descriptor = Get-TuiOptionDescriptor -State $state -Index $av
        $descriptor.Enabled | Should -Be $false
        $descriptor.Partial | Should -Be $false
    }

    It 'rotiert Systemscan von [ ] nach [x] und nur mit gemischter Detailauswahl ueber [·]' {
        $state = New-TuiState
        $av = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        $state.pane = 1
        $state.cursor = $av
        $state.spybotScan = $false

        # Reiner Aus-Zustand: [ ] -> [x], beide Scanarten an.
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.avSystemScan | Should -Be $true
        $state.defenderQuickScan | Should -Be $true
        $state.spybotScan | Should -Be $true
        (Get-TuiOptionDescriptor -State $state -Index $av).Partial | Should -Be $false

        # [x] -> [ ].
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.avSystemScan | Should -Be $false
        (Get-TuiOptionDescriptor -State $state -Index $av).Effective | Should -Be $false

        # Manuelle Detailauswahl erzeugt [·] und schaltet die Teilauswahl frei.
        $state.avSystemScan = $true
        $state.defenderQuickScan = $true
        $state.spybotScan = $false
        Update-TuiPartialSnapshots -State $state
        (Get-TuiOptionDescriptor -State $state -Index $av).Partial | Should -Be $true

        # [·] -> [x] -> [ ] -> [·] mit Wiederherstellung der Teilauswahl.
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.defenderQuickScan | Should -Be $true
        $state.spybotScan | Should -Be $true
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.avSystemScan | Should -Be $false
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.avSystemScan | Should -Be $true
        $state.defenderQuickScan | Should -Be $true
        $state.spybotScan | Should -Be $false
        (Get-TuiOptionDescriptor -State $state -Index $av).Partial | Should -Be $true
    }

    It 'laesst unabhaengige Unteroptionen den Hauptpunkt nicht als Teilbelegung erscheinen' {
        # SFC: DISM RestoreHealth allein; der zweite SFC-Lauf allein zaehlt nicht.
        $state = New-TuiState
        $sfc = Find-TuiStepIndex -State $state -Id 'Sfc1'
        $state.steps[$sfc].enabled = $false
        $state.dismRestoreHealth = $true
        Test-TuiStepPartialActive -State $state -StepId 'Sfc1' | Should -Be $false
        $state.dismRestoreHealth = $false
        $state.sfcSecondPass = 'on'
        Test-TuiStepPartialActive -State $state -StepId 'Sfc1' | Should -Be $false

        # Datentraegerbereinigung: alte Logs, Entwickler-Caches und benutzerdefinierte
        # Verzeichnisse aendern den Hauptpunkt nicht.
        $state = New-TuiState
        $disk = Find-TuiStepIndex -State $state -Id 'DiskCleanup'
        $state.steps[$disk].enabled = $false
        $state.cleanupCustomDirectoriesEnabled = $false
        Test-TuiStepPartialActive -State $state -StepId 'DiskCleanup' | Should -Be $false
        $state.cleanupOldLogs = $true
        Test-TuiStepPartialActive -State $state -StepId 'DiskCleanup' | Should -Be $false
        $state.cleanupOldLogs = $false
        $state.devCache = 'on'
        Test-TuiStepPartialActive -State $state -StepId 'DiskCleanup' | Should -Be $false
        $state.devCache = 'auto'
        $state.cleanupCustomDirectoriesEnabled = $true
        Test-TuiStepPartialActive -State $state -StepId 'DiskCleanup' | Should -Be $false

        # Bloatware: Autostart-Unterpunkte.
        $state = New-TuiState
        $bloat = Find-TuiStepIndex -State $state -Id 'Bloatware'
        $state.steps[$bloat].enabled = $false
        $state.bloatwareJavaAutoUpdater = $false
        $state.bloatwareJackettService = $false
        Test-TuiStepPartialActive -State $state -StepId 'Bloatware' | Should -Be $false
        $state.bloatwareJackettService = $true
        Test-TuiStepPartialActive -State $state -StepId 'Bloatware' | Should -Be $false

        # Windows Update: Update-Cache.
        $state = New-TuiState
        $win = Find-TuiStepIndex -State $state -Id 'WinUpdate'
        $state.steps[$win].enabled = $false
        Test-TuiStepPartialActive -State $state -StepId 'WinUpdate' | Should -Be $false
        $state.winUpdateCache = $true
        Test-TuiStepPartialActive -State $state -StepId 'WinUpdate' | Should -Be $false
    }

    It 'zeigt die Datentraegerbereinigung bei nur alten Logs als [ ] und alte Logs als [x]' {
        $state = New-TuiState
        $disk = Find-TuiStepIndex -State $state -Id 'DiskCleanup'
        foreach ($flag in @('cleanupTempDirectories', 'cleanupRecycleBin', 'cleanupCleanMgr', 'cleanupCustomDirectoriesEnabled')) {
            $state[$flag] = $false
        }
        $state.devCache = 'off'
        $state.cleanupOldLogs = $true
        $state.steps[$disk].enabled = $false

        Get-TuiStepPresentationState -State $state -StepId 'DiskCleanup' | Should -Be 'Off'
        Test-TuiStepPartialActive -State $state -StepId 'DiskCleanup' | Should -Be $false
        $oldLogs = Get-TuiDetailOptionDescriptor -State $state -StepId 'DiskCleanup' -Index 5
        $oldLogs.Label | Should -Be 'Alte WinMaintenance-Logs löschen'
        $oldLogs.Effective | Should -Be $true
    }

    It 'rotiert die Datentraegerbereinigung ueber ihre drei Kernaufgaben' {
        $state = New-TuiState
        $disk = Find-TuiStepIndex -State $state -Id 'DiskCleanup'
        $state.pane = 0
        $state.cursor = $disk
        $state.cleanupRecycleBin = $false
        Update-TuiPartialSnapshots -State $state
        Get-TuiStepPresentationState -State $state -StepId 'DiskCleanup' | Should -Be 'Partial'

        # [·] -> [x].
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.cleanupTempDirectories | Should -Be $true
        $state.cleanupRecycleBin | Should -Be $true
        $state.cleanupCleanMgr | Should -Be $true
        Get-TuiStepPresentationState -State $state -StepId 'DiskCleanup' | Should -Be 'Full'

        # [x] -> [ ]: Kernaufgaben aus, unabhaengige Details bleiben unberuehrt.
        $state.cleanupOldLogs = $true
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.cleanupTempDirectories | Should -Be $false
        $state.cleanupRecycleBin | Should -Be $false
        $state.cleanupCleanMgr | Should -Be $false
        $state.cleanupOldLogs | Should -Be $true
        Get-TuiStepPresentationState -State $state -StepId 'DiskCleanup' | Should -Be 'Off'

        # [ ] -> [·]: letzte gemischte Kernauswahl wird wiederhergestellt.
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.cleanupTempDirectories | Should -Be $true
        $state.cleanupRecycleBin | Should -Be $false
        $state.cleanupCleanMgr | Should -Be $true
        Get-TuiStepPresentationState -State $state -StepId 'DiskCleanup' | Should -Be 'Partial'
    }

    It 'schaltet Unteroptionen ab, wenn der Hauptpunkt deaktiviert wird' {
        $state = New-TuiState
        $state.avSystemScan = $true
        $state.spybotScan = $true
        $state.winUpdateCache = $true
        $state.javaStop = $true
        $state.storeExt = $true
        $state.condaAllEnvironments = $true
        $state.cleanupOldLogs = $true

        foreach ($id in @('AvDefinitions', 'Java', 'Store', 'Conda', 'DiskCleanup')) {
            $index = Find-TuiStepIndex -State $state -Id $id
            $state.steps[$index].enabled = $false
        }
        Update-TuiDependency -State $state

        $state.avSystemScan | Should -Be $false
        $state.spybotScan | Should -Be $false
        $state.defenderSignatures | Should -Be $false
        # Punkt 17 (Windows Update) ist entkoppelt: bei abgewaehltem Hauptpunkt
        # bleibt die isolierte Auswahl erhalten (Zuruecksetzen erfolgt beim Umschalten).
        $state.winUpdateCache | Should -Be $true
        $state.javaStop | Should -Be $false
        $state.storeExt | Should -Be $false
        $state.condaAllEnvironments | Should -Be $false
        # Entkoppelte Unteroption bleibt auch bei abgewaehltem Hauptpunkt erhalten.
        $state.cleanupOldLogs | Should -Be $true
    }

    It 'waehlt den Update-Cache beim Abwaehlen von Windows Update mit ab' {
        $state = New-TuiState
        $state.winUpdateCache = $true
        $cursorWinUpdate = Find-TuiStepIndex -State $state -Id 'WinUpdate'
        $state.cursor = $cursorWinUpdate
        $state.pane = 0

        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null

        $state.steps[$cursorWinUpdate].enabled | Should -Be $false
        $state.winUpdateCache | Should -Be $false
    }

    It 'laesst den Update-Cache bei abgewaehltem Windows Update isoliert zu' {
        $state = New-TuiState
        $winUpdate = Find-TuiStepIndex -State $state -Id 'WinUpdate'
        $state.steps[$winUpdate].enabled = $false
        $state.page = 'detail'
        $state.detailStep = 'WinUpdate'
        $state.detailCursor = 0

        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null

        $state.winUpdateCache | Should -Be $true
        Get-TuiDetailOptionDescriptor -State $state -StepId 'WinUpdate' -Index 0 | ForEach-Object { $_.Effective | Should -Be $true }
    }

    It 'fuehrt fuer den zweiten SFC-Lauf keinen eigenen TUI-Punkt' {
        $state = New-TuiState
        (Find-TuiStepIndex -State $state -Id 'Sfc2') | Should -Be -1
        $objekt = ConvertTo-TuiConfigObject -State $state
        (($objekt.steps | Where-Object { $_.id -eq 'Sfc2' }).enabled) | Should -BeFalse
    }

    It 'passt den Timeout mit links und rechts an und bleibt bei 0 stehen' {
        $state = New-TuiState
        $state.cursor = Find-TuiStepIndex -State $state -Id 'DiskCleanup'
        $state.steps[$state.cursor].timeout = 1
        Invoke-TuiKey -State $state -Key (New-TestKey 'RightArrow') | Out-Null
        $state.steps[$state.cursor].timeout | Should -Be 2
        Invoke-TuiKey -State $state -Key (New-TestKey 'LeftArrow') | Out-Null
        Invoke-TuiKey -State $state -Key (New-TestKey 'LeftArrow') | Out-Null
        Invoke-TuiKey -State $state -Key (New-TestKey 'LeftArrow') | Out-Null
        $state.steps[$state.cursor].timeout | Should -Be 0
    }
}

Describe 'TUI: Watchdog deaktivieren' {

    It 'uebernimmt die Einstellung aus dem Startparameter' {
        (New-TuiState).watchdogDisabled | Should -Be $false
        (New-TuiState -DisableWatchdog $true).watchdogDisabled | Should -Be $true
    }

    It 'laesst die Timeout-Werte mit den Pfeiltasten unveraendert' {
        $state = New-TuiState -DisableWatchdog $true
        $state.cursor = Find-TuiStepIndex -State $state -Id 'DiskCleanup'
        $before = $state.steps[$state.cursor].timeout

        Invoke-TuiKey -State $state -Key (New-TestKey 'RightArrow') | Out-Null
        Invoke-TuiKey -State $state -Key (New-TestKey 'LeftArrow') | Out-Null

        $state.steps[$state.cursor].timeout | Should -Be $before
    }

    It 'behaelt den Modus bei F5 und setzt die Timeouts auf die Vorgaben' {
        $state = New-TuiState -DisableWatchdog $true
        $state.steps[0].timeout = 99

        Invoke-TuiKey -State $state -Key (New-TestKey 'F5') | Out-Null

        $state.watchdogDisabled | Should -Be $true
        $state.steps[0].timeout | Should -Be 6
    }
}

Describe 'TUI: Systemscan und Zeitlimit' {

    It 'erhoeht den Timeout beim Einschalten der Unteroption Systemscan um 35 Minuten' {
        $state = New-TuiState
        $av = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        $state.steps[$av].timeout | Should -Be 11
        $state.avSystemScan | Should -Be $false

        $state.pane = 1
        $state.cursor = $av
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null

        $state.avSystemScan | Should -Be $true
        $state.steps[$av].timeout | Should -Be 46
    }

    It 'nimmt den Zeitaufschlag beim Abwaehlen wieder zurueck' {
        $state = New-TuiState
        $av = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        $state.pane = 1
        $state.cursor = $av

        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null

        $state.avSystemScan | Should -Be $false
        $state.steps[$av].timeout | Should -Be 11
    }

    It 'laesst einen manuell gesetzten Timeout beim Umschalten unveraendert' {
        $state = New-TuiState
        $av = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        $state.steps[$av].timeout = 12

        Set-TuiAvSystemScan -State $state -Enabled $true
        $state.steps[$av].timeout | Should -Be 47
        Set-TuiAvSystemScan -State $state -Enabled $false
        $state.steps[$av].timeout | Should -Be 12
    }

    It 'senkt den Timeout nicht unter den Standardwert' {
        $state = New-TuiState
        $av = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        $state.steps[$av].timeout = 3

        Set-TuiAvSystemScan -State $state -Enabled $true
        $state.steps[$av].timeout | Should -Be 38
        Set-TuiAvSystemScan -State $state -Enabled $false
        $state.steps[$av].timeout | Should -Be 11
    }

    It 'entfernt den Zeitaufschlag, wenn AV- und Spyware-Definitionen abgewaehlt werden' {
        $state = New-TuiState
        $av = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        $state.avSystemScan = $true
        $state.steps[$av].timeout = 46

        $state.steps[$av].enabled = $false
        Update-TuiDependency -State $state

        $state.avSystemScan | Should -Be $false
        $state.steps[$av].timeout | Should -Be 11
    }
}

Describe 'TUI: Tastenaktionen' {

    It 'liefert start fuer Enter' {
        $state = New-TuiState
        Invoke-TuiKey -State $state -Key (New-TestKey 'Enter') | Should -Be 'start'
    }

    It 'verweigert den Start bei aktivem parallelem Lauf und laesst F2 zu' {
        $state = New-TuiState -StartBlocked $true -StartBlockedReason 'Die vor 3 Minuten gestartete Vollwartung ist noch aktiv.'
        Invoke-TuiKey -State $state -Key (New-TestKey 'Enter') | Should -Be 'start-blocked'
        Invoke-TuiKey -State $state -Key (New-TestKey 'F2') | Should -Be 'speichern'

        # Auswahl und Timeout bleiben trotz Startblockade bearbeitbar.
        $state.cursor = 0
        $state.pane = 0
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.steps[0].enabled | Should -Be $false
        Invoke-TuiKey -State $state -Key (New-TestKey 'RightArrow') | Out-Null
        $state.steps[0].timeout | Should -Be 7
    }

    It 'liefert speichern fuer F2' {
        $state = New-TuiState
        Invoke-TuiKey -State $state -Key (New-TestKey 'F2') | Should -Be 'speichern'
    }

    It 'liefert abbrechen fuer Escape' {
        $state = New-TuiState
        Invoke-TuiKey -State $state -Key (New-TestKey 'Escape') | Should -Be 'abbrechen'
    }

    It 'liefert abbrechen fuer c' {
        $state = New-TuiState
        Invoke-TuiKey -State $state -Key (New-TestKey 'C') | Should -Be 'abbrechen'
    }

    It 'liefert abbrechen fuer Strg+C' {
        $state = New-TuiState
        Invoke-TuiKey -State $state -Key (New-TestKey 'C' -Control) | Should -Be 'abbrechen'
    }

    It 'liefert json fuer J' {
        $state = New-TuiState
        Invoke-TuiKey -State $state -Key (New-TestKey 'J') | Should -Be 'json'
    }

    It 'meldet unbekannte Tasten als unbehandelt' {
        $state = New-TuiState
        Invoke-TuiKey -State $state -Key (New-TestKey 'Q') | Should -Be 'unbehandelt'
    }

    It 'stellt mit F5 die Standardwerte wieder her' {
        $state = New-TuiState
        $state.steps[0].enabled = $false
        $state.steps[0].timeout = 99
        $state.spybotScan = $true
        $state.storeExt = $true
        $state.bloatwareJavaAutoUpdater = $false
        $state.bloatwareJackettService = $false
        $state.condaAllEnvironments = $false
        $state.cleanupOldLogs = $true

        Invoke-TuiKey -State $state -Key (New-TestKey 'F5') | Out-Null

        $state.steps[0].enabled | Should -Be $true
        $state.steps[0].timeout | Should -Be 6
        $state.spybotScan | Should -Be $false
        $state.storeExt | Should -Be $false
        $state.bloatwareJavaAutoUpdater | Should -Be $true
        $state.bloatwareJackettService | Should -Be $true
        $state.condaAllEnvironments | Should -Be $true
        $state.cleanupOldLogs | Should -Be $false
    }
}

Describe 'TUI: Konfigurationsdatei' {

    It 'schreibt und liest alle Optionen zurueck' {
        $state = New-TuiState
        $state.steps[3].enabled = $false
        $state.steps[5].timeout = 42
        $state.spybotScan = $true
        $state.storeExt = $true
        $state.javaStop = $true
        $state.winUpdateCache = $true
        $state.dismRestoreHealth = $true
        $state.bloatwareJavaAutoUpdater = $false
        $state.bloatwareJackettService = $false
        $state.condaAllEnvironments = $false
        $state.cleanupOldLogs = $true

        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            Export-TuiConfig -State $state -Path $path
            Test-Path -LiteralPath $path | Should -Be $true

            $gelesen = New-TuiState
            Import-TuiConfig -State $gelesen -Path $path

            $gelesen.spybotScan | Should -Be $true
            $gelesen.storeExt | Should -Be $true
            $gelesen.javaStop | Should -Be $true
            $gelesen.winUpdateCache | Should -Be $true
            $gelesen.dismRestoreHealth | Should -Be $true
            $gelesen.bloatwareJavaAutoUpdater | Should -Be $false
            $gelesen.bloatwareJackettService | Should -Be $false
            $gelesen.condaAllEnvironments | Should -Be $false
            $gelesen.cleanupOldLogs | Should -Be $true
            $gelesen.steps[3].enabled | Should -Be $false
            $gelesen.steps[5].timeout | Should -Be 42
        }
        finally {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }

    It 'verwirft unvollstaendige JSON und bleibt bei Standardwerten' {
        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            '{"steps":[{"id":"AvDefinitions","name":"AV- und Spyware-Definitionen","group":"Sicherheit","enabled":false,"timeout":12}]}' |
                Set-Content -LiteralPath $path -Encoding UTF8

            $state = New-TuiState
            $result = Import-TuiConfig -State $state -Path $path

            $result.Loaded | Should -Be $false
            $result.Invalid | Should -Be $true
            $result.Message | Should -Match 'ungueltig'
            $state.steps[(Find-TuiStepIndex -State $state -Id 'AvDefinitions')].enabled | Should -Be $true
            $state.steps[(Find-TuiStepIndex -State $state -Id 'AvDefinitions')].timeout | Should -Be 11
            $state.steps[0].enabled | Should -Be $true
            $state.bloatwareJavaAutoUpdater | Should -Be $true
            $state.bloatwareJackettService | Should -Be $true
            $state.condaAllEnvironments | Should -Be $true
        }
        finally {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }

    It 'verwirft eine alte Konfiguration mit der Schritt-Id Steam' {
        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            '{"steps":[{"id":"Steam","name":"Spiele aktualisieren","group":"Updates","enabled":false,"timeout":17}]}' |
                Set-Content -LiteralPath $path -Encoding UTF8

            $state = New-TuiState
            $result = Import-TuiConfig -State $state -Path $path

            $result.Invalid | Should -Be $true
            $state.steps[(Find-TuiStepIndex -State $state -Id 'Games')].enabled | Should -Be $true
            $state.steps[(Find-TuiStepIndex -State $state -Id 'Games')].timeout | Should -Be 29
        }
        finally {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }

    It 'verwirft Konfigurationen mit unbekannten Schritt-Ids' {
        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            '{"steps":[{"id":"GibtEsNicht","name":"X","group":"Y","enabled":false,"timeout":99}]}' |
                Set-Content -LiteralPath $path -Encoding UTF8

            $state = New-TuiState
            $result = Import-TuiConfig -State $state -Path $path

            $result.Invalid | Should -Be $true
            $state.steps.Count | Should -Be 18
            # ComponentCleanup und UserScripts sind standardmaessig aus.
            @($state.steps | Where-Object { -not $_.enabled }).Count | Should -Be 2
            $state.steps[(Find-TuiStepIndex -State $state -Id 'ComponentCleanup')].enabled | Should -BeFalse
            $state.steps[(Find-TuiStepIndex -State $state -Id 'UserScripts')].enabled | Should -BeFalse
        }
        finally {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }

    It 'verwirft eine aktuelle JSON mit fehlendem Detail-Schluessel' {
        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            $state = New-TuiState
            $config = ConvertTo-TuiConfigObject -State $state
            $config.Remove('remoteLinuxReboot') | Out-Null
            $config | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $path -Encoding UTF8

            $gelesen = New-TuiState
            $result = Import-TuiConfig -State $gelesen -Path $path

            $result.Invalid | Should -Be $true
            $result.Message | Should -Match 'ungueltig'
        }
        finally {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }

    It 'startet bei defekter Datei mit Standardwerten und meldet die Ungueltigkeit' {
        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            '{ das ist kein json' | Set-Content -LiteralPath $path -Encoding UTF8

            $state = New-TuiState
            $result = Import-TuiConfig -State $state -Path $path
            $result.Loaded | Should -Be $false
            $result.Invalid | Should -Be $true
            $result.Message | Should -Be 'Konfiguration ungueltig - Standardwerte werden verwendet.'
            $state.steps.Count | Should -Be 18
            $state.steps[0].enabled | Should -Be $true
        }
        finally {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }

    It 'fehlt die Datei, bleibt der Zustand unveraendert' {
        $state = New-TuiState
        $result = Import-TuiConfig -State $state -Path (Join-Path ([IO.Path]::GetTempPath()) 'gibt-es-nicht.json')
        $result.Loaded | Should -Be $false
        $result.Invalid | Should -Be $false
        $state.steps.Count | Should -Be 18
    }

    It 'zeigt die Meldung einer ungueltigen Konfiguration im TUI-Hinweis an' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $tuiText = Get-Content -LiteralPath (Join-Path $repoRoot 'TUI\TUI.ps1') -Raw
        $tuiText.Contains('$configImport = Import-TuiConfig -State $state -Path $ConfigPath') | Should -Be $true
        $tuiText.Contains('$noticeLines += [string]$configImport.Message') | Should -Be $true
    }

    It 'erzeugt ein Konfigurationsobjekt mit allen Unteroptionen' {
        $state = New-TuiState
        $state.spybotScan = $true
        $state.cleanupOldLogs = $true
        $objekt = ConvertTo-TuiConfigObject -State $state

        $objekt.steps.Count | Should -Be 18
        ($objekt.steps | ForEach-Object { $_.id }) | Should -Not -Contain 'Dism'
        ($objekt.steps | ForEach-Object { $_.id }) | Should -Not -Contain 'Sfc2'
        ($objekt.steps | ForEach-Object { $_.id }) | Should -Not -Contain 'DevCache'
        $objekt.dismRestoreHealth | Should -BeFalse
        $objekt.sfcSecondPass | Should -Be 'auto'
        $objekt.devCache | Should -Be 'auto'
        $objekt.gameSideQuest | Should -Be $true
        $objekt.cliReaAgents | Should -Be $true
        $objekt.spybotScan | Should -Be $true
        $objekt.bloatwareJavaAutoUpdater | Should -Be $true
        $objekt.bloatwareJackettService | Should -Be $true
        @($objekt.PSObject.Properties.Name) | Should -Not -Contain 'bloatwareAutostartDisable'
        $objekt.storeExternalUpdates | Should -Be $false
        $objekt.windowsUpdateCacheClear | Should -Be $false
        $objekt.javaStopProcesses | Should -Be $false
        $objekt.cleanupOldLogs | Should -Be $true
    }

    It 'schreibt DISM als Detaileinstellung in die Konfiguration' {
        $state = New-TuiState
        $state.dismRestoreHealth = $true
        $objekt = ConvertTo-TuiConfigObject -State $state

        $objekt.dismRestoreHealth | Should -BeTrue
        $objekt.sfcSecondPass | Should -Be 'auto'
        @($objekt.steps | Where-Object { $_.id -in @('Dism', 'Sfc2') }).Count | Should -Be 0
    }

    It 'behaelt DISM ohne SFC und leitet SFC 2 daraus ab' {
        $state = New-TuiState
        $state.dismRestoreHealth = $true
        $state.steps[(Find-TuiStepIndex -State $state -Id 'Sfc1')].enabled = $false
        $objekt = ConvertTo-TuiConfigObject -State $state

        $objekt.dismRestoreHealth | Should -BeTrue
        $objekt.sfcSecondPass | Should -Be 'auto'
        (Get-TuiSfcSecondPassStoredValue -State $state) | Should -BeFalse
    }

    It 'haelt den SFC-Timeout fuer den zweiten Durchlauf im Hauptpunkt' {
        $state = New-TuiState
        $state.steps[(Find-TuiStepIndex -State $state -Id 'Sfc1')].timeout = 9
        $objekt = ConvertTo-TuiConfigObject -State $state

        (($objekt.steps | Where-Object { $_.id -eq 'Sfc1' }).timeout) | Should -Be 9
        @($objekt.steps | Where-Object { $_.id -eq 'Sfc2' }).Count | Should -Be 0
    }

    It 'behaelt DISM ohne SFC beim Konfigurations-Roundtrip' {
        $state = New-TuiState
        $state.dismRestoreHealth = $true
        $state.steps[(Find-TuiStepIndex -State $state -Id 'Sfc1')].enabled = $false

        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            Export-TuiConfig -State $state -Path $path
            $gelesen = New-TuiState
            Import-TuiConfig -State $gelesen -Path $path

            $gelesen.dismRestoreHealth | Should -BeTrue
            $gelesen.steps[(Find-TuiStepIndex -State $gelesen -Id 'Sfc1')].enabled | Should -BeFalse
        }
        finally {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }

    It 'behaelt die Kopplung der Entwickler-Caches beim Konfigurations-Roundtrip' {
        $state = New-TuiState
        $state.steps[(Find-TuiStepIndex -State $state -Id 'DiskCleanup')].enabled = $false

        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            Export-TuiConfig -State $state -Path $path
            $gelesen = New-TuiState
            Import-TuiConfig -State $gelesen -Path $path

            $gelesen.steps[(Find-TuiStepIndex -State $gelesen -Id 'DiskCleanup')].enabled | Should -BeFalse
            $objekt = ConvertTo-TuiConfigObject -State $gelesen
            $objekt.devCache | Should -Be 'auto'
            @($objekt.steps | Where-Object { $_.id -eq 'DevCache' }).Count | Should -Be 0
            (Get-TuiDevCacheStoredValue -State $gelesen) | Should -BeFalse
        }
        finally {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'TUI: Detaileinstellungen und Detailblock' {

    It 'liefert 14 feinkonfigurierbare Punkte in TUI-Reihenfolge' {
        (Get-TuiDetailStepList) -join ',' | Should -Be 'Sfc1,AdditionalPrograms,Bloatware,Java,MikTex,Games,Conda,CliTools,DiskCleanup,LinuxSystems,AvDefinitions,Store,WinUpdate,UserScripts'
        Test-TuiDetailStep -StepId 'Sfc1' | Should -Be $true
        Test-TuiDetailStep -StepId 'AdditionalPrograms' | Should -Be $true
        Test-TuiDetailStep -StepId 'UserScripts' | Should -Be $true
        Test-TuiDetailStep -StepId 'AvDefinitions' | Should -Be $true
        Test-TuiDetailStep -StepId 'LinuxSystems' | Should -Be $true
        foreach ($id in @('Choco', 'ArtCraft', 'ComponentCleanup', 'Defrag')) {
            Test-TuiDetailStep -StepId $id | Should -Be $false
        }
        (Get-TuiDetailOptionDefinition).Count | Should -Be 62
    }

    It 'faechert die Detaileinstellungen je Hauptpunkt auf' {
        $bloat = @(Get-TuiDetailOptionList -State (New-TuiState) -StepId 'Bloatware')
        $bloat.Count | Should -Be 18
        $bloat[0].Label | Should -Be 'Java Auto Updater (jusched)'
        $bloat[1].Label | Should -Be 'JackettService'
        $bloat[0].Hint | Should -Be 'Autostart · Autostart aus'
        $bloat[1].Hint | Should -Be 'Autostart · Autostart aus'
        @($bloat.Label) | Should -Not -Contain 'Bloatware-Autostarts deaktivieren'
        (Get-TuiDetailOptionList -State (New-TuiState) -StepId 'MikTex').Label | Should -Contain 'LyX-Update'
        (Get-TuiDetailOptionList -State (New-TuiState) -StepId 'Games').Count | Should -Be 7
        (Get-TuiDetailOptionList -State (New-TuiState) -StepId 'Games').Label | Should -Contain 'SideQuest'
        $cli = @(Get-TuiDetailOptionList -State (New-TuiState) -StepId 'CliTools')
        $cli.Count | Should -Be 12
        ($cli.Label -join '|') | Should -Match 'opencode'
        ($cli.Label -join '|') | Should -Match 'OpenSpec'
        ($cli.Label -join '|') | Should -Match 'PSScriptAnalyzer'
        ($cli.Label -join '|') | Should -Match 'OCCT'
        ($cli.Label -join '|') | Should -Match 'rea-agents'
        (Get-TuiDetailOptionList -State (New-TuiState) -StepId 'LinuxSystems').Count | Should -Be 5
        (Get-TuiDetailOptionList -State (New-TuiState) -StepId 'LinuxSystems').Label | Should -Be @('VirtualBox-Update', 'Raspberry Pi 3B (pi3)', 'Raspberry Pi 5 (docker)', 'Neustart bei Bedarf ausführen', 'Neustart Remote-Geräte')
        (Get-TuiDetailOptionList -State (New-TuiState) -StepId 'AvDefinitions').Label | Should -Be @('Definitions-Update', 'Definitionen- und Programmupdate', 'Defender-Schnellscan', 'Spybot-Systemscan')
    }

    It 'oeffnet die Detaileinstellungen mit Bild↓ und kehrt mit Bild↑ zurueck' {
        $state = New-TuiState
        $state.cursor = Find-TuiStepIndex -State $state -Id 'AvDefinitions'
        $state.pane = 0

        Invoke-TuiKey -State $state -Key (New-TestKey 'PageDown') | Should -Be 'weiter'
        $state.page | Should -Be 'detail'
        $state.detailStep | Should -Be 'AvDefinitions'
        $state.detailCursor | Should -Be 0

        Invoke-TuiKey -State $state -Key (New-TestKey 'DownArrow') | Out-Null
        $state.detailCursor | Should -Be 1
        Invoke-TuiKey -State $state -Key (New-TestKey 'PageUp') | Should -Be 'weiter'
        $state.page | Should -Be 'main'
    }

    It 'meldet fuer Punkte ohne Detaileinstellungen detail-missing' {
        $state = New-TuiState
        $state.cursor = Find-TuiStepIndex -State $state -Id 'Choco'
        $state.pane = 0

        Invoke-TuiKey -State $state -Key (New-TestKey 'PageDown') | Should -Be 'detail-missing'
        $state.page | Should -Be 'main'
    }

    It 'springt mit Bild↓ auf der Detailseite zum naechsten feinkonfigurierbaren Punkt' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'Sfc1'
        $state.detailCursor = 1

        Invoke-TuiKey -State $state -Key (New-TestKey 'PageDown') | Out-Null
        $state.detailStep | Should -Be 'AdditionalPrograms'
        $state.detailCursor | Should -Be 0
        $state.detailStep = 'AdditionalPrograms'
        Invoke-TuiKey -State $state -Key (New-TestKey 'PageDown') | Out-Null
        $state.detailStep | Should -Be 'Bloatware'
        $state.detailStep = 'Bloatware'
        Invoke-TuiKey -State $state -Key (New-TestKey 'PageDown') | Out-Null
        $state.detailStep | Should -Be 'Java'
        $state.detailStep = 'UserScripts'
        Invoke-TuiKey -State $state -Key (New-TestKey 'PageDown') | Out-Null
        $state.detailStep | Should -Be 'Sfc1'
    }

    It 'liefert auf der Detailseite die Aktion detail-block fuer Ende' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'AvDefinitions'
        Invoke-TuiKey -State $state -Key (New-TestKey 'End') | Should -Be 'detail-block'
        Invoke-TuiKey -State $state -Key ([ConsoleKeyInfo]::new([char]0, 'End', $false, $false, $false)) | Should -Be 'detail-block'
    }

    It 'schaltet abgeleitete Optionen zwischen auto und manuell um' {
        $state = New-TuiState
        $state.dismRestoreHealth = $true
        $sfc2Default = Get-TuiDetailOptionDescriptor -State $state -StepId 'Sfc1' -Index 1
        $sfc2Default.Mode | Should -Be 'auto'
        $sfc2Default.Effective | Should -Be $true
        $state.page = 'detail'
        $state.detailStep = 'Sfc1'
        $state.detailCursor = 1
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.sfcSecondPass | Should -Be 'off'
        (Get-TuiDetailOptionDescriptor -State $state -StepId 'Sfc1' -Index 1).Effective | Should -Be $false
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.sfcSecondPass | Should -Be 'on'
        (Get-TuiDetailOptionDescriptor -State $state -StepId 'Sfc1' -Index 1).TypeLabel | Should -Be 'manuell (ein)'

        # Entwickler-Caches folgen im Modus auto der Datentraegerbereinigung.
        $state = New-TuiState
        (Get-TuiDetailOptionDescriptor -State $state -StepId 'DiskCleanup' -Index 4).Effective | Should -Be $true
        $state.steps[(Find-TuiStepIndex -State $state -Id 'DiskCleanup')].enabled = $false
        (Get-TuiDetailOptionDescriptor -State $state -StepId 'DiskCleanup' -Index 4).Effective | Should -Be $false
        $state.page = 'detail'
        $state.detailStep = 'DiskCleanup'
        $state.detailCursor = 4
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.devCache | Should -Be 'on'
        (Get-TuiDetailOptionDescriptor -State $state -StepId 'DiskCleanup' -Index 4).Effective | Should -Be $true

        $state = New-TuiState
        $state.cleanupTempDirectories = $false
        $state.cleanupRecycleBin = $false
        $state.cleanupCleanMgr = $false
        (Get-TuiDetailOptionDescriptor -State $state -StepId 'DiskCleanup' -Index 4).Effective | Should -Be $false
        $state.cleanupRecycleBin = $true
        (Get-TuiDetailOptionDescriptor -State $state -StepId 'DiskCleanup' -Index 4).Effective | Should -Be $true
    }

    It 'koppelt Defender-Schnellscan und Spybot-Systemscan an die Unteroption Systemscan' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'AvDefinitions'
        $quickScan = Get-TuiDetailOptionDescriptor -State $state -StepId 'AvDefinitions' -Index 2
        $spybotScan = Get-TuiDetailOptionDescriptor -State $state -StepId 'AvDefinitions' -Index 3
        $quickScan.Enabled | Should -Be $true
        $quickScan.Usable | Should -Be $false
        $quickScan.Effective | Should -Be $false
        $quickScan.DependencyText | Should -Match 'Systemscan durchführen'
        $spybotScan.Usable | Should -Be $false
        $spybotScan.Effective | Should -Be $false

        $state.avSystemScan = $true
        $quickScan = Get-TuiDetailOptionDescriptor -State $state -StepId 'AvDefinitions' -Index 2
        $spybotScan = Get-TuiDetailOptionDescriptor -State $state -StepId 'AvDefinitions' -Index 3
        $quickScan.Usable | Should -Be $true
        $quickScan.Effective | Should -Be $true
        $spybotScan.Usable | Should -Be $true
        $spybotScan.Effective | Should -Be $false

        # Update erst abwaehlen, dann Spybot-Systemscan einschalten -> Vorschlag.
        $state.detailCursor = 1
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.spybotUpdate | Should -Be $false
        $state.detailCursor = 3
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Should -Be 'detail-suggestion'
        $state.spybotScan | Should -Be $true
        $state.spybotUpdate | Should -Be $true
        # Update bleibt unabhaengig abwaehlbar, waehrend der Scan an bleibt.
        $state.detailCursor = 1
        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Out-Null
        $state.spybotUpdate | Should -Be $false
        $state.spybotScan | Should -Be $true
    }

    It 'schreibt alle Detaileinstellungen in die Konfiguration und liest sie zurueck' {
        $state = New-TuiState
        $state.sfcSecondPass = 'on'
        $state.devCache = 'off'
        $state.miktexPackageDatabase = $false
        $state.lyxUpdate = $false
        $state.gameSteam = $false
        $state.cliOcct = $false
        $state.defenderQuickScan = $false
        $state.spybotUpdate = $false
        $state.bloatwareNvidiaApp = $false
        $state.bloatwarePowerShell2 = $false
        $state.bloatwareJackettService = $false
        $state.remoteLinuxRebootForce = $true
        $state.avSystemScan = $true

        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            Export-TuiConfig -State $state -Path $path
            $raw = Get-Content -LiteralPath $path -Raw
            $raw | Should -Match '"sfcSecondPass":\s*"on"'
            $raw | Should -Match '"devCache":\s*"off"'
            $raw | Should -Match '"lyxUpdate":\s*false'
            $raw | Should -Match '"bloatwareNvidiaApp":\s*false'
            $raw | Should -Match '"bloatwareJackettService":\s*false'
            $raw | Should -Match '"remoteLinuxRebootForce":\s*true'
            $raw | Should -Match '"avSystemScan":\s*true'

            $gelesen = New-TuiState
            Import-TuiConfig -State $gelesen -Path $path
            $gelesen.sfcSecondPass | Should -Be 'on'
            $gelesen.devCache | Should -Be 'off'
            $gelesen.miktexPackageDatabase | Should -Be $false
            $gelesen.lyxUpdate | Should -Be $false
            $gelesen.gameSteam | Should -Be $false
            $gelesen.cliOcct | Should -Be $false
            $gelesen.defenderQuickScan | Should -Be $false
            $gelesen.spybotUpdate | Should -Be $false
            $gelesen.bloatwareNvidiaApp | Should -Be $false
            $gelesen.bloatwarePowerShell2 | Should -Be $false
            $gelesen.bloatwareJackettService | Should -Be $false
            $gelesen.remoteLinuxRebootForce | Should -Be $true
            $gelesen.avSystemScan | Should -Be $true
            # Nicht gesetzte Werte bleiben auf dem Standard.
            $gelesen.gameEpic | Should -Be $true
            $gelesen.miktexPackages | Should -Be $true
        }
        finally {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }

    It 'behaelt die isolierte Update-Cache-Auswahl bei ausgeschaltetem Windows Update im Roundtrip' {
        $state = New-TuiState
        $state.steps[(Find-TuiStepIndex -State $state -Id 'WinUpdate')].enabled = $false
        $state.winUpdateCache = $true
        $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_' + [guid]::NewGuid().ToString('N') + '.json')
        try {
            Export-TuiConfig -State $state -Path $path
            $gelesen = New-TuiState
            Import-TuiConfig -State $gelesen -Path $path
            Update-TuiDependency -State $gelesen
            $gelesen.steps[(Find-TuiStepIndex -State $gelesen -Id 'WinUpdate')].enabled | Should -Be $false
            $gelesen.winUpdateCache | Should -Be $true
        }
        finally {
            Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        }
    }

    It 'behaelt die Detailseite bei F5 und setzt die Optionen zurueck' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'AvDefinitions'
        $state.detailCursor = 1
        $state.avSystemScan = $true
        $state.spybotScan = $true
        $state.spybotUpdate = $false
        $state.steps[(Find-TuiStepIndex -State $state -Id 'AvDefinitions')].timeout = 46

        Invoke-TuiKey -State $state -Key (New-TestKey 'F5') | Out-Null

        $state.page | Should -Be 'detail'
        $state.detailStep | Should -Be 'AvDefinitions'
        $state.detailCursor | Should -Be 0
        $state.avSystemScan | Should -Be $false
        $state.spybotScan | Should -Be $false
        $state.spybotUpdate | Should -Be $true
        $state.steps[(Find-TuiStepIndex -State $state -Id 'AvDefinitions')].timeout | Should -Be 11
    }

    It 'behandelt Tab und Pfeiltasten auf der Detailseite ohne Hauptmenue-Wechsel' {
        $state = New-TuiState
        $state.page = 'detail'
        $state.detailStep = 'Sfc1'
        Invoke-TuiKey -State $state -Key (New-TestKey 'Tab') | Should -Be 'unbehandelt'
        Invoke-TuiKey -State $state -Key (New-TestKey 'LeftArrow') | Should -Be 'unbehandelt'
        Invoke-TuiKey -State $state -Key (New-TestKey 'RightArrow') | Should -Be 'unbehandelt'
    }
}

Describe 'TUI: WSL-Passwort und Verfuegbarkeit' {

    It 'setzt WSL standardmaessig auf verfuegbar ohne Passwortbedarf' {
        $state = New-TuiState
        $state.wslAvailable | Should -Be $true
        $state.wslPasswordRequired | Should -Be $false
    }

    It 'laesst Linux-Systeme ohne apt-Distribution bedienbar und behaelt den Grund' {
        $state = New-TuiState -WslAvailable $false -WslBlockedReason 'WSL mit einem apt-gesteuerten Unix ist nicht verfuegbar.'
        $linux = Find-TuiStepIndex -State $state -Id 'LinuxSystems'
        $state.steps[$linux].enabled = $false
        $state.cursor = $linux
        $state.pane = 0

        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Should -Be 'weiter'
        $state.steps[$linux].enabled | Should -Be $true
        $state.wslAvailable | Should -Be $false
        $state.wslBlockedReason | Should -Be 'WSL mit einem apt-gesteuerten Unix ist nicht verfuegbar.'
    }

    It 'fordert beim Aktivieren von Linux-Systeme mit fehlendem WSL-Passwort die Abfrage an' {
        $state = New-TuiState -WslPasswordRequired $true
        $linux = Find-TuiStepIndex -State $state -Id 'LinuxSystems'
        $state.steps[$linux].enabled = $false
        $state.cursor = $linux
        $state.pane = 0

        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Should -Be 'wsl-prompt'
        $state.steps[$linux].enabled | Should -Be $false
    }

    It 'fragt im aktiven Konfigurationsmodus nicht nach dem WSL-Passwort' {
        $state = New-TuiState -WslPasswordRequired $true -StartBlocked $true -StartBlockedReason 'Die vor 2 Minuten gestartete Vollwartung ist noch aktiv.'
        $linux = Find-TuiStepIndex -State $state -Id 'LinuxSystems'
        $state.steps[$linux].enabled = $false
        $state.cursor = $linux
        $state.pane = 0

        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Should -Be 'weiter'
        $state.steps[$linux].enabled | Should -Be $true
    }

    It 'schaltet Linux-Systeme ohne Passwortbedarf normal um' {
        $state = New-TuiState
        $linux = Find-TuiStepIndex -State $state -Id 'LinuxSystems'
        $state.steps[$linux].enabled = $false
        $state.cursor = $linux
        $state.pane = 0

        Invoke-TuiKey -State $state -Key (New-TestKey 'Spacebar') | Should -Be 'weiter'
        $state.steps[$linux].enabled | Should -Be $true
    }

    It 'behaelt den WSL-Passwortstatus bei F5' {
        $state = New-TuiState -WslPasswordRequired $true
        $linux = Find-TuiStepIndex -State $state -Id 'LinuxSystems'
        $state.steps[$linux].enabled = $false

        Invoke-TuiKey -State $state -Key (New-TestKey 'F5') | Out-Null

        $state.wslPasswordRequired | Should -Be $true
        $state.steps[$linux].enabled | Should -Be $true
    }

    It 'behaelt den WSL-Grund bei F5' {
        $state = New-TuiState -WslAvailable $false -WslBlockedReason 'gesperrt'
        $state.steps[(Find-TuiStepIndex -State $state -Id 'LinuxSystems')].enabled = $false

        Invoke-TuiKey -State $state -Key (New-TestKey 'F5') | Out-Null

        $state.wslAvailable | Should -Be $false
        $state.wslBlockedReason | Should -Be 'gesperrt'
        $state.steps[(Find-TuiStepIndex -State $state -Id 'LinuxSystems')].enabled | Should -Be $true
    }
}

Describe 'TUI: Modulmanifest finden' {

    It 'findet das Manifest im Repository-Layout' {
        $tuiRoot = Join-Path $repoRoot 'TUI'
        $expected = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

        (Resolve-TuiModuleManifest -TuiRoot $tuiRoot) | Should -Be $expected
    }

    It 'findet das Manifest im Bundle-Layout (.module\TUI)' {
        $tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_' + [guid]::NewGuid().ToString('N'))
        $tempModule = Join-Path $tempRoot '.module'
        $tempTui = Join-Path $tempModule 'TUI'
        New-Item -ItemType Directory -Path $tempTui -Force | Out-Null
        $manifest = Join-Path $tempModule 'WinMaintenance.psd1'
        Copy-Item -LiteralPath (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Destination $manifest -Force

        try {
            (Resolve-TuiModuleManifest -TuiRoot $tempTui) | Should -Be $manifest
        }
        finally {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'liefert $null, wenn kein Manifest vorhanden ist' {
        $tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tui_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null

        try {
            (Resolve-TuiModuleManifest -TuiRoot $tempRoot) | Should -BeNullOrEmpty
        }
        finally {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
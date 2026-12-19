<#
.SYNOPSIS
    Reine Zustands- und Tastenlogik der TUI (ohne Konsolenausgabe).

.DESCRIPTION
    Wird von 'TUI.ps1' dot-sourced. Die Datei enthaelt bewusst keine
    Ausgabe und keine Konsolenzugriffe, damit die Logik in den Pester-Tests
    ohne Terminal geprueft werden kann.

    Alle Zuordnungen von Wartungsschritten zu ihren Unteroptionen stehen nur
    noch hier und werden ueber die Schritt-Id aufgeloest. Frueher standen die
    Zeilennummern an mehreren Stellen im Rendering und in der Tastenlogik;
    dadurch blieb nach dem Einfuegen eines Schritts eine Unteroption
    umschaltbar bzw. nicht mehr umschaltbar.
#>

function Resolve-TuiModuleManifest {
    <#
    .SYNOPSIS
        Findet das Modulmanifest der TUI im Repository- und im Bundle-Layout.

    .DESCRIPTION
        Im Repository liegt das Manifest unter '..\WinMaintenance\WinMaintenance.psd1'.
        Im Deploy-Bundle liegt der extrahierte Modulordner direkt neben 'TUI',
        das Manifest also unter '..\WinMaintenance.psd1'. Ohne diese Suche zeigte
        die TUI im Bundle die Ersatzversion 0.0.0 an.

    .PARAMETER TuiRoot
        Verzeichnis der TUI-Dateien (im Regelfall der eigene PSScriptRoot).

    .OUTPUTS
        System.String - vollstaendiger Pfad des Manifests oder $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$TuiRoot
    )

    $candidates = @(
        (Join-Path $TuiRoot '..\WinMaintenance\WinMaintenance.psd1'),
        (Join-Path $TuiRoot '..\WinMaintenance.psd1')
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    return $null
}

function Get-TuiBuildSuffix {
    <#
    .SYNOPSIS
        Liefert die Build-Kennung der TUI-Variante.

    .DESCRIPTION
        Im Deploy-Bundle liegt das Modulmanifest im Ordner '.module'; dort
        lautet die Anzeige 'sf' (Single-File). Im Repository liegt es unter
        'WinMaintenance' und die Kennung bleibt leer. Die ModuleVersion selbst
        bleibt unveraendert, weil sie ein gueltiger System.Version-Wert sein
        muss.

    .PARAMETER ModuleManifest
        Aufgeloester Pfad des Modulmanifests (siehe
        Resolve-TuiModuleManifest).

    .OUTPUTS
        System.String - 'sf' im Bundle, sonst ein leerer String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ModuleManifest
    )

    $moduleRoot = Split-Path -Parent $ModuleManifest
    if ([string]::IsNullOrWhiteSpace($moduleRoot)) {
        return ''
    }
    $leaf = Split-Path -Leaf ($moduleRoot.TrimEnd([char[]]@('\', '/')))
    if ($leaf -eq '.module') {
        return 'sf'
    }
    return ''
}

function Get-TuiStepDefinition {
    <#
    .SYNOPSIS
        Liefert die Standardliste der Wartungsschritte fuer die TUI.

    .DESCRIPTION
        Jeder Schritt ist eine Hashtable mit Id, Name, Gruppe, Enabled und
        Timeout in Minuten. Die Reihenfolge entspricht der Anzeige und der
        Nummerierung in der TUI; sie legt nicht die Ausfuehrungsreihenfolge
        des Hauptskripts fest.

    .EXAMPLE
        $steps = Get-TuiStepDefinition
    #>
    [CmdletBinding()]
    [OutputType([hashtable[]])]
    param()

    return @(
        @{ id = 'Sfc1'; name = 'SFC ScanNow'; group = 'Reparatur'; enabled = $true; requiresElevation = $true; timeout = 6 },
        @{ id = 'Choco'; name = 'Chocolatey Upgrade'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 11 },
        @{ id = 'Bloatware'; name = 'Bloatware deinstallieren'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 0 },
        @{ id = 'Java'; name = 'Java-Updates'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 7 },
        @{ id = 'MikTex'; name = 'MiKTeX/LaTeX Update'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 15 },
        @{ id = 'ArtCraft'; name = 'ArtCraft-Apps aktualisieren'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 25 },
        @{ id = 'Games'; name = 'Spiele aktualisieren'; group = 'Updates'; enabled = $true; requiresElevation = $false; timeout = 29 },
        @{ id = 'VirtualBox'; name = 'VirtualBox-Update'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 8 },
        @{ id = 'Conda'; name = 'Conda Update (Python)'; group = 'Updates'; enabled = $true; requiresElevation = $false; timeout = 7 },
        @{ id = 'CliTools'; name = 'CLI-Tools aktualisieren'; group = 'Updates'; enabled = $true; requiresElevation = $false; timeout = 8 },
        @{ id = 'DiskCleanup'; name = 'Datentraegerbereinigung'; group = 'Bereinigung'; enabled = $true; requiresElevation = $true; timeout = 11 },
        @{ id = 'ComponentCleanup'; name = 'DISM WinSxS-Bereinigung'; group = 'Reparatur'; enabled = $false; requiresElevation = $true; timeout = 41 },
        @{ id = 'Wsl'; name = 'Ubuntu-Update (WSL)'; group = 'Updates'; enabled = $true; requiresElevation = $false; timeout = 5 },
        @{ id = 'Defrag'; name = 'Defragmentierung'; group = 'Reparatur'; enabled = $true; requiresElevation = $true; timeout = 15 },
        @{ id = 'Defender'; name = 'Defender Update + Schnellscan'; group = 'Sicherheit'; enabled = $true; requiresElevation = $false; timeout = 6 },
        @{ id = 'Spybot'; name = 'Spybot-Update'; group = 'Sicherheit'; enabled = $true; requiresElevation = $false; timeout = 5; defaultTimeout = 5; scanBonus = 35 },
        @{ id = 'Store'; name = 'Microsoft Store Updates'; group = 'Updates'; enabled = $true; requiresElevation = $false; timeout = 4 },
        @{ id = 'WinUpdate'; name = 'Windows Update'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 12 }
    )
}

function Get-TuiOptionDefinition {
    <#
    .SYNOPSIS
        Liefert die Unteroptionen mit ihrer Zuordnung zu Wartungsschritten.

    .DESCRIPTION
        Jede Unteroption nennt die Schritt-Id, das Zustandsfeld, das
        umgeschaltet wird, und den Anzeigetext. Die Zeilennummer im Menue wird
        daraus berechnet und nicht mehr fest verdrahtet.

    .EXAMPLE
        Get-TuiOptionDefinition | Where-Object StepId -eq 'Spybot'
    #>
    [CmdletBinding()]
    param()

    return @(
        @{ StepId = 'Sfc1'; Flag = 'dismRestoreHealth'; Label = 'DISM RestoreHealth'; Gated = $false; RequiresAvailable = $true; RequiresElevation = $true },
        @{ StepId = 'DiskCleanup'; Flag = 'cleanupOldLogs'; Label = 'Alte WinMaintenance-Logs löschen'; Gated = $false; RequiresElevation = $false },
        @{ StepId = 'Bloatware'; Flag = 'bloatAutostart'; Label = 'Bloatware-Autostarts deaktivieren'; Gated = $false; RequiresElevation = $true },
        @{ StepId = 'Java'; Flag = 'javaStop'; Label = 'Java zum Updaten forciert beenden'; Gated = $true; RequiresElevation = $false },
        @{ StepId = 'Conda'; Flag = 'condaAllEnvironments'; Label = 'Alle Environments vollstaendig aktualisieren'; Gated = $true; RequiresElevation = $false },
        @{ StepId = 'WinUpdate'; Flag = 'winUpdateCache'; Label = 'Update-Cache vorher sicher leeren'; Gated = $true; RequiresElevation = $false },
        @{ StepId = 'Spybot'; Flag = 'spybotScan'; Label = 'Vollstaendigen System-Scan durchfuehren'; Gated = $true; RequiresElevation = $true },
        @{ StepId = 'Store'; Flag = 'storeExt'; Label = 'Store-fremde Apps (z.B. KeePassXC) mit aktualisieren'; Gated = $true; RequiresElevation = $false }
    )
}

function New-TuiState {
    <#
    .SYNOPSIS
        Erzeugt einen frischen TUI-Zustand mit den Standardwerten.

    .EXAMPLE
        $state = New-TuiState
    #>
    # Reine Zustandserzeugung im Speicher, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [bool]$ElevationAvailable = $true,
        [bool]$WslAvailable = $true,
        [bool]$WslPasswordRequired = $false,
        [string]$WslBlockedReason = '',
        [bool]$DisableWatchdog = $false,
        [hashtable]$BlockedSteps = @{},
        [bool]$MikTexRequiresElevation = $true,
        [bool]$StartBlocked = $false,
        [string]$StartBlockedReason = ''
    )

    return @{
        steps = @(Get-TuiStepDefinition)
        javaStop = $false
        bloatAutostart = $true
        storeExt = $false
        winUpdateCache = $false
        spybotScan = $false
        condaAllEnvironments = $true
        cleanupOldLogs = $false
        elevationAvailable = $ElevationAvailable
        mikTexRequiresElevation = $MikTexRequiresElevation
        wslAvailable = $WslAvailable
        wslPasswordRequired = $WslPasswordRequired
        wslBlockedReason = $WslBlockedReason
        watchdogDisabled = $DisableWatchdog
        blockedSteps = $BlockedSteps
        startBlocked = $StartBlocked
        startBlockedReason = $StartBlockedReason
        dismRestoreHealth = $false
        dismTimeout = 25
        cursor = 0
        pane = 0
        prevCursor = 0
    }
}

function Find-TuiStepIndex {
    <#
    .SYNOPSIS
        Ermittelt die Zeilennummer eines Schritts anhand seiner Id.

    .DESCRIPTION
        Liefert -1, wenn die Id nicht vorkommt.

    .EXAMPLE
        Find-TuiStepIndex -State $state -Id 'Spybot'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [string]$Id
    )

    for ($i = 0; $i -lt $State.steps.Count; $i++) {
        if ($State.steps[$i].id -eq $Id) { return $i }
    }
    return -1
}

function Set-TuiSpybotScan {
    <#
    .SYNOPSIS
        Schaltet den vollstaendigen Spybot-System-Scan um und passt das Zeitlimit an.

    .DESCRIPTION
        Die Unteroption 'Vollstaendigen System-Scan durchfuehren' erhoeht den
        Vorgabewert des Spybot-Timeouts um 35 Minuten (5 -> 40). Wird sie
        wieder abgewaehlt, sinkt das Zeitlimit um 35 Minuten, aber nie unter
        den Standardwert von 5 Minuten. Ein mit Cursor ←/→ manuell
        gesetzter Wert bleibt sonst erhalten.

    .EXAMPLE
        Set-TuiSpybotScan -State $state -Enabled $true
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [bool]$Enabled
    )

    if ([bool]$State.spybotScan -eq $Enabled) { return }

    $index = Find-TuiStepIndex -State $State -Id 'Spybot'
    if ($index -ge 0) {
        $step = $State.steps[$index]
        $bonus = 35
        if ($step.ContainsKey('scanBonus')) { $bonus = [int]$step.scanBonus }
        $defaultTimeout = 5
        if ($step.ContainsKey('defaultTimeout')) { $defaultTimeout = [int]$step.defaultTimeout }

        if ($Enabled) {
            $step.timeout = [int]$step.timeout + $bonus
        }
        else {
            $step.timeout = [Math]::Max($defaultTimeout, [int]$step.timeout - $bonus)
        }
    }

    $State.spybotScan = $Enabled
}


function Test-TuiStepAvailable {
    <#
    .SYNOPSIS
        Prueft, ob ein Schritt in diesem Lauf ausfuehrbar ist.

    .DESCRIPTION
        Ohne UAC-Freigabe (State-Feld 'elevationAvailable' ist falsch) sind
        Schritte mit 'requiresElevation' nicht verfuegbar. Sie werden in der
        TUI als abgewaehlt dargestellt und lassen sich nicht einschalten; die
        gespeicherte Auswahl bleibt aber erhalten.

        Schritte im Feld 'blockedSteps' sind fuer diesen Lauf gesperrt, etwa
        SFC und DISM bei aktivem Windows-Servicing. Auch sie erscheinen
        abgewaehlt, ohne die gespeicherte Auswahl zu veraendern.

        MiKTeX bildet einen Sonderfall: Ein Benutzer-Setup laeuft ohne
        Administratorrechte, ein Shared-Setup nicht. Das Feld
        'mikTexRequiresElevation' des Zustands ueberschreibt deshalb den
        statischen Wert aus der Schrittdefinition.

        Im reinen Konfigurationsmodus eines aktiven parallelen Laufs
        ('startBlocked') sind keine Schritte gesperrt, weil der Start ohnehin
        ausgesetzt ist; dort bleiben alle Auswahlpunkte aenderbar.

    .EXAMPLE
        Test-TuiStepAvailable -State $state -Index 0
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [int]$Index
    )

    if ($Index -lt 0 -or $Index -ge $State.steps.Count) { return $false }
    if ($State.blockedSteps -and $State.blockedSteps.ContainsKey([string]$State.steps[$Index].id)) { return $false }
    $requiresElevation = [bool]$State.steps[$Index].requiresElevation
    if ($State.steps[$Index].id -eq 'MikTex' -and $State.ContainsKey('mikTexRequiresElevation')) {
        $requiresElevation = [bool]$State.mikTexRequiresElevation
    }
    if ([bool]$State.elevationAvailable) { return $true }
    return -not $requiresElevation
}

function Get-TuiOptionRow {
    <#
    .SYNOPSIS
        Liefert die Zeilennummern aller Schritte mit Unteroption.

    .EXAMPLE
        Get-TuiOptionRow -State $state
    #>
    [CmdletBinding()]
    [OutputType([int[]])]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    $rows = @()
    foreach ($definition in (Get-TuiOptionDefinition)) {
        $index = Find-TuiStepIndex -State $State -Id $definition.StepId
        if ($index -ge 0) { $rows += $index }
    }
    return @($rows | Sort-Object)
}

function Get-NearestOptionRow {
    <#
    .SYNOPSIS
        Liefert die naechste Zeile mit Unteroption ab dem Cursor.

    .DESCRIPTION
        Springt beim Wechsel in die rechte Spalte zur naechsten Zeile mit
        Unteroption; gibt es keine mehr, wird die letzte genommen.

    .EXAMPLE
        Get-NearestOptionRow -Cursor 5 -OptionRows @(6, 8, 13, 16, 17)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int]$Cursor,

        [Parameter(Mandatory = $true)]
        [int[]]$OptionRows
    )

    foreach ($row in $OptionRows) {
        if ($row -ge $Cursor) { return $row }
    }
    return $OptionRows[-1]
}

function Get-TuiOptionDescriptor {
    <#
    .SYNOPSIS
        Liefert die Unteroption einer Zeile (oder $null).

    .DESCRIPTION
        Das Ergebnis enthaelt Id, Flag, Label, den aktuellen Wert und ob die
        Unteroption bedienbar ist (Hauptpunkt aktiv, Erhoehung vorhanden).

    .EXAMPLE
        Get-TuiOptionDescriptor -State $state -Index 15
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [int]$Index
    )

    if ($Index -lt 0 -or $Index -ge $State.steps.Count) { return $null }

    $id = $State.steps[$Index].id
    foreach ($definition in (Get-TuiOptionDefinition)) {
        if ($definition.StepId -eq $id) {
            $enabled = [bool]$State[$definition.Flag]
            $optionRequiresElevation = [bool]$definition.RequiresElevation
            $optionAvailable = -not ($optionRequiresElevation -and -not [bool]$State.elevationAvailable)
            $stepAvailable = Test-TuiStepAvailable -State $State -Index $Index
            $stepEnabled = [bool]$State.steps[$Index].enabled

            $usable = $optionAvailable
            $effective = $enabled -and $optionAvailable
            if ($definition.ContainsKey('RequiresAvailable') -and [bool]$definition.RequiresAvailable) {
                $usable = $usable -and $stepAvailable
                $effective = $effective -and $stepAvailable
            }
            if ($definition.Gated) {
                $usable = $usable -and $stepEnabled -and $stepAvailable
                $effective = $effective -and $stepEnabled -and $stepAvailable
            }

            return [pscustomobject]@{
                Id = $id
                Flag = $definition.Flag
                Label = $definition.Label
                Enabled = $enabled
                Usable = $usable
                Gated = [bool]$definition.Gated
                RequiresElevation = $optionRequiresElevation
                Effective = $effective
            }
        }
    }
    return $null
}

function Update-TuiDependency {
    <#
    .SYNOPSIS
        Setzt Abhaengigkeiten zwischen Hauptpunkten und Unteroptionen durch.

    .DESCRIPTION
        Unteroptionen werden abgeschaltet, wenn ihr Hauptpunkt nicht laeuft.
        DISM ist eine Unteroption von SFC ScanNow; ist sie aktiv, bleibt SFC
        davor eingeschaltet. Den zweiten SFC-Durchlauf steuert das Skript
        anhand des Reparaturergebnisses, nicht die TUI.

    .EXAMPLE
        Update-TuiDependency -State $state
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    # SFC und DISM sind unabhaengig waehlbar. Die TUI schaltet SFC nur beim
    # Einschalten von DISM automatisch mit ein; ein spaeteres Abwaehlen von
    # SFC laesst DISM aktiv. Deshalb gibt es hier keine Zwangsbeziehung.

    foreach ($definition in (Get-TuiOptionDefinition)) {
        if (-not $definition.Gated) { continue }
        $index = Find-TuiStepIndex -State $State -Id $definition.StepId
        if ($index -lt 0) { continue }
        if (-not $State.steps[$index].enabled) {
            # Wird der System-Scan durch das Abwaehlen des Hauptpunkts
            # automatisch beendet, faellt auch sein Zeitaufschlag weg.
            if ($definition.Flag -eq 'spybotScan' -and [bool]$State.spybotScan) {
                Set-TuiSpybotScan -State $State -Enabled $false
            }
            $State[$definition.Flag] = $false
        }
    }
}

function ConvertTo-TuiConfigObject {
    <#
    .SYNOPSIS
        Wandelt den TUI-Zustand in das Konfigurationsobjekt (JSON-Form).

    .EXAMPLE
        ConvertTo-TuiConfigObject -State $state | ConvertTo-Json -Depth 5
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    $steps = @()
    foreach ($step in $State.steps) {
        $steps += [ordered]@{ id = $step.id; name = $step.name; group = $step.group; enabled = $step.enabled; timeout = $step.timeout }
        if ($step.id -eq 'Sfc1') {
            # DISM und der zweite SFC-Durchlauf haben keine eigene TUI-Zeile
            # mehr. Sie bleiben als eigene Ausfuehrungsschritte in der
            # Konfiguration, damit das Skript und aeltere Fassungen sie lesen
            # koennen. SFC 2 ist nur moeglich, wenn SFC und DISM aktiv sind.
            $dismEnabled = [bool]$State.dismRestoreHealth
            $sfc2Enabled = $dismEnabled -and [bool]$step.enabled
            $steps += [ordered]@{
                id = 'Dism'; name = 'DISM RestoreHealth'; group = 'Reparatur'
                enabled = $dismEnabled; timeout = [int]$State.dismTimeout
            }
            $steps += [ordered]@{
                id = 'Sfc2'; name = 'SFC (zweiter Durchlauf)'; group = 'Reparatur'
                enabled = $sfc2Enabled; timeout = [int]$step.timeout
            }
        }
        if ($step.id -eq 'DiskCleanup') {
            # Entwickler-Caches sind eine Unteroption der Datentraeger-
            # bereinigung ohne eigenen TUI-Eintrag. Sie bleiben als eigener
            # Ausfuehrungsschritt in der Konfiguration und laufen genau dann,
            # wenn die Datentraegerbereinigung aktiv ist.
            $steps += [ordered]@{
                id = 'DevCache'; name = 'Entwickler-Caches leeren'; group = 'Bereinigung'
                enabled = [bool]$step.enabled; timeout = 2
            }
        }
    }

    return [ordered]@{
        steps = $steps
        javaStopProcesses = $State.javaStop
        bloatwareAutostartDisable = $State.bloatAutostart
        storeExternalUpdates = $State.storeExt
        windowsUpdateCacheClear = $State.winUpdateCache
        spybotScan = $State.spybotScan
        condaAllEnvironments = $State.condaAllEnvironments
        cleanupOldLogs = $State.cleanupOldLogs
    }
}

function Export-TuiConfig {
    <#
    .SYNOPSIS
        Schreibt den TUI-Zustand als JSON-Konfiguration.

    .EXAMPLE
        Export-TuiConfig -State $state -Path '.\WinMaintenance.json'
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not $PSCmdlet.ShouldProcess($Path, 'TUI-Konfiguration schreiben')) { return }

    $directory = Split-Path -Parent $Path
    if ($directory -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $json = ConvertTo-TuiConfigObject -State $State | ConvertTo-Json -Depth 5
    Set-Content -LiteralPath $Path -Value $json -Encoding UTF8
}

function Import-TuiConfig {
    <#
    .SYNOPSIS
        Uebernimmt eine vorhandene JSON-Konfiguration in den TUI-Zustand.

    .DESCRIPTION
        Schritte werden ueber ihre Id zugeordnet; unbekannte Ids bleiben
        unberuecksichtigt, fehlende Eintraege behalten ihren Standardwert.
        Eine unlesbare Datei wird stillschweigend ignoriert (die TUI startet
        dann mit Standardwerten).

    .EXAMPLE
        Import-TuiConfig -State $state -Path '.\WinMaintenance.json'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) { return }

    try {
        $config = (Get-Content -LiteralPath $Path -Raw -Encoding UTF8) | ConvertFrom-Json
    }
    catch {
        return
    }
    if ($null -eq $config) { return }

    if ($null -ne $config.steps) {
        $byId = @{}
        foreach ($entry in $config.steps) { $byId[$entry.id] = $entry }
        # Aeltere Konfigurationen fuehrten den Schritt unter der Id 'Steam'.
        if (-not $byId.ContainsKey('Games') -and $byId.ContainsKey('Steam')) {
            $byId['Games'] = $byId['Steam']
        }
        foreach ($step in $State.steps) {
            if ($byId.ContainsKey($step.id)) {
                $step.enabled = [bool]$byId[$step.id].enabled
                $step.timeout = [int]$byId[$step.id].timeout
            }
        }
        # DISM und SFC 2 sind keine eigenen TUI-Zeilen mehr, bleiben aber in
        # der Konfiguration. DISM steuert die Unteroption von SFC ScanNow.
        if ($byId.ContainsKey('Dism')) {
            $State.dismRestoreHealth = [bool]$byId['Dism'].enabled
            if ($null -ne $byId['Dism'].timeout) { $State.dismTimeout = [int]$byId['Dism'].timeout }
        }
        # Der frueher eigene Schalter fuer Entwickler-Caches wird ignoriert:
        # die Leerung laeuft jetzt automatisch mit der Datentraegerbereinigung.
    }

    if ($null -ne $config.javaStopProcesses) { $State.javaStop = [bool]$config.javaStopProcesses }
    if ($null -ne $config.bloatwareAutostartDisable) { $State.bloatAutostart = [bool]$config.bloatwareAutostartDisable }
    if ($null -ne $config.storeExternalUpdates) { $State.storeExt = [bool]$config.storeExternalUpdates }
    if ($null -ne $config.windowsUpdateCacheClear) { $State.winUpdateCache = [bool]$config.windowsUpdateCacheClear }
    if ($null -ne $config.spybotScan) { $State.spybotScan = [bool]$config.spybotScan }
    if ($null -ne $config.condaAllEnvironments) { $State.condaAllEnvironments = [bool]$config.condaAllEnvironments }
    if ($null -ne $config.cleanupOldLogs) { $State.cleanupOldLogs = [bool]$config.cleanupOldLogs }
}

function Reset-TuiState {
    <#
    .SYNOPSIS
        Setzt den Zustand auf die Standardwerte zurueck (F5).

    .EXAMPLE
        Reset-TuiState -State $state
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    $elevationAvailable = [bool]$State.elevationAvailable
    $mikTexRequiresElevation = [bool]$State.mikTexRequiresElevation
    $wslAvailable = [bool]$State.wslAvailable
    $wslPasswordRequired = [bool]$State.wslPasswordRequired
    $wslBlockedReason = [string]$State.wslBlockedReason
    $watchdogDisabled = [bool]$State.watchdogDisabled
    $blockedSteps = $State.blockedSteps
    $startBlocked = [bool]$State.startBlocked
    $startBlockedReason = [string]$State.startBlockedReason
    $fresh = New-TuiState
    foreach ($key in @($fresh.Keys)) {
        $State[$key] = $fresh[$key]
    }
    # Die Verfuegbarkeit der Erhoehung und der WSL-Status sind
    # Eigenschaften des Laufs, keine Auswahl: F5 darf sie nicht zuruecksetzen.
    $State.elevationAvailable = $elevationAvailable
    $State.mikTexRequiresElevation = $mikTexRequiresElevation
    $State.wslAvailable = $wslAvailable
    $State.wslPasswordRequired = $wslPasswordRequired
    $State.wslBlockedReason = $wslBlockedReason
    # Der Watchdog-Modus kommt aus dem Startparameter und bleibt bei F5.
    $State.watchdogDisabled = $watchdogDisabled
    # Servicing-Sperren sind Eigenschaften des Laufs, keine Auswahl.
    $State.blockedSteps = $blockedSteps
    if (-not $wslAvailable -or $wslPasswordRequired) {
        $wslIndex = Find-TuiStepIndex -State $State -Id 'Wsl'
        if ($wslIndex -ge 0) { $State.steps[$wslIndex].enabled = $false }
    }
    # Ein aktiver paralleler Lauf sperrt den Start, nicht die Konfiguration.
    $State.startBlocked = $startBlocked
    $State.startBlockedReason = $startBlockedReason
    Update-TuiDependency -State $State
}

function Invoke-TuiKey {
    <#
    .SYNOPSIS
        Verarbeitet einen Tastendruck im TUI-Zustand.

    .DESCRIPTION
        Aendert nur den uebergebenen Zustand und liefert eine Aktion zurueck:

          'weiter'    - Neuzeichnen
          'unbehandelt' - Taste ohne Wirkung (Anzeige bleibt unveraendert)
          'json'      - JSON-Vorschau anfordern
          'speichern' - F2: speichern, weiter anzeigen
          'start'     - Enter: speichern und Wartung starten
          'start-blocked' - Enter bei aktivem parallelem Lauf: nur Warnung
          'abbrechen' - Escape, c oder Strg+C: ohne Speichern beenden

    .EXAMPLE
        $action = Invoke-TuiKey -State $state -Key ([ConsoleKeyInfo]::new([char]9, 'Tab', $false, $false, $false))
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [System.ConsoleKeyInfo]$Key
    )

    $optionRows = @(Get-TuiOptionRow -State $State)

    # Strg+C kommt bei TreatControlCAsInput als Tasteneingabe an und soll
    # wie Escape abbrechen.
    if ($Key.Key -eq 'C' -and ($Key.Modifiers -band [ConsoleModifiers]::Control)) {
        return 'abbrechen'
    }

    switch ($Key.Key) {
        'J' {
            return 'json'
        }
        'UpArrow' {
            if ($State.pane -eq 0) {
                if ($State.cursor -gt 0) { $State.cursor-- } else { $State.cursor = $State.steps.Count - 1 }
            }
            else {
                $index = [Array]::IndexOf($optionRows, $State.cursor)
                if ($index -le 0) { $index = $optionRows.Count - 1 } else { $index-- }
                $State.cursor = $optionRows[$index]
            }
            return 'weiter'
        }
        'DownArrow' {
            if ($State.pane -eq 0) {
                if ($State.cursor -lt ($State.steps.Count - 1)) { $State.cursor++ } else { $State.cursor = 0 }
            }
            else {
                $index = [Array]::IndexOf($optionRows, $State.cursor)
                if ($index -lt 0 -or $index -ge ($optionRows.Count - 1)) { $index = 0 } else { $index++ }
                $State.cursor = $optionRows[$index]
            }
            return 'weiter'
        }
        'Tab' {
            if ($State.pane -eq 0) {
                $State.prevCursor = $State.cursor
                $State.pane = 1
                $State.cursor = Get-NearestOptionRow -Cursor $State.prevCursor -OptionRows $optionRows
            }
            else {
                $State.pane = 0
                $State.cursor = $State.prevCursor
            }
            return 'weiter'
        }
        'Spacebar' {
            if ($State.pane -eq 0) {
                # Ohne UAC nicht verfuegbare Schritte bleiben aus; die
                # gespeicherte Auswahl wird nicht veraendert.
                if (-not (Test-TuiStepAvailable -State $State -Index $State.cursor)) {
                    return 'weiter'
                }

                # WSL: ohne apt-Distribution gesperrt; fehlt das Passwort,
                # loest das Aktivieren die Abfrage im aufrufenden TUI aus.
                # Im reinen Konfigurationsmodus eines aktiven Laufs wird
                # nicht gefragt.
                $wslIndex = Find-TuiStepIndex -State $State -Id 'Wsl'
                if ($State.cursor -eq $wslIndex) {
                    if (-not [bool]$State.wslAvailable) {
                        return 'wsl-unavailable'
                    }
                    if ([bool]$State.wslPasswordRequired -and -not [bool]$State.steps[$wslIndex].enabled -and
                        -not [bool]$State.startBlocked) {
                        return 'wsl-prompt'
                    }
                }

                $sfc1 = Find-TuiStepIndex -State $State -Id 'Sfc1'
                if ($State.cursor -eq $sfc1 -and $State.steps[$sfc1].enabled) {
                    # SFC ScanNow abwaehlen: DISM bleibt unabhaengig waehlbar.
                    $State.steps[$sfc1].enabled = $false
                }
                else {
                    $State.steps[$State.cursor].enabled = -not $State.steps[$State.cursor].enabled
                }
                Update-TuiDependency -State $State
            }
            else {
                # Unteroptionen nur umschalten, wenn die Option bedienbar ist.
                $descriptor = Get-TuiOptionDescriptor -State $State -Index $State.cursor
                if ($null -ne $descriptor -and $descriptor.Usable) {
                    if ($descriptor.Flag -eq 'spybotScan') {
                        Set-TuiSpybotScan -State $State -Enabled (-not [bool]$State.spybotScan)
                    }
                    else {
                        $State[$descriptor.Flag] = -not $State[$descriptor.Flag]
                    }
                    # DISM aktivieren schaltet SFC automatisch mit ein. Ein
                    # spaeteres Abwaehlen von SFC laesst DISM aktiv.
                    if ($descriptor.Flag -eq 'dismRestoreHealth' -and [bool]$State.dismRestoreHealth) {
                        $sfcIndex = Find-TuiStepIndex -State $State -Id 'Sfc1'
                        if ($sfcIndex -ge 0) { $State.steps[$sfcIndex].enabled = $true }
                    }
                    Update-TuiDependency -State $State
                }
            }
            return 'weiter'
        }
        'LeftArrow' {
            if ($State.pane -eq 1) {
                $State.pane = 0
                $State.cursor = $State.prevCursor
            }
            elseif (-not $State.watchdogDisabled -and $State.steps[$State.cursor].timeout -gt 0) {
                $State.steps[$State.cursor].timeout--
            }
            return 'weiter'
        }
        'RightArrow' {
            if ($State.pane -eq 0 -and -not $State.watchdogDisabled) { $State.steps[$State.cursor].timeout++ }
            return 'weiter'
        }
        'Enter' {
            if ([bool]$State.startBlocked) { return 'start-blocked' }
            return 'start'
        }
        'F2' {
            return 'speichern'
        }
        'F5' {
            Reset-TuiState -State $State
            return 'weiter'
        }
        'C' {
            return 'abbrechen'
        }
        'Escape' {
            return 'abbrechen'
        }
        default {
            return 'unbehandelt'
        }
    }
}

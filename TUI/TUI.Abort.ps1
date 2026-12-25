<#
.SYNOPSIS
    Gestufte Abbruchlogik fuer den laufenden Wartungsdurchlauf.

.DESCRIPTION
    Wird von 'Scripts/WinMaintenance.ps1' dot-sourced. Die Datei enthaelt
    bewusst keine Konsolenzugriffe, damit die Zustandsuebergaenge in den
    Pester-Tests ohne Terminal geprueft werden koennen.

    Die Taste 'c' erhoeht die Abbruchstufe, solange der vorherige Tastendruck
    hoechstens RepeatWindowSeconds zurueckliegt. Danach beginnt die Zaehlung
    wieder bei Stufe 1. Strg+C setzt sofort Stufe 4. Escape nimmt einen
    Abbruch der Stufen 1 bis 3 zurueck, solange der laufende Schritt noch
    nicht beendet wurde; Stufe 4 laesst sich nicht zuruecknehmen.

    Stufen:
      0 - kein Abbruch; Escape nimmt eine Stufe 1 bis 3 zurueck, solange
          der laufende Schritt noch nicht beendet wurde
      1 - aktueller Schritt laeuft zu Ende, danach keine weiteren Schritte
      2 - wie 1; Teilabschnitte innerhalb des Schritts werden nicht separat
          abgebrochen (der Kindprozess kennt den Abbruchzustand nicht)
      3 - aktueller Schritt wird sanft beendet (30 s Karenz)
      4 - Prozessbaum wird sofort beendet

    Die Taste 'n' (Ueberspringen) ist eigenstaendig gestuft und beendet nur
    den aktuellen Schritt; danach laeuft die Wartung mit dem naechsten
    Schritt weiter. Ein 'n' beendet den Schritt sanft (Stufe 1, 30 s
    Karenz), zwei 'n' sofort (Stufe 2). Escape nimmt ein noch laufendes
    Ueberspringen zurueck.
#>

function New-TuiAbortState {
    <#
    .SYNOPSIS
        Erzeugt einen frischen Abbruchzustand.

    .EXAMPLE
        $abort = New-TuiAbortState
    #>
    # Reine Zustandserzeugung im Speicher, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param()

    return @{
        stage = 0
        lastKey = [DateTime]::MinValue
    }
}

function Update-TuiAbortState {
    <#
    .SYNOPSIS
        Verarbeitet eine Taste und liefert die neue Abbruchstufe.

    .DESCRIPTION
        Nur 'c', Escape und Strg+C sind Abbruchtasten. Jedes 'c' innerhalb des
        Wiederholungsfensters erhoeht die Stufe um eins, hoechstens bis 4.
        Strg+C setzt sofort Stufe 4. Escape setzt eine Stufe 1 bis 3 auf 0
        zurueck (Abbruch zurueckgenommen); Stufe 4 bleibt bestehen. Andere
        Tasten lassen den Zustand unveraendert.

    .EXAMPLE
        $stage = Update-TuiAbortState -State $abort -Key $key
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [System.ConsoleKeyInfo]$Key,

        [datetime]$Now = (Get-Date),

        [int]$RepeatWindowSeconds = 2
    )

    $isControlC = ($Key.Key -eq 'C' -and ($Key.Modifiers -band [ConsoleModifiers]::Control))
    if ($isControlC) {
        $State.stage = 4
        $State.lastKey = $Now
        return 4
    }

    # Escape nimmt einen Abbruch zurueck, solange er noch ohne Schaden
    # moeglich ist (Stufen 1 bis 3). Stufe 4 beendet den Prozessbaum bereits.
    if ($Key.Key -eq 'Escape') {
        if ([int]$State.stage -ge 1 -and [int]$State.stage -le 3) {
            $State.stage = 0
            $State.lastKey = $Now
        }
        return [int]$State.stage
    }

    if ($Key.Key -ne 'C') { return [int]$State.stage }

    if (($Now - $State.lastKey).TotalSeconds -gt $RepeatWindowSeconds) {
        $State.stage = 1
    }
    else {
        $State.stage = [Math]::Min(4, [int]$State.stage + 1)
    }
    $State.lastKey = $Now
    return [int]$State.stage
}

function Update-TuiControlState {
    <#
    .SYNOPSIS
        Verarbeitet die Steuertasten n und c gemeinsam fuer Abbruch und Ueberspringen.

    .DESCRIPTION
        Haelt Abbruch- und Ueberspringzustand gegenseitig exklusiv. Ein 'c'
        im Ueberspringmodus wechselt zum Abbruch und ein 'n' im Abbruchmodus
        zum Ueberspringen, solange der Wechsel noch moeglich ist:
        - Ueberspringen Stufe 2 beendet den Schritt bereits sofort; ein
          spaeteres 'c' wird nicht mehr angenommen.
        - Abbruch Stufe 4 beendet den Prozessbaum sofort und ist nicht
          zuruecknehmbar; ein spaeteres 'n' wird nicht mehr angenommen.
        Bei einem Wechsel beginnt der neue Modus frisch bei Stufe 1.
        Escape setzt einen Abbruch der Stufen 1 bis 3 und ein Ueberspringen
        der Stufen 1 bis 2 zurueck.

    .PARAMETER AbortState
        Abbruchzustand aus New-TuiAbortState.

    .PARAMETER SkipState
        Ueberspringzustand aus New-TuiSkipState.

    .PARAMETER Key
        Gelesene Taste.

    .PARAMETER Now
        Zeitpunkt des Tastendrucks; Standard ist der aktuelle Zeitpunkt.

    .PARAMETER RepeatWindowSeconds
        Zeitfenster fuer das Erhoehen der Stufe (Standard 2 Sekunden).

    .OUTPUTS
        PSCustomObject mit PreviousMode, Mode, Switched, Blocked, Changed,
        AbortStage und SkipStage.
    #>
    # Aendert nur die uebergebenen Speicherzustaende, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $AbortState,

        [Parameter(Mandatory = $true)]
        $SkipState,

        [Parameter(Mandatory = $true)]
        [System.ConsoleKeyInfo]$Key,

        [datetime]$Now = (Get-Date),

        [int]$RepeatWindowSeconds = 2
    )

    $previousMode = 'None'
    if ([int]$AbortState.stage -gt 0) { $previousMode = 'Abort' }
    elseif ([int]$SkipState.stage -gt 0) { $previousMode = 'Skip' }
    $previousAbortStage = [int]$AbortState.stage
    $previousSkipStage = [int]$SkipState.stage
    $switched = $false
    $blocked = ''

    if ($Key.Key -eq 'Escape') {
        $null = Update-TuiSkipState -State $SkipState -Key $Key -Now $Now -RepeatWindowSeconds $RepeatWindowSeconds
        $null = Update-TuiAbortState -State $AbortState -Key $Key -Now $Now -RepeatWindowSeconds $RepeatWindowSeconds
    }
    elseif ($Key.Key -eq 'N') {
        if ([int]$AbortState.stage -ge 4) {
            $blocked = 'AbortStage4'
        }
        else {
            if ([int]$AbortState.stage -ge 1) {
                $AbortState.stage = 0
                $AbortState.lastKey = [DateTime]::MinValue
                $SkipState.stage = 0
                $SkipState.lastKey = [DateTime]::MinValue
                $switched = $true
            }
            $null = Update-TuiSkipState -State $SkipState -Key $Key -Now $Now -RepeatWindowSeconds $RepeatWindowSeconds
        }
    }
    elseif ($Key.Key -eq 'C') {
        if ([int]$SkipState.stage -ge 2) {
            $blocked = 'SkipStage2'
        }
        else {
            if ([int]$SkipState.stage -ge 1) {
                $SkipState.stage = 0
                $SkipState.lastKey = [DateTime]::MinValue
                $AbortState.stage = 0
                $AbortState.lastKey = [DateTime]::MinValue
                $switched = $true
            }
            $null = Update-TuiAbortState -State $AbortState -Key $Key -Now $Now -RepeatWindowSeconds $RepeatWindowSeconds
        }
    }

    $mode = 'None'
    if ([int]$AbortState.stage -gt 0) { $mode = 'Abort' }
    elseif ([int]$SkipState.stage -gt 0) { $mode = 'Skip' }
    $changed = ($previousAbortStage -ne [int]$AbortState.stage) -or ($previousSkipStage -ne [int]$SkipState.stage)

    return [pscustomobject]@{
        PreviousMode = $previousMode
        Mode = $mode
        Switched = $switched
        Blocked = $blocked
        Changed = $changed
        AbortStage = [int]$AbortState.stage
        SkipStage = [int]$SkipState.stage
    }
}

function Sync-TuiAbortState {
    <#
    .SYNOPSIS
        Uebernimmt eine Abbruchstufe aus der Signaldatei in den Zustand.

    .DESCRIPTION
        Ein de-elevierter Kindprozess kann die Taste 'c' selbst verarbeiten
        und die Signaldatei erhoehen. Der Elternprozess zieht die Stufe vor
        jeder eigenen Tastenauswertung nach.

        Uebernommen wird nur eine hoehere Stufe; ein Abbruch wird dadurch nie
        versehentlich zurueckgenommen. Die uebernommene Stufe gilt als
        frischer Tastendruck, damit ein folgendes 'c' die naechste Stufe
        erreicht. Der Rueckgabewert ist die uebernommene Stufe oder 0, wenn
        sich nichts geaendert hat.

    .PARAMETER State
        Abbruchzustand aus New-TuiAbortState.

    .PARAMETER Stage
        Stufe aus der Signaldatei (0 bis 4).

    .PARAMETER Now
        Zeitpunkt des Tastendrucks; Standard ist der aktuelle Zeitpunkt.

    .EXAMPLE
        $stage = Sync-TuiAbortState -State $abort -Stage 1

    .OUTPUTS
        System.Int32
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [int]$Stage,

        [datetime]$Now = (Get-Date)
    )

    $Stage = [Math]::Max(0, [Math]::Min(4, $Stage))
    if ($Stage -gt [int]$State.stage) {
        $State.stage = $Stage
        $State.lastKey = $Now
        return $Stage
    }

    return 0
}

function Update-TuiPowerActionState {
    <#
    .SYNOPSIS
        Schaltet die Aktion nach Wartungsende mit s (Shutdown) oder r (Neustart) um.

    .DESCRIPTION
        Ein 's' aktiviert den Shutdown, ein 'r' den Neustart. Ein erneutes
        Druecken derselben Taste nimmt die Aktion wieder zurueck. Beide Aktionen
        schliessen sich aus: Wird eine eingeschaltet, wird die andere
        deaktiviert. Andere Tasten lassen den Zustand unveraendert.

    .PARAMETER Action
        Aktuelle Aktion: None, Shutdown oder Reboot.

    .OUTPUTS
        System.String - die neue Aktion (None, Shutdown oder Reboot).

    .EXAMPLE
        $action = Update-TuiPowerActionState -Action 'None' -Key $key
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [ValidateSet('None', 'Shutdown', 'Reboot')]
        [string]$Action = 'None',

        [Parameter(Mandatory = $true)]
        [System.ConsoleKeyInfo]$Key
    )

    switch ($Key.Key) {
        'S' {
            if ($Action -eq 'Shutdown') { return 'None' }
            return 'Shutdown'
        }
        'R' {
            if ($Action -eq 'Reboot') { return 'None' }
            return 'Reboot'
        }
        default { return $Action }
    }
}

function Update-TuiWatchdogState {
    <#
    .SYNOPSIS
        Schaltet den Watchdog mit der Taste 't' um.

    .DESCRIPTION
        Ein 't' deaktiviert den Watchdog und ein weiteres 't' aktiviert ihn
        wieder. Andere Tasten lassen den Zustand unveraendert. Die Funktion
        aendert nur den uebergebenen Wert, nicht die Signaldatei.

    .PARAMETER Disabled
        Aktueller Zustand: $true, wenn der Watchdog deaktiviert ist.

    .OUTPUTS
        System.Boolean - der neue Zustand.

    .EXAMPLE
        $disabled = Update-TuiWatchdogState -Disabled $false -Key $key
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [bool]$Disabled = $false,

        [Parameter(Mandatory = $true)]
        [System.ConsoleKeyInfo]$Key
    )

    if ($Key.Key -eq 'T') { return (-not $Disabled) }
    return $Disabled
}

function Get-TuiAbortMessage {
    <#
    .SYNOPSIS
        Liefert die Klartextmeldung zu einer Abbruchstufe.

    .EXAMPLE
        Get-TuiAbortMessage -Stage 2
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [int]$Stage = 0
    )

    switch ($Stage) {
        1 { return "Abbruch Stufe 1 (1 x 'c'): aktueller Schritt laeuft zu Ende, danach keine weiteren Schritte." }
        2 { return "Abbruch Stufe 2 (2 x 'c'): aktueller Schritt laeuft zu Ende, restliche Teilabschnitte werden uebersprungen, keine weiteren Schritte." }
        3 { return "Abbruch Stufe 3 (3 x 'c'): aktueller Schritt wird sanft beendet (30 s Karenz)." }
        4 { return "Abbruch Stufe 4 (4 x 'c' oder Strg+C): Prozessbaum wird sofort beendet." }
        default { return '' }
    }
}

function Test-TuiAbortStopAfterStep {
    <#
    .SYNOPSIS
        Prueft, ob nach dem aktuellen Schritt keine weiteren folgen sollen.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    return ([int]$State.stage -ge 1)
}

function Test-TuiAbortSoftStop {
    <#
    .SYNOPSIS
        Prueft, ob der laufende Schritt sanft beendet werden soll.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    return ([int]$State.stage -eq 3)
}

function Test-TuiAbortHardStop {
    <#
    .SYNOPSIS
        Prueft, ob der Prozessbaum sofort beendet werden soll.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    return ([int]$State.stage -ge 4)
}

function New-TuiSkipState {
    <#
    .SYNOPSIS
        Erzeugt einen frischen Zustand fuer die Taste 'n' (Ueberspringen).

    .EXAMPLE
        $skip = New-TuiSkipState
    #>
    # Reine Zustandserzeugung im Speicher, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param()

    return @{
        stage = 0
        lastKey = [DateTime]::MinValue
    }
}

function Update-TuiSkipState {
    <#
    .SYNOPSIS
        Verarbeitet die Taste 'n' und liefert die neue Ueberspringstufe.

    .DESCRIPTION
        Jedes 'n' innerhalb des Wiederholungsfensters erhoeht die Stufe um
        eins, hoechstens bis 2. Escape setzt eine Stufe 1 oder 2 auf 0
        zurueck. Andere Tasten lassen den Zustand unveraendert.

    .EXAMPLE
        $stage = Update-TuiSkipState -State $skip -Key $key
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [System.ConsoleKeyInfo]$Key,

        [datetime]$Now = (Get-Date),

        [int]$RepeatWindowSeconds = 2
    )

    if ($Key.Key -eq 'Escape') {
        if ([int]$State.stage -ge 1) {
            $State.stage = 0
            $State.lastKey = $Now
        }
        return [int]$State.stage
    }

    if ($Key.Key -ne 'N') { return [int]$State.stage }

    if (($Now - $State.lastKey).TotalSeconds -gt $RepeatWindowSeconds) {
        $State.stage = 1
    }
    else {
        $State.stage = [Math]::Min(2, [int]$State.stage + 1)
    }
    $State.lastKey = $Now
    return [int]$State.stage
}

function Get-TuiSkipMessage {
    <#
    .SYNOPSIS
        Liefert die Klartextmeldung zu einer Ueberspringstufe.

    .EXAMPLE
        Get-TuiSkipMessage -Stage 1
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [int]$Stage = 0
    )

    switch ($Stage) {
        1 { return "Ueberspringen Stufe 1 (1 x 'n'): aktueller Schritt wird sanft beendet (30 s Karenz), die restlichen Unterpunkte entfallen; danach laeuft der naechste Schritt." }
        2 { return "Ueberspringen Stufe 2 (2 x 'n'): aktueller Schritt wird sofort beendet, die restlichen Unterpunkte entfallen; danach laeuft der naechste Schritt." }
        default { return '' }
    }
}

function Test-TuiSkipRequested {
    <#
    .SYNOPSIS
        Prueft, ob der aktuelle Schritt uebersprungen werden soll.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    return ([int]$State.stage -ge 1)
}

function Test-TuiSkipSoftStop {
    <#
    .SYNOPSIS
        Prueft, ob der laufende Schritt sanft beendet werden soll.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    return ([int]$State.stage -eq 1)
}

function Test-TuiSkipHardStop {
    <#
    .SYNOPSIS
        Prueft, ob der laufende Schritt sofort beendet werden soll.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    return ([int]$State.stage -ge 2)
}

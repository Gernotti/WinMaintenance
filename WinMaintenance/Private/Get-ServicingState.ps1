function Get-ServicingState {
    <#
    .SYNOPSIS
        Prueft, ob der Windows-Servicing-Stack gerade arbeitet.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ein ausstehender Neustart allein
        blockiert SFC und DISM nicht: Der Marker sagt nur, dass ein Paket
        gestaged ist. SFC und DISM warten aber auf dieselbe CBS-Sperre wie
        eine laufende Servicing-Transaktion. Diese Funktion sammelt die
        Signale, die auf eine solche Transaktion hindeuten:

        - laufende Prozesse TiWorker.exe, TrustedInstaller.exe, DismHost.exe
        - CBS-Pakete, die auf die Installation warten (PackagesPending)
        - CBS-Sitzungen, die noch nicht abgeschlossen sind (Complete != 1)
        - ein von CBS gemeldeter Haenger (HangDetect = 1)
        - ein haengender Windows-Update-Dienst (wuauserv = StopPending)
        - eine laufende Windows-Update-Orchestrierung (MoUsoCoreWorker)

        Reine Neustart-Marker (CBS\RebootPending, WindowsUpdate\RebootRequired)
        und PendingFileRenameOperations zaehlen bewusst nicht: Sie blockieren
        SFC/DISM nicht, solange keine Transaktion laeuft. Der saubere Lauf vom
        10.12.2026 belegt das: CBS war gesetzt, der Stack aber idle.

        Die Funktion veraendert keinen Systemzustand. Sie ist bewusst
        konservativ: Ein laufender Servicing-Prozess gilt als aktiv, auch wenn
        er gerade nur auf Ein-/Ausgabe wartet. Ein solcher Fehlalarm kostet
        einen Lauf ohne SFC/DISM; ein uebersehener Servicing-Lauf kostet
        dagegen den Watchdog-Abbruch.

    .EXAMPLE
        $state = Get-ServicingState
        if ($state.Active) { $state.Reasons }

    .OUTPUTS
        PSCustomObject mit Active (Boolean), Reasons (String[]) und Details
        (String[] mit den konkreten Fundstellen fuer das Log).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $reasons = New-Object System.Collections.Generic.List[string]
    $details = New-Object System.Collections.Generic.List[string]

    foreach ($processName in @('TiWorker', 'TrustedInstaller', 'DismHost')) {
        $processes = @(Get-Process -Name $processName -ErrorAction SilentlyContinue)
        foreach ($process in $processes) {
            $started = ''
            try {
                if ($null -ne $process.StartTime) {
                    $started = ' (seit ' + $process.StartTime.ToString('yyyy-MM-dd HH:mm:ss') + ')'
                }
            }
            catch {
                $started = ''
            }
            $reasons.Add("$processName.exe laeuft$started") | Out-Null
            $details.Add("Prozess $processName.exe (PID $($process.Id))$started") | Out-Null
        }
    }

    $packagesPendingPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\PackagesPending'
    if (Test-Path -LiteralPath $packagesPendingPath) {
        $reasons.Add('CBS-Pakete warten auf Installation (PackagesPending)') | Out-Null
        $details.Add('Component Based Servicing\PackagesPending ist vorhanden.') | Out-Null
    }

    $sessionsPendingPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\SessionsPending'
    try {
        $openSessions = @(Get-ChildItem -LiteralPath $sessionsPendingPath -ErrorAction Stop |
                Where-Object {
                    $session = Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue
                    if ($null -eq $session) { return $true }
                    $complete = 0
                    if ($null -ne $session.PSObject.Properties['Complete']) {
                        $complete = [int]$session.Complete
                    }
                    return ($complete -ne 1)
                })
        if ($openSessions.Count -gt 0) {
            $reasons.Add("CBS-Sitzung nicht abgeschlossen ($($openSessions.Count))") | Out-Null
            foreach ($session in $openSessions) {
                $details.Add("Offene CBS-Sitzung: $($session.PSChildName)") | Out-Null
            }
        }
    }
    catch {
        Write-Verbose "CBS-Sitzungen nicht lesbar: $($_.Exception.Message)"
    }

    try {
        $cbs = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing' -ErrorAction Stop
        $hangDetect = 0
        if ($null -ne $cbs.PSObject.Properties['HangDetect']) {
            $hangDetect = [int]$cbs.HangDetect
        }
        if ($hangDetect -eq 1) {
            $reasons.Add('CBS hat einen Haenger erkannt (HangDetect)') | Out-Null
            $details.Add('Component Based Servicing\HangDetect = 1') | Out-Null
        }
    }
    catch {
        Write-Verbose "CBS-Status nicht lesbar: $($_.Exception.Message)"
    }

    try {
        $wuauserv = Get-Service -Name 'wuauserv' -ErrorAction Stop
        if ($null -ne $wuauserv -and $wuauserv.Status -eq 'StopPending') {
            $reasons.Add('Windows-Update-Dienst haengt beim Beenden (wuauserv = StopPending)') | Out-Null
            $details.Add('Dienst wuauserv: Status StopPending') | Out-Null
        }
    }
    catch {
        Write-Verbose "Windows-Update-Dienst nicht lesbar: $($_.Exception.Message)"
    }

    foreach ($processName in @('MoUsoCoreWorker', 'usocoreworker')) {
        $processes = @(Get-Process -Name $processName -ErrorAction SilentlyContinue)
        if ($processes.Count -gt 0) {
            $reasons.Add("Windows-Update-Orchestrierung laeuft ($processName.exe)") | Out-Null
            $details.Add("Prozess $processName.exe (PID $($processes[0].Id))") | Out-Null
        }
    }

    return [pscustomobject]@{
        Active = ($reasons.Count -gt 0)
        Reasons = @($reasons)
        Details = @($details)
    }
}

function Wait-GameLauncherIdle {
    <#
    .SYNOPSIS
        Wartet, bis ein gestarteter Spiel-Launcher keine Aktivitaet mehr zeigt.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Beobachtet die genannten Prozesse
        ueber ihre kumulierten E/A-Zaehler (aus 'Win32_Process' per CIM; die
        .NET-Klasse System.Diagnostics.Process stellt sie nicht bereit) und
        optional eine Protokolldatei. Solange sich die Zaehler oder die
        Dateigroesse aendern, gilt der Launcher als beschaeftigt. Erst nach der
        Mindestlaufzeit und einer ruhigen Phase wird abgebrochen.

        Fehlt der Prozess nach dem Start (z. B. weil der Launcher sofort
        weiterreicht), endet die Wartezeit frueh, sofern die Mindestlaufzeit
        erreicht ist. Nach dem Zeitlimit wird mit TimedOut = $true
        zurueckgekehrt; der Aufrufer entscheidet, wie das zu bewerten ist.

    .PARAMETER ProcessName
        Prozessnamen, die beobachtet werden.

    .PARAMETER TimeoutMinutes
        Hoechste Wartezeit in Minuten.

    .PARAMETER MinimumSeconds
        Mindestlaufzeit, bevor die ruhige Phase gelten darf.

    .PARAMETER IdleSeconds
        Dauer ohne Aenderung, ab der der Launcher als fertig gilt.

    .PARAMETER LogPath
        Optionale Protokolldateien, deren Wachstum als Aktivitaet zaehlt.

    .PARAMETER IoNoiseThresholdBytes
        Aenderungen der kumulierten E/A-Zaehler bis zu diesem Wert je
        Abtastintervall gelten als Hintergrundrauschen und halten die ruhige
        Phase nicht auf. Standard 0: jede Aenderung zaehlt als Aktivitaet.
        Fuer den neuen Epic Games Launcher (EGLv2), der als Tray-Anwendung
        regelmaessig wenige Bytes liest und schreibt, z. B. 65536.

    .PARAMETER HideWindows
        Blendet die Fenster der beobachteten Prozesse waehrend der Wartezeit
        aus (siehe Hide-GameLauncherWindow). Ein Launcher, der trotz stillem
        Start kurz ein Fenster zeigt, bleibt damit unsichtbar.

    .EXAMPLE
        Wait-GameLauncherIdle -ProcessName 'UbisoftConnect' -TimeoutMinutes 5

    .OUTPUTS
        PSCustomObject mit ElapsedSeconds, TimedOut und SawProcess.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$ProcessName,

        [int]$TimeoutMinutes = 5,

        [int]$MinimumSeconds = 60,

        [int]$IdleSeconds = 20,

        [string[]]$LogPath,

        [int64]$IoNoiseThresholdBytes = 0,

        [switch]$HideWindows
    )

    $start = Get-Date
    $deadline = $start.AddMinutes([Math]::Max(1, $TimeoutMinutes))
    $lastActivity = $start
    $lastTotal = -1
    $sawProcess = $false
    $missingChecks = 0
    $timedOut = $false
    $lastLogLength = @{}

    if ($HideWindows) {
        Hide-GameLauncherWindow -ProcessName $ProcessName | Out-Null
    }

    while ((Get-Date) -lt $deadline) {
        # In Sekundenschritten warten: bei -HideWindows verschwindet ein
        # neu geoeffnetes Fenster sofort wieder, statt bis zum naechsten
        # Abtastpunkt sichtbar zu bleiben.
        for ($second = 0; $second -lt 10; $second++) {
            if ($HideWindows) {
                Hide-GameLauncherWindow -ProcessName $ProcessName | Out-Null
            }
            Start-Sleep -Seconds 1
        }

        $processes = @(Get-Process -Name $ProcessName -ErrorAction SilentlyContinue)
        if ($processes.Count -gt 0) {
            $sawProcess = $true
            $missingChecks = 0
        }
        else {
            $missingChecks++
        }

        $total = Get-ProcessIoTransferTotal -ProcessId @($processes | ForEach-Object { [int]$_.Id })

        if ($lastTotal -lt 0) {
            $lastTotal = $total
            $lastActivity = Get-Date
        }
        elseif ($total -ne $lastTotal) {
            $delta = [Math]::Abs([double]($total - $lastTotal))
            $lastTotal = $total
            if ($delta -gt $IoNoiseThresholdBytes) {
                $lastActivity = Get-Date
            }
        }

        if ($null -ne $LogPath) {
            foreach ($path in $LogPath) {
                if ([string]::IsNullOrWhiteSpace($path)) { continue }
                $item = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
                if ($null -eq $item) { continue }
                $length = [double]$item.Length
                if ($lastLogLength.ContainsKey($path)) {
                    if ($lastLogLength[$path] -ne $length) {
                        $lastActivity = Get-Date
                    }
                }
                $lastLogLength[$path] = $length
            }
        }

        $now = Get-Date
        $elapsed = ($now - $start).TotalSeconds
        if ($elapsed -ge $MinimumSeconds -and ($now - $lastActivity).TotalSeconds -ge $IdleSeconds) {
            break
        }

        # Frueher endete die Wartezeit schon nach 30 s, wenn kein Prozess
        # sichtbar war. Bei einem Kaltstart braucht der Launcher laenger;
        # deshalb gilt die Mindestlaufzeit auch fuer diesen Fall.
        if (-not $sawProcess -and $missingChecks -ge 3 -and $elapsed -ge $MinimumSeconds) {
            break
        }
    }

    $timedOut = ((Get-Date) -ge $deadline)
    [pscustomobject]@{
        ElapsedSeconds = [Math]::Round(((Get-Date) - $start).TotalSeconds, 1)
        TimedOut = $timedOut
        SawProcess = $sawProcess
    }
}

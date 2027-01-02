function Get-ServicingState {
    <#
    .SYNOPSIS
        Prueft, ob der Windows-Servicing-Stack gerade eine Transaktion ausfuehrt.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ein ausstehender Neustart allein
        blockiert SFC und DISM nicht: Der Marker sagt nur, dass ein Paket
        gestaged ist. SFC und DISM warten aber auf dieselbe CBS-Sperre wie
        eine laufende Servicing-Transaktion.

        Seit 0.49.0 prueft die Funktion nicht mehr allein die Praesenz von
        Prozessen, sondern verlangt fuer eine Sperre einen Aktivitaetsbeleg:

        - CBS-Pakete, die auf die Installation warten (PackagesPending)
        - CBS-Sitzungen, die noch nicht abgeschlossen sind (Complete != 1)
        - ein von CBS gemeldeter Haenger (HangDetect = 1)
        - ein haengender Windows-Update-Dienst (wuauserv = StopPending)
        - DismHost.exe nur, wenn dism.log innerhalb des Aktivitaetsfensters
          geschrieben wurde
        - TiWorker.exe/TrustedInstaller.exe nur, wenn CBS.log innerhalb des
          Aktivitaetsfensters geschrieben wurde

        Ein laufender DismHost ohne frische DISM-Logzeile (beispielsweise ein
        von einem Fremdprogramm gestarteter, haengender Host) ist eine
        Warnung und sperrt SFC/DISM nicht. Eine laufende
        Update-Orchestrierung (MoUsoCoreWorker.exe) ist ebenfalls nur eine
        Warnung: Ein Scan haelt die CBS-Sperre nicht.

        Reine Neustart-Marker (CBS\RebootPending, WindowsUpdate\RebootRequired)
        und PendingFileRenameOperations zaehlen bewusst nicht. Der saubere Lauf
        vom 10.12.2026 belegt das: CBS war gesetzt, der Stack aber idle.

        Vor der CIM-Abfrage prueft ein schneller Get-Process-Vorfilter, ob
        ueberhaupt einer der Servicing-Prozesse laeuft; ohne Treffer entfaellt
        die teure Win32_Process-Abfrage. Kann eine Protokolldatei nicht gelesen
        werden, gilt der zugehoerige Prozess als Sperre (konservativ); das ist
        im Grund ausdruecklich vermerkt. Die Funktion veraendert keinen
        Systemzustand.

    .PARAMETER ActivityWindowMinutes
        Zeitfenster in Minuten, in dem eine Logzeile als frisch gilt
        (Standard 15).

    .EXAMPLE
        $state = Get-ServicingState
        if ($state.Active) { $state.Reasons }

    .EXAMPLE
        $state = Get-ServicingState -ActivityWindowMinutes 30

    .OUTPUTS
        PSCustomObject mit Active (Boolean), Reasons (String[]), Details
        (String[]), Warnings (String[]), Processes (PSCustomObject[]),
        ActivityWindowMinutes sowie DismLogLastWrite und CbsLogLastWrite.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateRange(1, 1440)]
        [int]$ActivityWindowMinutes = 15
    )

    $reasons = New-Object System.Collections.Generic.List[string]
    $details = New-Object System.Collections.Generic.List[string]
    $warnings = New-Object System.Collections.Generic.List[string]
    $processes = New-Object System.Collections.Generic.List[object]

    $now = Get-Date
    $windowStart = $now.AddMinutes(-1 * $ActivityWindowMinutes)

    $logTimes = @{}
    foreach ($logEntry in @(
            @{ Name = 'DISM'; Path = (Join-Path $env:SystemRoot 'Logs\DISM\dism.log') },
            @{ Name = 'CBS'; Path = (Join-Path $env:SystemRoot 'Logs\CBS\CBS.log') })) {
        $logTime = $null
        if (-not [string]::IsNullOrWhiteSpace($logEntry.Path)) {
            try {
                if (Test-Path -LiteralPath $logEntry.Path) {
                    $logTime = (Get-Item -LiteralPath $logEntry.Path -ErrorAction Stop).LastWriteTime
                }
            }
            catch {
                Write-Verbose "$($logEntry.Name)-Protokoll nicht lesbar: $($_.Exception.Message)"
            }
        }
        $logTimes[$logEntry.Name] = $logTime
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

    $knownNames = @('TiWorker', 'TrustedInstaller', 'DismHost', 'MoUsoCoreWorker', 'usocoreworker')
    $cimFilter = (@($knownNames | ForEach-Object { "Name='$_.exe'" }) -join ' OR ')
    $running = @()
    # Schneller Vorfilter: Meist laeuft keiner der Servicing-Prozesse. Dann
    # entfaellt die teure WMI/CIM-Abfrage; erst bei einem Treffer werden die
    # zusaetzlichen Felder (Eltern-PID, Erstellungszeit) ueber CIM gelesen.
    $needCimQuery = $true
    try {
        $candidates = @(Get-Process -Name $knownNames -ErrorAction SilentlyContinue)
        if ($candidates.Count -eq 0) {
            $needCimQuery = $false
        }
    }
    catch {
        $needCimQuery = $true
    }
    if ($needCimQuery) {
        try {
            $running = @(Get-CimInstance -ClassName Win32_Process -Filter $cimFilter -ErrorAction Stop)
        }
        catch {
            $warnings.Add("Prozessabfrage nicht moeglich: $($_.Exception.Message)") | Out-Null
        }
    }

    foreach ($process in $running) {
        $name = [IO.Path]::GetFileNameWithoutExtension([string]$process.Name)
        if ($knownNames -notcontains $name) { continue }

        $started = $null
        try {
            if ($null -ne $process.CreationDate) {
                $started = [datetime]$process.CreationDate
            }
        }
        catch {
            $started = $null
        }
        $ageMinutes = $null
        if ($null -ne $started) {
            $ageMinutes = [int]($now - $started).TotalMinutes
        }
        $startedText = if ($null -ne $started) { $started.ToString('yyyy-MM-dd HH:mm:ss') } else { 'unbekannt' }
        $ageText = if ($null -ne $ageMinutes) { "$ageMinutes min" } else { 'unbekannt' }

        $blocking = $false
        $evidence = ''
        $logTime = $null
        switch ($name) {
            'DismHost' {
                $logTime = $logTimes['DISM']
                if ($null -eq $logTime) {
                    $blocking = $true
                    $evidence = 'dism.log nicht lesbar; Aktivitaet nicht pruefbar'
                }
                elseif ($logTime -ge $windowStart) {
                    $blocking = $true
                    $evidence = "dism.log zuletzt $($logTime.ToString('yyyy-MM-dd HH:mm:ss')) (innerhalb $ActivityWindowMinutes min)"
                }
                else {
                    $evidence = "dism.log zuletzt $($logTime.ToString('yyyy-MM-dd HH:mm:ss')) (ausserhalb $ActivityWindowMinutes min)"
                }
            }
            'TiWorker' {
                $logTime = $logTimes['CBS']
                if ($null -eq $logTime) {
                    $blocking = $true
                    $evidence = 'CBS.log nicht lesbar; Aktivitaet nicht pruefbar'
                }
                elseif ($logTime -ge $windowStart) {
                    $blocking = $true
                    $evidence = "CBS.log zuletzt $($logTime.ToString('yyyy-MM-dd HH:mm:ss')) (innerhalb $ActivityWindowMinutes min)"
                }
                else {
                    $evidence = "CBS.log zuletzt $($logTime.ToString('yyyy-MM-dd HH:mm:ss')) (ausserhalb $ActivityWindowMinutes min)"
                }
            }
            'TrustedInstaller' {
                $logTime = $logTimes['CBS']
                if ($null -eq $logTime) {
                    $blocking = $true
                    $evidence = 'CBS.log nicht lesbar; Aktivitaet nicht pruefbar'
                }
                elseif ($logTime -ge $windowStart) {
                    $blocking = $true
                    $evidence = "CBS.log zuletzt $($logTime.ToString('yyyy-MM-dd HH:mm:ss')) (innerhalb $ActivityWindowMinutes min)"
                }
                else {
                    $evidence = "CBS.log zuletzt $($logTime.ToString('yyyy-MM-dd HH:mm:ss')) (ausserhalb $ActivityWindowMinutes min)"
                }
            }
            default {
                $blocking = $false
                $evidence = 'Update-Orchestrierung; ein Scan haelt die CBS-Sperre nicht'
            }
        }

        $processes.Add([pscustomobject]@{
                Name = $name
                Id = [int]$process.ProcessId
                ParentId = [int]$process.ParentProcessId
                Started = $started
                AgeMinutes = $ageMinutes
                Blocking = $blocking
                Evidence = $evidence
            }) | Out-Null

        $processText = "$name.exe laeuft (PID $($process.ProcessId), Eltern-PID $($process.ParentProcessId), gestartet $startedText, Alter $ageText): $evidence"
        if ($blocking) {
            $reasons.Add($processText) | Out-Null
            $details.Add("Prozess $name.exe (PID $($process.ProcessId)): $evidence") | Out-Null
        }
        else {
            $warnings.Add($processText) | Out-Null
            $details.Add("Hinweis zu $name.exe (PID $($process.ProcessId)): $evidence") | Out-Null
        }
    }

    foreach ($warningText in $warnings) {
        Write-Verbose "Servicing-Hinweis: $warningText"
    }

    return [pscustomobject]@{
        Active = ($reasons.Count -gt 0)
        Reasons = $reasons.ToArray()
        Details = $details.ToArray()
        Warnings = $warnings.ToArray()
        Processes = $processes.ToArray()
        ActivityWindowMinutes = $ActivityWindowMinutes
        DismLogLastWrite = $logTimes['DISM']
        CbsLogLastWrite = $logTimes['CBS']
    }
}

function Get-MaintenanceProcessSnapshot {
    <#
    .SYNOPSIS
        Erzeugt eine Textaufnahme aller laufenden Prozesse fuer die Diagnose.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liefert je Prozess Name, PID,
        Eltern-PID, Startzeit, Arbeitsspeicher, CPU-Zeit, Threadanzahl und -
        soweit lesbar - die Kommandozeile. Prozesse, die zum uebergebenen Schritt-Prozess gehoeren
        (er selbst und alle Nachfahren), werden mit '[Schritt]' markiert.

        Die Aufnahme dient dem Vergleich vor und nach einem Abbruch. Lauf
        28.11.2026: Beim Watchdog-Abbruch der Datentraegerbereinigung wurde die
        Prozessliste erst nach dem Beenden des Prozessbaums gesichert; der
        haengende cleanmgr-Prozess samt Kindern war darin nicht mehr enthalten.
        Deshalb entsteht die Aufnahme kuenftig zusaetzlich vor Karenz und Kill.

        Faellt die CIM-Abfrage aus, bleibt eine Aufnahme ueber Get-Process ohne
        Eltern-PID und Kommandozeile. Die Funktion wirft nicht.

    .PARAMETER Phase
        Beschriftung des Aufnahmezeitpunkts, z. B.
        'Watchdog-Zeitlimit erreicht' oder 'nach dem Beenden'.

    .PARAMETER RootProcessId
        PID des Schritt-Prozesses; dessen Nachfahren werden markiert.

    .EXAMPLE
        Get-MaintenanceProcessSnapshot -Phase 'vor dem Beenden' -RootProcessId 4711

    .OUTPUTS
        System.String mit der Aufnahme; Zeilen mit '#' sind Kopfdaten.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$Phase = 'Aufnahme',

        [int]$RootProcessId = 0
    )

    $newLine = [Environment]::NewLine
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# Prozessaufnahme: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
    $lines.Add('# Phase: ' + $Phase)
    if ($RootProcessId -gt 0) {
        $lines.Add('# Schritt-Prozess (PID): ' + $RootProcessId)
    }

    $processes = @()
    try {
        # Kurzes Zeitlimit: Die Diagnose darf einen belasteten Lauf nicht
        # blockieren. Bei Zeitueberschreitung greift die Ersatzaufnahme.
        $processes = @(Get-CimInstance -ClassName Win32_Process -OperationTimeoutSec 3 -ErrorAction Stop)
    }
    catch {
        $lines.Add('# CIM-Abfrage fehlgeschlagen: ' + $_.Exception.Message)
        $lines.Add('# Ersatzaufnahme ueber Get-Process (ohne Eltern-PID und Kommandozeile).')
        try {
            foreach ($process in @(Get-Process | Sort-Object ProcessName, Id)) {
                $started = 'unbekannt'
                try {
                    if ($null -ne $process.StartTime) { $started = $process.StartTime.ToString('yyyy-MM-dd HH:mm:ss') }
                }
                catch {
                    $started = 'unbekannt'
                }
                $workingSet = [math]::Round([double]$process.WorkingSet64 / 1MB, 1)
                $cpuSeconds = 0.0
                try {
                    if ($null -ne $process.CPU) { $cpuSeconds = [math]::Round([double]$process.CPU, 1) }
                }
                catch {
                    $cpuSeconds = 0.0
                }
                $threadCount = 0
                try {
                    if ($null -ne $process.Threads) { $threadCount = [int]$process.Threads.Count }
                }
                catch {
                    $threadCount = 0
                }
                $lines.Add(('{0} (PID {1}, Start {2}, WS {3} MB, CPU {4} s, Threads {5})' -f $process.ProcessName, $process.Id, $started, $workingSet, $cpuSeconds, $threadCount))
            }
        }
        catch {
            $lines.Add('# Auch Get-Process fehlgeschlagen: ' + $_.Exception.Message)
        }
        return ($lines -join $newLine)
    }

    # Nachfahren des Schritt-Prozesses ermitteln (Breitensuche ueber PPID).
    $stepProcesses = @{}
    if ($RootProcessId -gt 0) {
        $stepProcesses[$RootProcessId] = $true
        $changed = $true
        while ($changed) {
            $changed = $false
            foreach ($process in $processes) {
                $processId = [int]$process.ProcessId
                $parentId = [int]$process.ParentProcessId
                if (-not $stepProcesses.ContainsKey($processId) -and $stepProcesses.ContainsKey($parentId)) {
                    $stepProcesses[$processId] = $true
                    $changed = $true
                }
            }
        }
    }

    $lines.Add(('# Prozesse: {0}' -f $processes.Count))
    foreach ($process in @($processes | Sort-Object Name, ProcessId)) {
        $started = ''
        try {
            if ($null -ne $process.CreationDate) {
                $started = ([datetime]$process.CreationDate).ToString('yyyy-MM-dd HH:mm:ss')
            }
        }
        catch {
            $started = 'unbekannt'
        }

        $workingSet = 0
        if ($null -ne $process.WorkingSetSize) {
            $workingSet = [math]::Round([double]$process.WorkingSetSize / 1MB, 1)
        }

        # CPU-Gesamtzeit (User + Kernel, 100-ns-Einheiten) und Threadanzahl
        # helfen bei der Einordnung, ob ein haengender Prozess noch arbeitet
        # oder untaetig auf ein Fenster-/I/O-Ereignis wartet.
        $cpuSeconds = 0.0
        try {
            $userTicks = 0.0
            $kernelTicks = 0.0
            if ($null -ne $process.UserModeTime) { $userTicks = [double]$process.UserModeTime }
            if ($null -ne $process.KernelModeTime) { $kernelTicks = [double]$process.KernelModeTime }
            $cpuSeconds = [math]::Round(($userTicks + $kernelTicks) / 10000000.0, 1)
        }
        catch {
            $cpuSeconds = 0.0
        }
        $threadCount = 0
        try {
            if ($null -ne $process.ThreadCount) { $threadCount = [int]$process.ThreadCount }
        }
        catch {
            $threadCount = 0
        }

        $marker = ''
        if ($stepProcesses.ContainsKey([int]$process.ProcessId)) {
            $marker = ' [Schritt]'
        }

        $lines.Add(('{0} (PID {1}, PPID {2}, Start {3}, WS {4} MB, CPU {5} s, Threads {6}){7}' -f `
                    $process.Name, $process.ProcessId, $process.ParentProcessId, $started, $workingSet, $cpuSeconds, $threadCount, $marker))

        if (-not [string]::IsNullOrWhiteSpace($process.CommandLine)) {
            $commandLine = [string]$process.CommandLine
            if ($commandLine.Length -gt 500) {
                $commandLine = $commandLine.Substring(0, 500) + ' ...'
            }
            $lines.Add('    Kommandozeile: ' + $commandLine)
        }
    }

    return ($lines -join $newLine)
}

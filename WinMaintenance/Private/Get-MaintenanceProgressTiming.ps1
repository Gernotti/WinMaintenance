function Get-MaintenanceProgressTiming {
    <#
    .SYNOPSIS
        Ermittelt erwartete Schritt- und Unterabschnittsdauern aus Tageslogs.

    .DESCRIPTION
        Interne Hilfsfunktion. Liest die juengsten WinMaintenance-Tageslogs
        und paart die Abschnittsmarker
        '=== <Name> | <Zeit> ===' mit den Abschlussmarkern
        '=== <Name> erledigt nach ... | <Zeit> ===' (auch gescheitert,
        uebersprungen und abgebrochen). Fuer jeden uebergebenen Hauptschritt
        entsteht der Median der letzten Laeufe; Abschnitte innerhalb eines
        Hauptschritts (z. B. Steam innerhalb von 'Spiele aktualisieren')
        werden diesem zugeordnet und als Zeitanteil zurueckgegeben.

        Fehlen Logs, Marker oder ausreichende Beispiele, bleibt der Median 0
        und der Aufrufer behaelt seinen Vorgabewert. Die Funktion ist
        read-only und veraendert keine Dateien.

    .PARAMETER LogDirectory
        Verzeichnis mit den Tageslogs, in der Regel das Benutzerprofil.

    .PARAMETER StepNames
        Anzeigenamen der Hauptschritte, fuer die Dauern ermittelt werden.

    .PARAMETER MaxLogs
        Anzahl der juengsten Logdateien, die ausgewertet werden.

    .PARAMETER MaxSamples
        Anzahl der juengsten Laufzeitwerte je Schritt und Unterabschnitt.

    .EXAMPLE
        $timing = Get-MaintenanceProgressTiming -LogDirectory $env:USERPROFILE -StepNames @('SFC', 'Spiele aktualisieren')
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$LogDirectory,

        [string[]]$StepNames = @(),

        [int]$MaxLogs = 12,

        [int]$MaxSamples = 10
    )

    $timing = @{}
    foreach ($name in @($StepNames)) {
        $timing[$name] = [pscustomobject]@{
            MedianSeconds = 0
            SampleCount = 0
            SubSteps = @{}
            SubStepSeconds = @{}
        }
    }

    if ([string]::IsNullOrWhiteSpace($LogDirectory) -or -not (Test-Path -LiteralPath $LogDirectory)) {
        return $timing
    }

    $nameSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($name in @($StepNames)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$name)) {
            $null = $nameSet.Add([string]$name)
        }
    }
    if ($nameSet.Count -eq 0) {
        return $timing
    }

    $samples = @{}
    $subSamples = @{}
    $subOrder = @{}
    foreach ($name in @($StepNames)) {
        $samples[$name] = New-Object 'System.Collections.Generic.List[double]'
        $subSamples[$name] = @{}
        $subOrder[$name] = New-Object 'System.Collections.Generic.List[string]'
    }

    $logLimit = [math]::Max(1, $MaxLogs)
    $logs = @(Get-ChildItem -LiteralPath $LogDirectory -Filter 'WinMaintenance_*.log' -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First $logLimit)
    Write-Verbose "Timing: $($logs.Count) Logdatei(en) fuer $($nameSet.Count) Schritt(e)."

    $startPattern = '^=== (?<name>.+?) \| (?<ts>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) ===$'
    # Status und optionale Dauer: 'erledigt nach', aber auch
    # 'uebersprungen nach' und 'gescheitert nach' (Bloatware, Defrag-Skips)
    # sowie blanke Statuswoerter ohne Dauer.
    $endPattern = '^=== (?<name>.+?) (?:erledigt|uebersprungen|gescheitert|abgebrochen)(?: nach \d+:\d{2}:\d{2}(?:[.,]\d+)?)? \| (?<ts>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}) ===$'
    $subKeySeparator = [char]31

    foreach ($log in $logs) {
        $currentMain = $null
        $open = @{}
        Write-Verbose "Timing: lese $($log.Name)."

        foreach ($rawLine in @(Get-Content -LiteralPath $log.FullName -ErrorAction SilentlyContinue)) {
            $line = ([string]$rawLine).TrimEnd()
            $endMatch = [regex]::Match($line, $endPattern)
            $startMatch = if ($endMatch.Success) { $null } else { [regex]::Match($line, $startPattern) }
            if (-not $endMatch.Success -and ($null -eq $startMatch -or -not $startMatch.Success)) {
                continue
            }

            $match = if ($endMatch.Success) { $endMatch } else { $startMatch }
            $name = $match.Groups['name'].Value
            $timestamp = [datetime]::MinValue
            $parsed = [datetime]::TryParseExact(
                $match.Groups['ts'].Value,
                'yyyy-MM-dd HH:mm:ss',
                [Globalization.CultureInfo]::InvariantCulture,
                [Globalization.DateTimeStyles]::None,
                [ref]$timestamp)
            if (-not $parsed) {
                continue
            }

            if (-not $endMatch.Success) {
                if ($nameSet.Contains($name)) {
                    Write-Verbose "Timing: Start '$name'."
                    $currentMain = $name
                    $open[$name] = $timestamp
                }
                elseif ($null -ne $currentMain) {
                    $open[$currentMain + $subKeySeparator + $name] = $timestamp
                }
                continue
            }

            if ($nameSet.Contains($name)) {
                Write-Verbose "Timing: Ende '$name' offen=$($open.ContainsKey($name))."
                if ($open.ContainsKey($name)) {
                    $duration = ($timestamp - [datetime]$open[$name]).TotalSeconds
                    if ($duration -gt 0 -and $duration -lt 86400) {
                        $samples[$name].Add([double]$duration)
                        Write-Verbose "Timing: $name $([math]::Round($duration, 1)) s."
                    }
                    $open.Remove($name)
                }
                $currentMain = $null
                continue
            }

            if ($null -ne $currentMain) {
                $key = $currentMain + $subKeySeparator + $name
                if ($open.ContainsKey($key)) {
                    $duration = ($timestamp - [datetime]$open[$key]).TotalSeconds
                    if ($duration -gt 0 -and $duration -lt 86400) {
                        if (-not $subSamples[$currentMain].ContainsKey($name)) {
                            $subSamples[$currentMain][$name] = New-Object 'System.Collections.Generic.List[double]'
                            # Reihenfolge des ersten Auftretens (neuester Lauf
                            # zuerst) bleibt fuer die Anzeige 'Unterpunkt i/n'
                            # erhalten.
                            $subOrder[$currentMain].Add($name)
                        }
                        $subSamples[$currentMain][$name].Add([double]$duration)
                    }
                    $open.Remove($key)
                }
            }
        }
    }

    foreach ($name in @($StepNames)) {
        $stepSamples = @($samples[$name])
        $median = Get-MaintenanceMedian -Values $stepSamples -MaxSamples $MaxSamples

        $subSeconds = [ordered]@{}
        $subShares = [ordered]@{}
        $sum = 0.0
        foreach ($subName in @($subOrder[$name])) {
            if (-not $subSamples[$name].ContainsKey($subName)) {
                continue
            }
            $subMedian = Get-MaintenanceMedian -Values @($subSamples[$name][$subName]) -MaxSamples $MaxSamples
            if ($subMedian -gt 0) {
                $subSeconds[$subName] = [double]$subMedian
                $sum += [double]$subMedian
            }
        }
        if ($sum -gt 0) {
            foreach ($subName in @($subSeconds.Keys)) {
                $subShares[$subName] = [double]$subSeconds[$subName] / $sum
            }
        }

        $timing[$name] = [pscustomobject]@{
            MedianSeconds = [double]$median
            SampleCount = $stepSamples.Count
            SubSteps = $subShares
            SubStepSeconds = $subSeconds
        }
    }

    return $timing
}

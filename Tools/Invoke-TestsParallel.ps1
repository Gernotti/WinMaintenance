#Requires -Version 5.1
<#
.SYNOPSIS
    Fuehrt die Pester-Testdateien mit der gepinnten Pester-Version parallel aus (Run.Parallel).

.DESCRIPTION
    Werkzeug ausserhalb des Moduls. Die Pester-Version steht im Modulmanifest
    unter 'PrivateData.WinMaintenance.PesterVersion'. Es nutzt die
    Parallelisierung dieser Version: Jede Testdatei laeuft in einem eigenen
    Runspace, Pester fuehrt Discover/Run zusammen und mischt die Ergebnisse.
    Gegenueber vielen Einzelprozessen spart es Prozessstarts und
    Modulimporte; die Testdateien bleiben durch den eigenen Runspace
    voneinander isoliert.

    Dateien, die bewusst prozessweite Umgebungsvariablen setzen oder von
    prozessweitem Zustand wie der Konsolen-Codepage abhaengen und dabei
    andere Testdateien beeinflussen koennten, tragen im Kopf die Direktive
    '#pester:no-parallel'. Pester fuehrt sie nach dem parallelen Stapel
    einzeln aus (z. B. WinMaintenance.UserScripts.Tests.ps1, weil
    Update-CliTool-Tests die prozessweite Console.OutputEncoding aendern).

    Der eigentliche Lauf startet in einem frischen Engine-Prozess, damit der
    aufrufende Host nicht mit Modul- und Testzustand belastet wird. Dessen
    Ausgabe wird gesammelt und auf die Ergebniszeilen reduziert; Warnungen
    und WhatIf-Meldungen der Tests erscheinen dadurch nicht im Terminal.

    Die Zahl der gleichzeitig laufenden Runspaces begrenzt -Throttle
    (Standard: min(10, logische Prozessoren)). Mit -Engine All laufen beide
    Engines gleichzeitig; dann gilt der Throttle-Wert je Engine und der
    Standard ist min(6, logische Prozessoren / 2).

    Der Exit-Code ist 0, wenn alle Tests bestanden wurden, sonst 1.

.PARAMETER Engine
    Current (Standard), PS51, PS7 oder All. All startet Windows PowerShell 5.1
    und PowerShell 7 gleichzeitig in getrennten Prozessen und zeigt beide
    Ergebnisblöcke.

.PARAMETER Throttle
    Hoechstzahl gleichzeitig laufender Testdateien. Bei -Engine All gilt der
    Wert je Engine; Standard ist dort min(6, logische Prozessoren / 2).

.PARAMETER Path
    Zu testende Dateien oder Verzeichnisse; ohne Angabe alle
    Tests\*.Tests.ps1.

.PARAMETER Run
    Intern: fuehrt den Pester-Lauf im Kindprozess aus.

.PARAMETER PathList
    Intern: mit '|' getrennte Pfadliste fuer den Kindprozess.

.EXAMPLE
    Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
    .\Tools\Invoke-TestsParallel.ps1

.EXAMPLE
    .\Tools\Invoke-TestsParallel.ps1 -Engine PS51 -Throttle 8

.EXAMPLE
    .\Tools\Invoke-TestsParallel.ps1 -Engine All
#>
[CmdletBinding()]
param(
    [ValidateSet('Current', 'PS51', 'PS7', 'All')]
    [string]$Engine = 'Current',

    [int]$Throttle = 0,

    [string[]]$Path,

    [switch]$Run,

    [string]$PathList
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$manifestPath = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

. (Join-Path $PSScriptRoot 'ToolEnvironment.ps1')
$pesterVersion = Get-ToolPesterVersion -ManifestPath $manifestPath
Initialize-ToolEnvironment -RepositoryRoot $repoRoot

function Initialize-DesktopModulePath {
    # Wird der Prozess aus PowerShell 7 gestartet, erbt Windows PowerShell 5.1
    # dessen PSModulePath und laedt inkompatible Core-Module. Auf die Vorgaben
    # von Machine und Benutzer zuruecksetzen.
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        $modulePaths = @(
            [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine')
            [Environment]::GetEnvironmentVariable('PSModulePath', 'User')
            Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WindowsPowerShell\Modules'
        ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        if ($modulePaths.Count -gt 0) {
            $env:PSModulePath = ($modulePaths -join ';')
        }
    }
}

if ($Run) {
    Initialize-DesktopModulePath
    if (-not (Get-Module -ListAvailable -Name Pester | Where-Object { $_.Version -eq [version]$pesterVersion })) {
        throw "Pester $pesterVersion ist nicht installiert. Installation: Install-Module Pester -RequiredVersion $pesterVersion -Scope CurrentUser"
    }
    Import-Module Pester -RequiredVersion $pesterVersion -ErrorAction Stop

    $testPaths = @((Join-Path $repoRoot 'Tests'))
    if (-not [string]::IsNullOrWhiteSpace($PathList)) {
        $testPaths = @($PathList -split '\|' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    }

    $config = New-PesterConfiguration
    $config.Run.Path = $testPaths
    $config.Run.PassThru = $true
    $config.Run.Parallel = $true
    $config.Run.ParallelThrottleLimit = [Math]::Max(1, $Throttle)
    $config.Output.Verbosity = 'None'

    # Die Tests melden erwartete Warnungen (fehlende optionale Werkzeuge). Der
    # Runner zeigt nur die Ergebniszeilen; die Warnungen stehen in den
    # Schritt-Logs/Events der Tests.
    $WarningPreference = 'SilentlyContinue'

    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $result = Invoke-Pester -Configuration $config
    $watch.Stop()

    # Zahlen mit Punkt ausgeben: Der Elternprozess liest sie kulturunabhaengig.
    $invariant = [Globalization.CultureInfo]::InvariantCulture
    $resultSeconds = [Math]::Round($watch.Elapsed.TotalSeconds, 2).ToString('0.00', $invariant)
    'RESULT|{0}|{1}|{2}|{3}' -f $result.TotalCount, $result.PassedCount, $result.FailedCount, $resultSeconds

    foreach ($container in @($result.Containers | Where-Object { $_.Type -eq 'File' } | Sort-Object Name)) {
        $fileName = Split-Path -Leaf $container.Name
        $fileSeconds = [Math]::Round(([TimeSpan]$container.Duration).TotalSeconds, 1).ToString('0.0', $invariant)
        'FILE|{0}|{1}|{2}|{3}' -f $fileName, $container.TotalCount, $container.PassedCount, $fileSeconds
    }

    foreach ($container in @($result.Containers | Where-Object { $_.Result -eq 'Failed' -and $_.ErrorRecord })) {
        'FAILED|{0}|{1}' -f $container.Name, (([string]$container.ErrorRecord[0].Exception.Message) -replace "`r?`n", ' ')
    }
    foreach ($failed in @($result.Failed)) {
        $message = ''
        if ($failed.ErrorRecord) { $message = [string]$failed.ErrorRecord[0].Exception.Message }
        'FAILED|{0}|{1}' -f $failed.ExpandedPath, ($message -replace "`r?`n", ' ')
    }

    Remove-ToolCacheLeftover -RepositoryRoot $repoRoot
    if ($result.FailedCount -gt 0) { exit 1 }
    exit 0
}

$isAll = $Engine -eq 'All'

if ($isAll) {
    $engineSource51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $pwshCommand = Get-Command pwsh -ErrorAction SilentlyContinue
    if ($null -eq $pwshCommand) { throw 'pwsh (PowerShell 7) wurde nicht gefunden.' }
    $engineSource7 = $pwshCommand.Source

    if ($Throttle -le 0) {
        # Beide Suiten laufen gleichzeitig; zusammen etwa so viele Runspaces
        # wie ein einzelner Lauf (Optimum 10 auf diesem Rechner).
        $halfCores = [Math]::Max(1, [int]([Environment]::ProcessorCount / 2))
        $Throttle = [Math]::Min(6, $halfCores)
    }
}
else {
    switch ($Engine) {
        'PS51' {
            $engineSource = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        }
        'PS7' {
            $pwshCommand = Get-Command pwsh -ErrorAction SilentlyContinue
            if ($null -eq $pwshCommand) { throw 'pwsh (PowerShell 7) wurde nicht gefunden.' }
            $engineSource = $pwshCommand.Source
        }
        default {
            $engineSource = (Get-Process -Id $PID).Path
        }
    }

    if ($Throttle -le 0) {
        $Throttle = [Math]::Min(10, [Environment]::ProcessorCount)
    }
}

if (-not [string]::IsNullOrWhiteSpace($PathList)) {
    $Path = @($PathList -split '\|' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
}

if ($null -eq $Path -or $Path.Count -eq 0) {
    $Path = @((Join-Path $repoRoot 'Tests'))
}
else {
    $Path = @($Path | ForEach-Object {
            if ([IO.Path]::IsPathRooted($_)) { $_ } else { Join-Path $repoRoot $_ }
        })
}

$PathList = ($Path -join '|')

if ($isAll) {
    $runDirectory = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tests_all_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $runDirectory -Force | Out-Null
    $out51 = Join-Path $runDirectory 'ps51.out'
    $err51 = Join-Path $runDirectory 'ps51.err'
    $out7 = Join-Path $runDirectory 'ps7.out'
    $err7 = Join-Path $runDirectory 'ps7.err'

    try {
        $common = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $PSCommandPath + '"'))
        $quotedPathList = ('"' + $PathList + '"')
        $process51 = Start-Process -FilePath $engineSource51 `
            -ArgumentList ($common + @('-Engine', 'PS51', '-Throttle', [string]$Throttle, '-PathList', $quotedPathList)) `
            -WorkingDirectory $repoRoot -WindowStyle Hidden -PassThru `
            -RedirectStandardOutput $out51 -RedirectStandardError $err51
        $process7 = Start-Process -FilePath $engineSource7 `
            -ArgumentList ($common + @('-Engine', 'PS7', '-Throttle', [string]$Throttle, '-PathList', $quotedPathList)) `
            -WorkingDirectory $repoRoot -WindowStyle Hidden -PassThru `
            -RedirectStandardOutput $out7 -RedirectStandardError $err7

        # Windows PowerShell 5.1 liefert ExitCode nur, wenn das Prozesshandle
        # vor dem Prozessende angefasst wurde; sonst bleibt die Eigenschaft
        # leer und der Lauf gilt faelschlich als fehlgeschlagen.
        try { $null = $process51.Handle } catch { Write-Verbose "Prozesshandle $($process51.Id) nicht verfuegbar: $($_.Exception.Message)" }
        try { $null = $process7.Handle } catch { Write-Verbose "Prozesshandle $($process7.Id) nicht verfuegbar: $($_.Exception.Message)" }

        $process51.WaitForExit()
        $process7.WaitForExit()

        $allPassed = $true

        Write-Host ''
        Write-Host '=== PowerShell 5.1 ===' -ForegroundColor Cyan
        if (Test-Path -LiteralPath $out51) {
            Get-Content -LiteralPath $out51 | ForEach-Object { Write-Host $_ }
        }
        if ($process51.ExitCode -ne 0) {
            $allPassed = $false
            if (Test-Path -LiteralPath $err51) {
                Get-Content -LiteralPath $err51 -ErrorAction SilentlyContinue |
                    ForEach-Object { Write-Host $_ -ForegroundColor DarkYellow }
            }
        }

        Write-Host ''
        Write-Host '=== PowerShell 7 ===' -ForegroundColor Cyan
        if (Test-Path -LiteralPath $out7) {
            Get-Content -LiteralPath $out7 | ForEach-Object { Write-Host $_ }
        }
        if ($process7.ExitCode -ne 0) {
            $allPassed = $false
            if (Test-Path -LiteralPath $err7) {
                Get-Content -LiteralPath $err7 -ErrorAction SilentlyContinue |
                    ForEach-Object { Write-Host $_ -ForegroundColor DarkYellow }
            }
        }

        if (-not $allPassed) { exit 1 }
        exit 0
    }
    finally {
        Remove-Item -LiteralPath $runDirectory -Recurse -Force -ErrorAction SilentlyContinue
        Remove-ToolCacheLeftover -RepositoryRoot $repoRoot
    }
}

$resultDirectory = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tests_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $resultDirectory -Force | Out-Null
$stdoutPath = Join-Path $resultDirectory 'tests.out'
$stderrPath = Join-Path $resultDirectory 'tests.err'

try {
    $argumentList = @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass'
        '-File', ('"' + $PSCommandPath + '"')
        '-Run'
        '-Throttle', [string]$Throttle
        '-PathList', ('"' + $PathList + '"')
    )
    $process = Start-Process -FilePath $engineSource -ArgumentList $argumentList -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath -Wait

    $lines = @(Get-Content -LiteralPath $stdoutPath -ErrorAction SilentlyContinue)
    $resultLine = @($lines | Where-Object { $_ -like 'RESULT|*' }) | Select-Object -Last 1

    if ($null -eq $resultLine) {
        Write-Host ("Der Testlauf hat kein Ergebnis geliefert (Exit-Code {0})." -f $process.ExitCode) -ForegroundColor Red
        if (Test-Path -LiteralPath $stderrPath) {
            Get-Content -LiteralPath $stderrPath -ErrorAction SilentlyContinue |
                ForEach-Object { Write-Host $_ -ForegroundColor DarkYellow }
        }
        $lines | ForEach-Object { Write-Host $_ }
        exit 1
    }

    $fileLines = @($lines | Where-Object { $_ -like 'FILE|*' })
    Write-Host ("Engine: {0}" -f $engineSource)
    Write-Host ("Dateien: {0}, parallel: {1} (Pester Run.Parallel)" -f $fileLines.Count, $Throttle)

    foreach ($line in $fileLines) {
        $parts = $line -split '\|', 5
        $total = [int]$parts[2]
        $passed = [int]$parts[3]
        $status = 'ok'
        if ($total -gt $passed) { $status = ('{0} fehlgeschlagen' -f ($total - $passed)) }
        $fileSeconds = [double]::Parse($parts[4], [Globalization.CultureInfo]::InvariantCulture)
        Write-Host ("  [{0,-16}] {1}  {2,5} Tests  {3,6:N1} s" -f $status, $parts[1], $total, $fileSeconds)
    }

    foreach ($line in @($lines | Where-Object { $_ -like 'FAILED|*' })) {
        $parts = $line -split '\|', 3
        Write-Host ("      {0}" -f $parts[1]) -ForegroundColor Red
        if ($parts.Count -gt 2 -and -not [string]::IsNullOrWhiteSpace($parts[2])) {
            Write-Host ("        " + $parts[2]) -ForegroundColor DarkYellow
        }
    }

    $summary = $resultLine -split '\|'
    $total = [int]$summary[1]
    $passed = [int]$summary[2]
    $failed = [int]$summary[3]
    $seconds = [double]::Parse($summary[4], [Globalization.CultureInfo]::InvariantCulture)

    Write-Host ''
    Write-Host ("Gesamt: {0} Tests, {1} bestanden, {2} fehlgeschlagen" -f $total, $passed, $failed)
    Write-Host ("Wandzeit: {0:N1} s bei {1} parallelen Runspaces" -f $seconds, $Throttle)

    if ($failed -gt 0 -or $process.ExitCode -ne 0) { exit 1 }
    exit 0
}
finally {
    Remove-Item -LiteralPath $resultDirectory -Recurse -Force -ErrorAction SilentlyContinue
    Remove-ToolCacheLeftover -RepositoryRoot $repoRoot
}

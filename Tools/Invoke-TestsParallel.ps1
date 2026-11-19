#Requires -Version 5.1
<#
.SYNOPSIS
    Fuehrt die Pester-Testdateien parallel in eigenen Prozessen aus.

.DESCRIPTION
    Werkzeug ausserhalb des Moduls. Jede Testdatei laeuft in einem eigenen
    Prozess derselben Engine. Das kuerzt die Wandzeit des Gesamtlaufs und
    isoliert die Dateien voneinander: Mocks und Modulzustand bleiben auf die
    jeweilige Datei beschraenkt. Das Ergebnis ist qualitativ gleichwertig, weil
    jede Datei vollstaendig und mit denselben Assertions laeuft.

    Die Zahl der gleichzeitig laufenden Prozesse begrenzt -Throttle
    (Standard: min(8, logische Prozessoren)).

    Der Exit-Code ist 0, wenn alle Tests bestanden wurden, sonst 1.

.PARAMETER Engine
    Current (Standard), PS51 oder PS7. Bestimmt den Prozess, in dem die
    Testdateien laufen.

.PARAMETER Throttle
    Hoechstzahl gleichzeitig laufender Testprozesse.

.PARAMETER Path
    Zu testende Dateien; ohne Angabe alle Tests\*.Tests.ps1.

.PARAMETER Child
    Intern: fuehrt genau eine Testdatei aus und schreibt -ResultPath.

.PARAMETER TestPath
    Intern: Testdatei im Kindmodus.

.PARAMETER ResultPath
    Intern: JSON-Ergebnis im Kindmodus.

.EXAMPLE
    Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
    .\Tools\Invoke-TestsParallel.ps1

.EXAMPLE
    .\Tools\Invoke-TestsParallel.ps1 -Engine PS51 -Throttle 12
#>
[CmdletBinding()]
param(
    [ValidateSet('Current', 'PS51', 'PS7')]
    [string]$Engine = 'Current',

    [int]$Throttle = 0,

    [string[]]$Path,

    [switch]$Child,

    [string]$TestPath,

    [string]$ResultPath
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

function Invoke-TestFileChild {
    param([string]$File, [string]$JsonPath)

    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $result = Invoke-Pester -Path $File -PassThru -Output None
    $watch.Stop()

    $tests = @()
    foreach ($test in @($result.Tests)) {
        $failure = ''
        if ($test.ErrorRecord) { $failure = [string]$test.ErrorRecord[0].Exception.Message }
        $tests += [pscustomobject]@{
            Describe = if ($test.Block) { $test.Block.Name } else { '' }
            Name = $test.Name
            Seconds = [Math]::Round(([TimeSpan]$test.Duration).TotalSeconds, 3)
            Result = [string]$test.Result
            FailureMessage = $failure
        }
    }

    $payload = [pscustomobject]@{
        File = $File
        Total = $result.TotalCount
        Passed = $result.PassedCount
        Failed = $result.FailedCount
        Seconds = [Math]::Round($watch.Elapsed.TotalSeconds, 3)
        Tests = $tests
    }
    $payload | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $JsonPath -Encoding UTF8

    if ($result.FailedCount -gt 0) { exit 1 }
    exit 0
}

if ($Child) {
    if ([string]::IsNullOrWhiteSpace($TestPath) -or [string]::IsNullOrWhiteSpace($ResultPath)) {
        throw 'TestPath und ResultPath sind im Kindmodus erforderlich.'
    }

    # Wird der Kindprozess per Start-Process aus PowerShell 7 gestartet, erbt er
    # dessen PSModulePath. Windows PowerShell 5.1 findet dann zuerst die
    # Core-Module aus PowerShell 7 und kann sie nicht laden (Get-FileHash,
    # ConvertFrom-SecureString). Deshalb den Modulpfad auf die Vorgaben von
    # Machine und Benutzer zuruecksetzen.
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

    Import-Module Pester -MinimumVersion 6.0 -MaximumVersion 6.99.99 -ErrorAction Stop

    Invoke-TestFileChild -File $TestPath -JsonPath $ResultPath
}

# Engine bestimmen.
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
    $Throttle = [Math]::Min(8, [Environment]::ProcessorCount)
}

if ($null -eq $Path -or $Path.Count -eq 0) {
    $Path = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'Tests') -File -Filter '*.Tests.ps1' |
            Sort-Object Name |
            ForEach-Object { $_.FullName })
}
else {
    $Path = @($Path | ForEach-Object {
            if ([IO.Path]::IsPathRooted($_)) { $_ } else { Join-Path $repoRoot $_ }
        })
}

$resultDirectory = Join-Path ([IO.Path]::GetTempPath()) ('wmint_tests_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $resultDirectory -Force | Out-Null

Write-Host ("Engine: {0}" -f $engineSource)
Write-Host ("Dateien: {0}, parallel: {1}" -f $Path.Count, $Throttle)

$started = Get-Date
$queue = New-Object System.Collections.Queue
foreach ($file in $Path) { $queue.Enqueue($file) }
$running = @()
$results = @()

try {
    while ($queue.Count -gt 0 -or $running.Count -gt 0) {
        while ($running.Count -lt $Throttle -and $queue.Count -gt 0) {
            $file = $queue.Dequeue()
            $name = [IO.Path]::GetFileNameWithoutExtension($file)
            $jsonPath = Join-Path $resultDirectory ($name + '.json')
            $stdoutPath = Join-Path $resultDirectory ($name + '.out')
            $argumentList = @(
                '-NoProfile', '-ExecutionPolicy', 'Bypass'
                '-File', ('"' + $PSCommandPath + '"')
                '-Child'
                '-TestPath', ('"' + $file + '"')
                '-ResultPath', ('"' + $jsonPath + '"')
            )
            $process = Start-Process -FilePath $engineSource -ArgumentList $argumentList -PassThru -WindowStyle Hidden `
                -RedirectStandardOutput $stdoutPath -RedirectStandardError ($stdoutPath + '.err')
            $running += [pscustomobject]@{
                File = $file
                Name = $name
                Process = $process
                JsonPath = $jsonPath
                Stdout = $stdoutPath
            }
        }

        Start-Sleep -Milliseconds 100

        $finished = @($running | Where-Object { $_.Process.HasExited })
        foreach ($item in $finished) {
            $running = @($running | Where-Object { $_.Name -ne $item.Name })
            if (Test-Path -LiteralPath $item.JsonPath) {
                $payload = Get-Content -LiteralPath $item.JsonPath -Raw | ConvertFrom-Json
                $results += $payload
                $status = 'ok'
                if ($payload.Failed -gt 0) { $status = ('{0} fehlgeschlagen' -f $payload.Failed) }
                Write-Host ("  [{0,-16}] {1}  {2,5} Tests  {3,6:N1} s" -f $status, $payload.File.Split('\')[-1], $payload.Total, $payload.Seconds)
                foreach ($failedTest in @($payload.Tests | Where-Object { $_.Result -ne 'Passed' })) {
                    Write-Host ("      {0} > {1}" -f $failedTest.Describe, $failedTest.Name) -ForegroundColor Red
                    if (-not [string]::IsNullOrWhiteSpace($failedTest.FailureMessage)) {
                        Write-Host ("        " + ($failedTest.FailureMessage -replace "`r?`n", ' ')) -ForegroundColor DarkYellow
                    }
                }
            }
            else {
                $errorText = ''
                if (Test-Path -LiteralPath ($item.Stdout + '.err')) {
                    $errorText = (Get-Content -LiteralPath ($item.Stdout + '.err') -Raw -ErrorAction SilentlyContinue)
                }
                $results += [pscustomobject]@{
                    File = $item.File
                    Total = 0
                    Passed = 0
                    Failed = 1
                    Seconds = 0
                    Tests = @()
                    Error = ('Prozess ohne Ergebnis beendet (Exit-Code {0}): {1}' -f $item.Process.ExitCode, $errorText.Trim())
                }
                Write-Host ("  [FEHLER          ] {0}" -f $item.Name) -ForegroundColor Red
            }
        }
    }
}
finally {
    Remove-Item -LiteralPath $resultDirectory -Recurse -Force -ErrorAction SilentlyContinue
}

$elapsed = (Get-Date) - $started
$total = ($results | Measure-Object -Property Total -Sum).Sum
$passed = ($results | Measure-Object -Property Passed -Sum).Sum
$failed = ($results | Measure-Object -Property Failed -Sum).Sum

Write-Host ''
Write-Host ("Gesamt: {0} Tests, {1} bestanden, {2} fehlgeschlagen" -f $total, $passed, $failed)
Write-Host ("Wandzeit: {0:N1} s bei {1} parallelen Prozessen" -f $elapsed.TotalSeconds, $Throttle)

if ($failed -gt 0) { exit 1 }
exit 0

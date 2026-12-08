function Invoke-RecycleBinClear {
    <#
    .SYNOPSIS
        Leert den Papierkorb in einem eigenen PowerShell-Prozess.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Startet 'Clear-RecycleBin -Force' in
        einem versteckten Windows-PowerShell-Prozess und wartet hoechstens
        -TimeoutSeconds. Bei Zeitueberschreitung wird der Prozessbaum beendet.
        Der Aufruf wirft nicht; das Ergebnis nennt Exit-Code, Timeout und die
        Fehlerausgabe.

        Im Integrationstest (WINMAINTENANCE_TEST_RECYCLE_BIN=1) wird kein
        echter Prozess gestartet; das Ergebnis ist dann als simuliert markiert.

    .PARAMETER TimeoutSeconds
        Zeitlimit je Versuch in Sekunden (Standard 120).

    .EXAMPLE
        Invoke-RecycleBinClear -TimeoutSeconds 120

    .OUTPUTS
        PSCustomObject mit ExitCode, TimedOut, ErrorText und Simulated.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateRange(1, 3600)]
        [int]$TimeoutSeconds = 120
    )

    if ($env:WINMAINTENANCE_TEST_RECYCLE_BIN -eq '1') {
        return [pscustomobject]@{
            ExitCode = 0
            TimedOut = $false
            ErrorText = ''
            Simulated = $true
        }
    }

    $outputPath = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_recycle_' + [guid]::NewGuid().ToString('N') + '.out')
    $errorPath = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_recycle_' + [guid]::NewGuid().ToString('N') + '.err')
    $timedOut = $false
    $exitCode = -1
    $errorText = ''

    try {
        $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $recycleProcess = Start-Process -FilePath $powerShellPath `
            -ArgumentList '-NoProfile -NonInteractive -Command "Clear-RecycleBin -Force -ErrorAction Stop"' `
            -WindowStyle Hidden -PassThru `
            -RedirectStandardOutput $outputPath -RedirectStandardError $errorPath

        if ($recycleProcess.WaitForExit($TimeoutSeconds * 1000)) {
            $exitCode = $recycleProcess.ExitCode
        }
        else {
            & taskkill.exe /PID $recycleProcess.Id /T /F *> $null
            $exitCode = -1
            $timedOut = $true
        }
    }
    catch {
        $exitCode = -1
        $errorText = $_.Exception.Message
    }
    finally {
        if (Test-Path -LiteralPath $errorPath) {
            try {
                $fileText = ([IO.File]::ReadAllText($errorPath)).Trim()
                if (-not [string]::IsNullOrWhiteSpace($fileText)) {
                    $errorText = (@($errorText, $fileText) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }) -join ' '
                }
            }
            catch {
                Write-Verbose "Papierkorb-Fehlerausgabe nicht lesbar: $($_.Exception.Message)"
            }
        }
        Remove-Item -LiteralPath $outputPath, $errorPath -Force -ErrorAction SilentlyContinue
    }

    return [pscustomobject]@{
        ExitCode = $exitCode
        TimedOut = $timedOut
        ErrorText = $errorText
        Simulated = $false
    }
}

function New-ContextCommandWrapper {
    <#
    .SYNOPSIS
        Erzeugt ein temporaeres Wrapper-Skript fuer einen Kontextwechsel.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Legt ein temporaeres Verzeichnis mit
        einem PowerShell-Wrapper an, der einen Befehl ausfuehrt, die Ausgabe in
        eine Staging-Logdatei schreibt und den Exit-Code in eine Markerdatei
        ablegt. Das Staging-Verzeichnis liegt im Benutzer-Temp, damit auch ein
        de-elevierter Prozess hineinschreiben kann.

    .PARAMETER FilePath
        Vollstaendiger Pfad der auszufuehrenden Datei.

    .PARAMETER ArgumentList
        Argumente fuer die auszufuehrende Datei.

    .PARAMETER WorkingDirectory
        Arbeitsverzeichnis des Wrapper-Prozesses.

    .EXAMPLE
        New-ContextCommandWrapper -FilePath 'C:\ProgramData\chocolatey\bin\choco.exe' -ArgumentList @('upgrade', 'all', '-y') -WorkingDirectory $env:USERPROFILE

    .OUTPUTS
        PSCustomObject mit Directory, WrapperPath, LogPath und ExitCodePath.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [string[]]$ArgumentList = @(),

        [Parameter(Mandatory = $true)]
        [string]$WorkingDirectory
    )

    $stagingDirectory = Join-Path ([IO.Path]::GetTempPath()) ('WinMaintenance_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stagingDirectory -Force | Out-Null

    $wrapperPath = Join-Path $stagingDirectory 'invoke.ps1'
    $batchPath = Join-Path $stagingDirectory 'run.cmd'
    $logPath = Join-Path $stagingDirectory 'output.log'
    $errorLogPath = Join-Path $stagingDirectory 'error.log'
    $exitCodePath = Join-Path $stagingDirectory 'exitcode.txt'

    # Kommandozeile fuer die Batchdatei. Start-Process quotiert Argumente
    # nicht selbst; deshalb wird jedes Argument doppelt quotiert.
    $quotedArguments = @($ArgumentList | ForEach-Object { '"' + ($_ -replace '"', '\"') + '"' }) -join ' '
    $batchCommand = '"' + $FilePath + '"'
    if (-not [string]::IsNullOrEmpty($quotedArguments)) {
        $batchCommand = $batchCommand + ' ' + $quotedArguments
    }

    # Der Exit-Code wird in der Batchdatei zeilenweise ausgewertet und direkt
    # in die Markerdatei geschrieben. Ein Enkelprozess, der Ausgabe-Handles
    # erbt, kann den Wrapper so nicht mehr blockieren (Vorfall 25.11.2026:
    # JDownloader startet 'javaw ... -afterupdate').
    $batchText = @"
@echo off
$batchCommand
> "$exitCodePath" echo %ERRORLEVEL%
"@
    $batchText = $batchText -replace "`r?`n", "`r`n"
    $oemEncoding = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
    [IO.File]::WriteAllText($batchPath, $batchText, $oemEncoding)

    $cmdPath = Join-Path $env:SystemRoot 'System32\cmd.exe'
    $escapedCmdPath = $cmdPath.Replace("'", "''")
    $escapedBatchPath = $batchPath.Replace("'", "''")
    $escapedWorkingDirectory = $WorkingDirectory.Replace("'", "''")
    $escapedLogPath = $logPath.Replace("'", "''")
    $escapedErrorLogPath = $errorLogPath.Replace("'", "''")
    $escapedExitCodePath = $exitCodePath.Replace("'", "''")
    $escapedPath = $env:PATH.Replace("'", "''")

    # Die Batchdatei laeuft unter cmd; cmd wartet nur auf das direkte Ziel
    # und schreibt danach den Exit-Code. Der Wrapper pollt cmd, statt
    # PowerShells Ausgabe-Pipe zu lesen.
    $wrapperText = @"
`$ErrorActionPreference = 'Continue'
`$env:PATH = '$escapedPath'
Set-Location -LiteralPath '$escapedWorkingDirectory'
`$process = Start-Process -FilePath '$escapedCmdPath' -ArgumentList '/d /s /c ""$escapedBatchPath""' -WorkingDirectory '$escapedWorkingDirectory' -WindowStyle Hidden -PassThru -RedirectStandardOutput '$escapedLogPath' -RedirectStandardError '$escapedErrorLogPath'
if (`$null -eq `$process) {
    Set-Content -LiteralPath '$escapedExitCodePath' -Value 1 -Encoding Ascii
    exit 1
}
while (-not `$process.HasExited) { Start-Sleep -Milliseconds 200 }
exit 0
"@

    [IO.File]::WriteAllText($wrapperPath, $wrapperText, (New-Object Text.UTF8Encoding $true))

    return [pscustomobject]@{
        Directory = $stagingDirectory
        WrapperPath = $wrapperPath
        LogPath = $logPath
        ErrorLogPath = $errorLogPath
        ExitCodePath = $exitCodePath
    }
}

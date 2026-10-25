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
    $logPath = Join-Path $stagingDirectory 'output.log'
    $exitCodePath = Join-Path $stagingDirectory 'exitcode.txt'

    $escapedFilePath = $FilePath.Replace("'", "''")
    $escapedArguments = @($ArgumentList | ForEach-Object { "'" + $_.Replace("'", "''") + "'" }) -join ' '
    $escapedWorkingDirectory = $WorkingDirectory.Replace("'", "''")
    $escapedLogPath = $logPath.Replace("'", "''")
    $escapedExitCodePath = $exitCodePath.Replace("'", "''")
    $escapedPath = $env:PATH.Replace("'", "''")

    $wrapperText = @"
`$ErrorActionPreference = 'Continue'
`$env:PATH = '$escapedPath'
Set-Location -LiteralPath '$escapedWorkingDirectory'
& '$escapedFilePath' $escapedArguments *> '$escapedLogPath'
`$exitCode = `$LASTEXITCODE
if (`$null -eq `$exitCode) { `$exitCode = 0 }
Set-Content -LiteralPath '$escapedExitCodePath' -Value `$exitCode -Encoding Ascii
exit `$exitCode
"@

    [IO.File]::WriteAllText($wrapperPath, $wrapperText, (New-Object Text.UTF8Encoding $true))

    return [pscustomobject]@{
        Directory = $stagingDirectory
        WrapperPath = $wrapperPath
        LogPath = $logPath
        ExitCodePath = $exitCodePath
    }
}

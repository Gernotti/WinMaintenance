function Get-UserScriptCommand {
    <#
    .SYNOPSIS
        Ermittelt Interpreter und Argumente fuer ein benutzereigenes Skript.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ordnet bekannte PowerShell- und
        Windows-Shell-Dateien einem festen Interpreter zu. PowerShell-Skripte
        laufen mit der laufenden PowerShell-Engine, Batchdateien mit cmd.exe,
        VBScript-/JScript-/WSF-Dateien mit cscript.exe.

    .PARAMETER Path
        Aufgeloester Pfad des Skripts.

    .PARAMETER Parameters
        Optionale Parameterzeichenkette fuer das Skript.

    .OUTPUTS
        PSCustomObject mit Valid, FilePath, Arguments, Interpreter und Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [AllowEmptyString()]
        [string]$Parameters = ''
    )

    $result = [pscustomobject]@{
        Valid = $false
        FilePath = ''
        Arguments = @()
        Interpreter = ''
        Reason = ''
    }

    $parameterArguments = @()
    try {
        $parameterArguments = @(ConvertFrom-UserScriptParameterString -Text $Parameters)
    }
    catch {
        $result.Reason = $_.Exception.Message
        return $result
    }

    $extension = [IO.Path]::GetExtension($Path).ToLowerInvariant()
    if ($extension -eq '.ps1') {
        $powerShell = Get-CurrentPowerShellExecutable
        if ($null -eq $powerShell -or [string]::IsNullOrWhiteSpace([string]$powerShell.Path)) {
            $result.Reason = 'PowerShell-Engine nicht ermittelbar'
            return $result
        }
        $result.FilePath = [string]$powerShell.Path
        $result.Arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $Path) + @($parameterArguments)
        $result.Interpreter = 'PowerShell'
    }
    elseif ($extension -in @('.cmd', '.bat')) {
        $commandPath = [string]$env:ComSpec
        if ([string]::IsNullOrWhiteSpace($commandPath)) {
            $commandPath = Join-Path $env:SystemRoot 'System32\cmd.exe'
        }
        if (-not (Test-Path -LiteralPath $commandPath -PathType Leaf)) {
            $result.Reason = 'cmd.exe nicht gefunden'
            return $result
        }
        $result.FilePath = $commandPath
        $result.Arguments = @('/d', '/c', $Path) + @($parameterArguments)
        $result.Interpreter = 'Windows-Batch'
    }
    elseif ($extension -in @('.vbs', '.vbe', '.js', '.jse', '.wsf', '.wsh')) {
        $commandPath = Join-Path $env:SystemRoot 'System32\cscript.exe'
        if (-not (Test-Path -LiteralPath $commandPath -PathType Leaf)) {
            $result.Reason = 'cscript.exe nicht gefunden'
            return $result
        }
        $result.FilePath = $commandPath
        $result.Arguments = @('//nologo', $Path) + @($parameterArguments)
        $result.Interpreter = 'Windows Script Host'
    }
    else {
        $result.Reason = "nicht unterstuetzte Dateiendung '$extension'"
        return $result
    }

    $result.Valid = $true
    return $result
}

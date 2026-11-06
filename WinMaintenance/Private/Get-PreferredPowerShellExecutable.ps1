function Get-PreferredPowerShellExecutable {
    <#
    .SYNOPSIS
        Ermittelt die bevorzugte PowerShell-Engine.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sucht verfuegbare PowerShell-Engines
        (pwsh.exe fuer PowerShell 7, powershell.exe fuer Windows PowerShell 5.1)
        und prueft jede per Testaufruf, ob sie sich tatsaechlich starten laesst
        und ihre Version liefert. Bevorzugt wird PowerShell 7; ist es nicht
        nutzbar, wird auf Windows PowerShell 5.1 zurueckgefallen. Das Ergebnis
        wird im Modul zwischengespeichert.

    .PARAMETER Force
        Ermittlung erneut ausfuehren (Cache umgehen).

    .OUTPUTS
        PSCustomObject mit Path, Version, MajorVersion, IsPowerShell7 und
        Engine; oder $null, wenn keine Engine nutzbar ist.

    .EXAMPLE
        Get-PreferredPowerShellExecutable
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [switch]$Force
    )

    if (-not $Force -and $null -ne $script:PreferredPowerShellCache) {
        return $script:PreferredPowerShellCache
    }

    $candidates = New-Object System.Collections.Generic.List[object]
    $seen = @{}

    $addCandidate = {
        param([string]$Path)
        if ([string]::IsNullOrWhiteSpace($Path)) { return }
        if (-not [IO.Path]::IsPathRooted($Path)) { return }
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
        $key = $Path.ToLowerInvariant()
        if ($seen.ContainsKey($key)) { return }
        $seen[$key] = $true
        $candidates.Add($Path)
    }

    $pwshCommand = Get-Command -Name 'pwsh' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $pwshCommand) { & $addCandidate $pwshCommand.Source }

    if (-not [string]::IsNullOrWhiteSpace($env:ProgramFiles)) {
        & $addCandidate (Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe')
    }

    $windowsPowerShellCommand = Get-Command -Name 'powershell' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $windowsPowerShellCommand) { & $addCandidate $windowsPowerShellCommand.Source }

    if (-not [string]::IsNullOrWhiteSpace($env:SystemRoot)) {
        & $addCandidate (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe')
    }

    $usable = @()

    foreach ($candidate in $candidates) {
        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = $candidate
        $startInfo.Arguments = '-NoProfile -NonInteractive -Command "$PSVersionTable.PSVersion.ToString()"'
        $startInfo.UseShellExecute = $false
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.RedirectStandardInput = $true
        $startInfo.CreateNoWindow = $true
        $startInfo.WorkingDirectory = $env:USERPROFILE

        $process = $null
        $outTask = $null
        $errTask = $null
        $versionText = $null
        $exitCode = $null

        try {
            $process = New-Object System.Diagnostics.Process
            $process.StartInfo = $startInfo
            $null = $process.Start()
            try { $process.StandardInput.Close() } catch { Write-Verbose "Standardeingabe nicht schliessbar: $($_.Exception.Message)" }

            $outTask = $process.StandardOutput.ReadToEndAsync()
            $errTask = $process.StandardError.ReadToEndAsync()

            if ($process.WaitForExit(15000)) {
                try { $versionText = $outTask.GetAwaiter().GetResult() } catch { Write-Verbose "Standardausgabe nicht lesbar: $($_.Exception.Message)" }
                try { $null = $errTask.GetAwaiter().GetResult() } catch { Write-Verbose "Standardfehlerausgabe nicht lesbar: $($_.Exception.Message)" }
                if ($process.HasExited) {
                    try { $exitCode = $process.ExitCode } catch { Write-Verbose "ExitCode nicht lesbar: $($_.Exception.Message)" }
                }
            }
            else {
                try { $process.Kill() } catch { Write-Verbose "Kill nicht moeglich: $($_.Exception.Message)" }
                $null = $process.WaitForExit(5000)
                Write-Verbose "Engine '$candidate' hat auf den Testaufruf nicht geantwortet."
            }
        }
        catch {
            Write-Verbose "Engine '$candidate' nicht startbar: $($_.Exception.Message)"
        }
        finally {
            if ($null -ne $process) { $process.Dispose() }
        }

        if ($null -ne $exitCode -and $exitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($versionText)) {
            $versionMatch = [regex]::Match($versionText, '(\d+)\.(\d+)')
            if ($versionMatch.Success) {
                $major = [int]$versionMatch.Groups[1].Value
                $engineLabel = if ($major -ge 7) { "PowerShell $major" } else { "Windows PowerShell $major" }
                $usable += [pscustomobject]@{
                    Path = $candidate
                    Version = $versionText.Trim()
                    MajorVersion = $major
                    IsPowerShell7 = ($major -ge 7)
                    Engine = $engineLabel
                }
            }
        }
    }

    $selected = $usable | Sort-Object -Property MajorVersion -Descending | Select-Object -First 1
    $script:PreferredPowerShellCache = $selected
    return $selected
}

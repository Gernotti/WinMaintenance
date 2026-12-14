function Get-MetaHorizonRunningProcess {
    <#
    .SYNOPSIS
        Liefert laufende Prozesse aus der Meta-Horizon-Link-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Erfasst die Prozesse Client,
        OVRLibrarian, OculusClient und OculusDash sowie alle Prozesse, deren
        Programmdatei unterhalb des Spieleordners
        'Software\Software\<Anwendung>' liegt. Nur Prozesse, deren
        Programmdatei unterhalb des Installationsordners liegt (oder deren
        Pfad nicht lesbar ist), gelten als laufende Meta-Horizon-Prozesse;
        gleichnamige fremde Programme werden nicht erfasst.

    .PARAMETER InstallPath
        Installationsordner von Meta Horizon Link.

    .EXAMPLE
        Get-MetaHorizonRunningProcess -InstallPath 'C:\Program Files\Meta Horizon'

    .OUTPUTS
        System.Diagnostics.Process[].
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param(
        [string]$InstallPath = ''
    )

    $result = @()
    $seenIds = @{}
    $normalizedRoot = ([string]$InstallPath).Replace('/', '\').TrimEnd('\')
    $knownNames = @('Client', 'OVRLibrarian', 'OculusClient', 'OculusDash')
    $libraryPrefix = if ([string]::IsNullOrWhiteSpace($normalizedRoot)) {
        ''
    }
    else {
        $normalizedRoot + '\Software\Software\'
    }

    foreach ($process in @(Get-Process -ErrorAction SilentlyContinue)) {
        $processName = ''
        if ($null -ne $process.PSObject.Properties['ProcessName']) {
            $processName = [string]$process.ProcessName
        }
        $processId = 0
        if ($null -ne $process.PSObject.Properties['Id']) {
            try { $processId = [int]$process.Id } catch { $processId = 0 }
        }
        if ($seenIds.ContainsKey($processId)) { continue }

        $processPath = ''
        try {
            if ($null -ne $process.PSObject.Properties['Path'] -and -not [string]::IsNullOrWhiteSpace([string]$process.Path)) {
                $processPath = ([string]$process.Path).Replace('/', '\')
            }
        }
        catch {
            $processPath = ''
        }

        $isKnownName = $knownNames -contains $processName
        $underInstall = $false
        if (-not [string]::IsNullOrWhiteSpace($normalizedRoot) -and -not [string]::IsNullOrWhiteSpace($processPath)) {
            $underInstall = $processPath.StartsWith($normalizedRoot + '\', [StringComparison]::OrdinalIgnoreCase)
        }
        $underLibrary = $false
        if (-not [string]::IsNullOrWhiteSpace($libraryPrefix) -and -not [string]::IsNullOrWhiteSpace($processPath)) {
            $underLibrary = $processPath.StartsWith($libraryPrefix, [StringComparison]::OrdinalIgnoreCase)
        }

        $isRunningMeta = $false
        if ($isKnownName) {
            if ([string]::IsNullOrWhiteSpace($normalizedRoot) -or [string]::IsNullOrWhiteSpace($processPath) -or $underInstall) {
                $isRunningMeta = $true
            }
        }
        elseif ($underLibrary) {
            $isRunningMeta = $true
        }

        if ($isRunningMeta) {
            $result += $process
            if ($processId -ne 0) { $seenIds[$processId] = $true }
        }
    }

    return $result
}

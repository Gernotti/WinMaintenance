function Get-JavaProcess {
    <#
    .SYNOPSIS
        Ermittelt laufende Java-Prozesse der Oracle-JRE-8-Installationen.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sucht java.exe/javaw.exe ueber
        Get-CimInstance (inklusive Befehlszeile) und filtert auf Prozesse,
        deren ExecutablePath unter einem der uebergebenen JavaHome-Pfade
        liegt. So werden z. B. JDownloader-Prozesse erkannt, ohne Prozesse
        eines anderen JDK (etwa Temurin) faelschlich zu blockieren.

        Ist kein JavaHome bekannt, werden alle Java-Prozesse geliefert.
        Steht weder ExecutablePath noch CommandLine zur Verfuegung, wird der
        Prozess konservativ als relevant behandelt.

        Schlaegt Get-CimInstance fehl, wird auf Get-Process zurueckgegriffen
        (ohne Befehlszeile).

    .PARAMETER Installation
        Installationsobjekte aus Get-JavaInstallation (mindestens JavaHome).

    .EXAMPLE
        Get-JavaProcess -Installation (Get-JavaInstallation)

    .OUTPUTS
        PSCustomObject[] mit Id, Name, ExecutablePath und CommandLine.
    #>
    [CmdletBinding()]
    param(
        [object[]]$Installation
    )

    $javaHomes = @()
    foreach ($entry in @($Installation)) {
        if ($null -ne $entry -and -not [string]::IsNullOrWhiteSpace($entry.JavaHome)) {
            $javaHomes += ($entry.JavaHome.TrimEnd('\', '/'))
        }
    }

    $result = @()
    $cimProcesses = @()
    $cimAvailable = $false

    try {
        $cimProcesses = @(Get-CimInstance -ClassName Win32_Process -Filter "Name = 'java.exe' OR Name = 'javaw.exe'" -ErrorAction Stop)
        $cimAvailable = $true
    }
    catch {
        Write-Verbose "Get-CimInstance nicht verfuegbar: $($_.Exception.Message)"
    }

    if ($cimAvailable) {
        foreach ($process in $cimProcesses) {
            $executablePath = $null
            if ($process.PSObject.Properties['ExecutablePath']) {
                $executablePath = [string]$process.ExecutablePath
            }
            $commandLine = $null
            if ($process.PSObject.Properties['CommandLine']) {
                $commandLine = [string]$process.CommandLine
            }

            $matchesInstallation = $false
            if ($javaHomes.Count -eq 0) {
                $matchesInstallation = $true
            }
            elseif (-not [string]::IsNullOrWhiteSpace($executablePath)) {
                foreach ($javaHome in $javaHomes) {
                    if ($executablePath.StartsWith($javaHome, [StringComparison]::OrdinalIgnoreCase)) {
                        $matchesInstallation = $true
                        break
                    }
                }
            }
            elseif (-not [string]::IsNullOrWhiteSpace($commandLine)) {
                foreach ($javaHome in $javaHomes) {
                    if ($commandLine.IndexOf($javaHome, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        $matchesInstallation = $true
                        break
                    }
                }
            }
            else {
                # Ohne Pfad und Befehlszeile konservativ von einem
                # relevanten Java-Prozess ausgehen.
                $matchesInstallation = $true
            }

            if (-not $matchesInstallation) {
                continue
            }

            $result += [pscustomobject]@{
                Id = [int]$process.ProcessId
                Name = [string]$process.Name
                ExecutablePath = $executablePath
                CommandLine = $commandLine
            }
        }

        return $result
    }

    foreach ($name in @('java', 'javaw')) {
        foreach ($process in @(Get-Process -Name $name -ErrorAction SilentlyContinue)) {
            $executablePath = $null
            try {
                $executablePath = $process.Path
            }
            catch {
                $executablePath = $null
            }

            $matchesInstallation = $false
            if ($javaHomes.Count -eq 0 -or [string]::IsNullOrWhiteSpace($executablePath)) {
                $matchesInstallation = $true
            }
            else {
                foreach ($javaHome in $javaHomes) {
                    if ($executablePath.StartsWith($javaHome, [StringComparison]::OrdinalIgnoreCase)) {
                        $matchesInstallation = $true
                        break
                    }
                }
            }

            if (-not $matchesInstallation) {
                continue
            }

            $result += [pscustomobject]@{
                Id = $process.Id
                Name = $process.ProcessName
                ExecutablePath = $executablePath
                CommandLine = $null
            }
        }
    }

    return $result
}

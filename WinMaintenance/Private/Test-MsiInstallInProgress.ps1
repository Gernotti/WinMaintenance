function Test-MsiInstallInProgress {
    <#
    .SYNOPSIS
        Prueft, ob ein Windows-Installer-Vorgang laeuft.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Prueft den globalen Mutex
        'Global\_MSIExecute' und zusaetzlich laufende msiexec-Prozesse.
        Der Mutex ist das verbindliche Signal; die Prozesspruefung faengt
        Faelle ab, in denen der Mutex noch nicht greifbar ist. Der
        Installer-Dienst selbst laeuft als 'msiexec.exe /V' und zaehlt
        nicht als laufende Installation.

        Die Funktion veraendert keinen Systemzustand.

    .PARAMETER MutexName
        Interner Name des zu pruefenden Mutex. Standard ist der globale
        Windows-Installer-Mutex. Tests koennen einen eigenen Namen setzen.

    .OUTPUTS
        PSCustomObject mit den Eigenschaften InProgress (Boolean) und
        Reason (String).

    .EXAMPLE
        (Test-MsiInstallInProgress).InProgress
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$MutexName = 'Global\_MSIExecute'
    )

    $inProgress = $false
    $reason = ''
    $mutex = $null
    $mutexAcquired = $false

    try {
        $mutex = [System.Threading.Mutex]::OpenExisting($MutexName)
        try {
            $mutexAcquired = $mutex.WaitOne(0)
        }
        catch [System.Threading.AbandonedMutexException] {
            # Der vorherige Besitzer ist abgestuerzt; der Mutex gilt als frei.
            $mutexAcquired = $true
        }

        if (-not $mutexAcquired) {
            $inProgress = $true
            $reason = 'Windows Installer aktiv (Global\_MSIExecute).'
        }
    }
    catch [System.Threading.WaitHandleCannotBeOpenedException] {
        # Kein Mutex vorhanden: kein MSI-Vorgang.
        Write-Verbose "MSI-Mutex '$MutexName' nicht vorhanden."
    }
    catch [System.UnauthorizedAccessException] {
        $inProgress = $true
        $reason = 'Windows Installer aktiv (Global\_MSIExecute, Zugriff verweigert).'
    }
    catch {
        Write-Verbose "MSI-Mutex nicht pruefbar: $($_.Exception.Message)"
    }
    finally {
        if ($null -ne $mutex) {
            if ($mutexAcquired) {
                try {
                    $mutex.ReleaseMutex()
                }
                catch {
                    Write-Verbose "MSI-Mutex nicht freigebbar: $($_.Exception.Message)"
                }
            }
            $mutex.Dispose()
        }
    }

    if (-not $inProgress) {
        # Zusaetzlich laufende msiexec-Installationen erkennen. Der Dienst
        # selbst laeuft als 'msiexec.exe /V' und zaehlt nicht.
        $msiexecProcesses = @()
        try {
            $msiexecProcesses = @(Get-CimInstance -ClassName Win32_Process -Filter "Name = 'msiexec.exe'" -ErrorAction Stop)
        }
        catch {
            Write-Verbose "msiexec-Prozesse nicht per CIM lesbar: $($_.Exception.Message)"
            $msiexecProcesses = @(Get-Process -Name 'msiexec' -ErrorAction SilentlyContinue)
        }

        $activeInstaller = @($msiexecProcesses | Where-Object {
                $commandLine = [string]$_.CommandLine
                if ([string]::IsNullOrWhiteSpace($commandLine)) {
                    return $true
                }
                return ($commandLine -notmatch '(?i)(?:^|\s)/V(?:\s|$)')
            })

        if ($activeInstaller.Count -gt 0) {
            $inProgress = $true
            $reason = 'Windows Installer aktiv (msiexec.exe).'
        }
    }

    return [pscustomobject]@{
        InProgress = $inProgress
        Reason = $reason
    }
}

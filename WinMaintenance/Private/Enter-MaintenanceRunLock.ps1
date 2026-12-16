function Enter-MaintenanceRunLock {
    <#
    .SYNOPSIS
        Erwirbt die exklusive Lauf-Sperre fuer den eigentlichen Wartungslauf.

    .DESCRIPTION
        Oeffnet die Sperrdatei mit Schreibzugriff und FileShare.Read. Ein
        zweiter Prozess kann sie dann nicht gleichzeitig mit Schreibzugriff
        oeffnen und erhaelt Acquired = $false samt aktiver Lauf-Info. Das
        Handle bleibt bis Exit-MaintenanceRunLock offen; bei Prozessende
        gibt Windows es automatisch frei.

    .PARAMETER LockPath
        Optionaler abweichender Pfad (fuer Tests).

    .PARAMETER Mode
        Bezeichnung des Laufs fuer die Metadaten.

    .PARAMETER StartedAt
        Startzeitpunkt des Laufs.

    .PARAMETER ProcessId
        Prozess-ID des ausfuehrenden Skripts.

    .EXAMPLE
        $lock = Enter-MaintenanceRunLock -Mode 'Vollwartung'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Laufzeit-Sperre; kein Systemzustand, der eine Bestaetigung erfordert.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$LockPath = '',
        [string]$Mode = 'Vollwartung',
        [datetime]$StartedAt = (Get-Date),
        [int]$ProcessId = $PID
    )

    $path = Get-MaintenanceRunLockPath -LockPath $LockPath
    $directory = Split-Path -Parent $path
    if ($directory -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $stream = $null
    try {
        $stream = New-Object System.IO.FileStream(
            $path,
            [System.IO.FileMode]::OpenOrCreate,
            [System.IO.FileAccess]::ReadWrite,
            [System.IO.FileShare]::Read)
    }
    catch [System.IO.IOException] {
        $active = Get-MaintenanceActiveRun -LockPath $path
        if ($null -eq $active) {
            $active = [pscustomobject]@{
                LockPath = $path
                StartedAt = $null
                Elapsed = [TimeSpan]::Zero
                ElapsedText = ''
                ProcessId = 0
                Mode = $Mode
                Message = 'Eine gestartete Vollwartung ist noch aktiv.'
            }
        }
        return [pscustomobject]@{
            Acquired = $false
            Stream = $null
            LockPath = $path
            ActiveRun = $active
        }
    }
    catch [System.UnauthorizedAccessException] {
        $active = Get-MaintenanceActiveRun -LockPath $path
        if ($null -eq $active) {
            $active = [pscustomobject]@{
                LockPath = $path
                StartedAt = $null
                Elapsed = [TimeSpan]::Zero
                ElapsedText = ''
                ProcessId = 0
                Mode = $Mode
                Message = 'Eine gestartete Vollwartung ist noch aktiv.'
            }
        }
        return [pscustomobject]@{
            Acquired = $false
            Stream = $null
            LockPath = $path
            ActiveRun = $active
        }
    }

    try {
        $stream.SetLength(0)
        $json = [ordered]@{
            pid = $ProcessId
            startedAt = $StartedAt.ToString('o')
            mode = $Mode
        } | ConvertTo-Json -Depth 3
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush()
    }
    catch {
        $stream.Dispose()
        throw
    }

    return [pscustomobject]@{
        Acquired = $true
        Stream = $stream
        LockPath = $path
        ActiveRun = $null
    }
}

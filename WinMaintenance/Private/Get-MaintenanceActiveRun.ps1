function Get-MaintenanceActiveRun {
    <#
    .SYNOPSIS
        Prueft, ob ein WinMaintenance-Lauf aktiv ist.

    .DESCRIPTION
        Die Lauf-Sperre ist exklusiv geoeffnet (FileShare.Read); ein zweiter
        Prozess erkennt sie daran, dass das Oeffnen mit Schreibzugriff an der
        Freigabe scheitert. Nach einem Absturz gibt Windows das Handle frei,
        sodass keine veraltete Sperre haengen bleibt. Ist die Sperre aktiv,
        wird die Startzeit aus der Datei gelesen und eine Meldung gebildet.

    .PARAMETER LockPath
        Optionaler abweichender Pfad (fuer Tests).

    .OUTPUTS
        PSCustomObject mit LockPath, StartedAt, Elapsed, ElapsedText,
        ProcessId, Mode und Message - oder $null, wenn kein Lauf aktiv ist.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$LockPath = ''
    )

    $path = Get-MaintenanceRunLockPath -LockPath $LockPath
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        return $null
    }

    $active = $false
    $probe = $null
    try {
        $probe = New-Object System.IO.FileStream(
            $path,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::ReadWrite,
            [System.IO.FileShare]::ReadWrite)
    }
    catch [System.IO.IOException] {
        $active = $true
    }
    catch [System.UnauthorizedAccessException] {
        $active = $true
    }
    finally {
        if ($null -ne $probe) {
            $probe.Dispose()
        }
    }
    if (-not $active) {
        return $null
    }

    $text = ''
    $reader = $null
    $stream = $null
    try {
        $stream = New-Object System.IO.FileStream(
            $path,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read,
            [System.IO.FileShare]::ReadWrite)
        $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8, $true)
        $text = $reader.ReadToEnd()
    }
    catch {
        $text = ''
    }
    finally {
        if ($null -ne $reader) { $reader.Dispose() }
        elseif ($null -ne $stream) { $stream.Dispose() }
    }

    $startedAt = $null
    $processId = 0
    $mode = 'Vollwartung'
    if (-not [string]::IsNullOrWhiteSpace($text)) {
        try {
            $meta = $text | ConvertFrom-Json
            if ($null -ne $meta.PSObject.Properties['startedAt'] -and -not [string]::IsNullOrWhiteSpace([string]$meta.startedAt)) {
                $parsed = [datetime]::MinValue
                if ([datetime]::TryParse(
                        [string]$meta.startedAt,
                        [Globalization.CultureInfo]::InvariantCulture,
                        [Globalization.DateTimeStyles]::RoundtripKind,
                        [ref]$parsed)) {
                    $startedAt = $parsed
                }
            }
            if ($null -ne $meta.PSObject.Properties['pid']) { $processId = [int]$meta.pid }
            if ($null -ne $meta.PSObject.Properties['mode'] -and -not [string]::IsNullOrWhiteSpace([string]$meta.mode)) {
                $mode = [string]$meta.mode
            }
        }
        catch {
            Write-Verbose "Lauf-Sperre konnte nicht gelesen werden: $($_.Exception.Message)"
        }
    }

    $elapsed = [TimeSpan]::Zero
    $elapsedText = ''
    if ($null -ne $startedAt) {
        $elapsed = (Get-Date) - $startedAt
        if ($elapsed.TotalSeconds -lt 0) { $elapsed = [TimeSpan]::Zero }
        $elapsedText = Format-MaintenanceElapsed -Elapsed $elapsed
        $message = "Die vor $elapsedText gestartete Vollwartung ist noch aktiv."
    }
    else {
        $message = 'Eine gestartete Vollwartung ist noch aktiv.'
    }

    return [pscustomobject]@{
        LockPath = $path
        StartedAt = $startedAt
        Elapsed = $elapsed
        ElapsedText = $elapsedText
        ProcessId = $processId
        Mode = $mode
        Message = $message
    }
}

function Invoke-LibreOfficeMsiInstall {
    <#
    .SYNOPSIS
        Fuehrt ein LibreOffice-MSI still aus und liefert den Exit-Code.

    .DESCRIPTION
        Ruft msiexec.exe mit /qn /norestart auf und wartet auf das Ende.
        Bei Exit-Code 1618 (anderer Installationsvorgang) wird ueber
        Wait-MsiInstallIdle auf dessen Ende gewartet und einmal wiederholt.

    .PARAMETER MsiPath
        Pfad zur MSI-Datei.

    .OUTPUTS
        System.Int32 mit dem Exit-Code von msiexec.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$MsiPath
    )

    $runMsi = {
        param([string]$Path)
        $process = Start-Process -FilePath 'msiexec.exe' -ArgumentList @('/i', ('"' + $Path + '"'), '/qn', '/norestart') -Wait -PassThru -ErrorAction Stop
        return [int]$process.ExitCode
    }

    $exitCode = & $runMsi $MsiPath
    if ($exitCode -eq 1618 -and (Get-Command -Name 'Wait-MsiInstallIdle' -ErrorAction SilentlyContinue)) {
        if (Wait-MsiInstallIdle -TimeoutSeconds 180 -Context 'LibreOffice-Installation') {
            $exitCode = & $runMsi $MsiPath
        }
    }
    return $exitCode
}

function Get-SteamInstallation {
    <#
    .SYNOPSIS
        Ermittelt die lokale Steam-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest Pfad, ausfuehrbare Datei,
        Auto-Login-Benutzer und die laufende App-ID aus der
        Benutzerregistrierung. Liefert $null, wenn Steam nicht installiert ist.

        Im Integrationstest (WINMAINTENANCE_TEST_STEAM=1) wird nichts
        geliefert, damit der Wartungslauf kein Steam startet.

    .EXAMPLE
        Get-SteamInstallation

    .OUTPUTS
        PSCustomObject mit SteamPath, SteamExe, AutoLoginUser und RunningAppID
        oder $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    if ($env:WINMAINTENANCE_TEST_STEAM -eq '1') {
        return
    }

    $key = 'HKCU:\Software\Valve\Steam'
    $properties = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
    if ($null -eq $properties) {
        return
    }

    $steamPath = ''
    if ($null -ne $properties.PSObject.Properties['SteamPath']) {
        $steamPath = [string]$properties.SteamPath
    }

    $steamExe = ''
    if ($null -ne $properties.PSObject.Properties['SteamExe']) {
        $steamExe = [string]$properties.SteamExe
    }

    if ([string]::IsNullOrWhiteSpace($steamExe) -and -not [string]::IsNullOrWhiteSpace($steamPath)) {
        $steamExe = Join-Path ($steamPath.Replace('/', '\')) 'steam.exe'
    }
    if ([string]::IsNullOrWhiteSpace($steamPath) -and -not [string]::IsNullOrWhiteSpace($steamExe)) {
        $steamPath = Split-Path -Parent ($steamExe.Replace('/', '\'))
    }

    $steamExe = $steamExe.Replace('/', '\')
    $steamPath = $steamPath.Replace('/', '\').TrimEnd('\')
    if ([string]::IsNullOrWhiteSpace($steamExe) -or -not (Test-Path -LiteralPath $steamExe)) {
        return
    }

    $autoLoginUser = ''
    if ($null -ne $properties.PSObject.Properties['AutoLoginUser']) {
        $autoLoginUser = [string]$properties.AutoLoginUser
    }

    $runningAppId = 0
    if ($null -ne $properties.PSObject.Properties['RunningAppID']) {
        $runningAppId = [int]$properties.RunningAppID
    }

    [pscustomobject]@{
        SteamPath = $steamPath
        SteamExe = $steamExe
        AutoLoginUser = $autoLoginUser
        RunningAppID = $runningAppId
    }
}

function Get-VirtualBoxInstallation {
    <#
    .SYNOPSIS
        Ermittelt die installierte Oracle-VirtualBox-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest Version und Installations-
        verzeichnis aus der Registrierung (HKLM, 64 und 32 Bit). Fehlt der
        Eintrag, wird das Standardverzeichnis 'C:\Program Files\Oracle\
        VirtualBox' geprueft.

        Liefert $null, wenn VirtualBox nicht installiert ist oder das
        Installationsverzeichnis fehlt.

    .EXAMPLE
        Get-VirtualBoxInstallation

    .OUTPUTS
        PSCustomObject mit Version, InstallDir, VBoxManagePath und Source
        oder $null.
    #>
    [CmdletBinding()]
    param()

    # Test-Schalter fuer Integrationstests.
    if ($env:WINMAINTENANCE_TEST_VIRTUALBOX -eq '1') {
        return [pscustomobject]@{
            Version = '7.2.22'
            InstallDir = 'C:\WinMaintenanceTest\VirtualBox\'
            VBoxManagePath = 'C:\WinMaintenanceTest\VirtualBox\VBoxManage.exe'
            Source = 'Test'
        }
    }

    $registryPaths = @(
        'HKLM:\SOFTWARE\Oracle\VirtualBox',
        'HKLM:\SOFTWARE\WOW6432Node\Oracle\VirtualBox'
    )

    foreach ($registryPath in $registryPaths) {
        if (-not (Test-Path -LiteralPath $registryPath)) {
            continue
        }

        $item = Get-ItemProperty -Path $registryPath -ErrorAction SilentlyContinue
        if ($null -eq $item) {
            continue
        }

        $version = $null
        if ($item.PSObject.Properties['Version']) {
            $version = [string]$item.Version
        }

        $installDir = $null
        if ($item.PSObject.Properties['InstallDir']) {
            $installDir = [string]$item.InstallDir
        }
        if ([string]::IsNullOrWhiteSpace($installDir)) {
            $installDir = 'C:\Program Files\Oracle\VirtualBox\'
        }

        if (-not (Test-Path -LiteralPath $installDir)) {
            continue
        }

        $vboxManagePath = Join-Path $installDir 'VBoxManage.exe'
        if (-not (Test-Path -LiteralPath $vboxManagePath)) {
            $vboxManagePath = $null
        }

        # Fehlt die Version in der Registrierung, VBoxManage fragen.
        if ([string]::IsNullOrWhiteSpace($version) -and $null -ne $vboxManagePath) {
            try {
                $rawVersion = ((Get-NativeCommandOutput -FilePath $vboxManagePath -ArgumentList @('--version')) -join [Environment]::NewLine).Trim()
                if ($rawVersion -match '(\d+\.\d+\.\d+)') {
                    $version = $Matches[1]
                }
            }
            catch {
                Write-Verbose "VBoxManage --version nicht lesbar: $($_.Exception.Message)"
            }
        }

        return [pscustomobject]@{
            Version = $version
            InstallDir = $installDir
            VBoxManagePath = $vboxManagePath
            Source = $registryPath
        }
    }

    return $null
}

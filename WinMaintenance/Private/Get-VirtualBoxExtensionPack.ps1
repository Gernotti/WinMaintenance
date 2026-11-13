function Get-VirtualBoxExtensionPack {
    <#
    .SYNOPSIS
        Liest das installierte VirtualBox-Extension-Pack aus.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ruft 'VBoxManage list extpacks' auf
        und liest Name und Version des ersten Pakets.

        Liefert $null, wenn VBoxManage fehlt oder nicht arbeiten kann (z. B.
        wenn der Dienst VBoxSDS deaktiviert ist). Der Aufrufer wertet das als
        'Status unbekannt' und ueberspringt den Schritt mit Warnung.

    .PARAMETER VBoxManagePath
        Vollstaendiger Pfad zu VBoxManage.exe.

    .EXAMPLE
        Get-VirtualBoxExtensionPack -VBoxManagePath 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe'

    .OUTPUTS
        PSCustomObject mit Installed, Name und Version oder $null.
    #>
    [CmdletBinding()]
    param(
        [string]$VBoxManagePath
    )

    if ([string]::IsNullOrWhiteSpace($VBoxManagePath)) {
        return $null
    }
    if (-not (Test-Path -LiteralPath $VBoxManagePath)) {
        return $null
    }

    try {
        $output = (& $VBoxManagePath list extpacks 2>&1 | Out-String)
    }
    catch {
        return $null
    }

    $exitCode = 0
    if (Test-Path -LiteralPath variable:LASTEXITCODE) {
        $exitCode = $LASTEXITCODE
    }
    if ($exitCode -ne 0) {
        return $null
    }

    $name = $null
    $version = $null
    foreach ($line in ($output -split "`r?`n")) {
        if ($null -eq $name -and $line -match '^Pack no\.\s*\d+:\s*(.+?)\s*$') {
            $name = $Matches[1]
            continue
        }
        if ($null -ne $name -and $null -eq $version -and $line -match '^Version:\s*(\S+)') {
            $version = $Matches[1]
        }
    }

    if ([string]::IsNullOrWhiteSpace($name)) {
        return [pscustomobject]@{
            Installed = $false
            Name = $null
            Version = $null
        }
    }

    return [pscustomobject]@{
        Installed = $true
        Name = $name
        Version = $version
    }
}

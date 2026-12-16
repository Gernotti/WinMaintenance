function Get-MaintenanceRunLockPath {
    <#
    .SYNOPSIS
        Liefert den Standardpfad der Lauf-Sperre.

    .DESCRIPTION
        Die Sperre liegt im Benutzerprofil, damit Repository- und
        Deploy-Kopie denselben aktiven Lauf erkennen. Der Pfad ist kein
        Geheimnis; die Datei enthaelt nur Startzeit, Prozess-ID und Modus.

    .PARAMETER LockPath
        Optionaler abweichender Pfad (fuer Tests).

    .EXAMPLE
        Get-MaintenanceRunLockPath
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$LockPath = ''
    )

    if (-not [string]::IsNullOrWhiteSpace($LockPath)) {
        return $LockPath
    }
    return (Join-Path -Path $env:USERPROFILE -ChildPath 'WinMaintenance_active.json')
}

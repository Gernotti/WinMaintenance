function Get-MaintenanceStepElevation {
    <#
    .SYNOPSIS
        Liefert je Wartungsschritt, ob er erhoehte Rechte benoetigt.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Schluessel ist die Schritt-Id aus der
        TUI-Konfiguration; der Wert ist $true, wenn der Schritt ohne
        Administratorrechte nicht laufen kann.

        Die Angaben muessen mit 'requiresElevation' in
        TUI/TUI.State.ps1 (Get-TuiStepDefinition) uebereinstimmen;
        Tests/WinMaintenance.Elevation.Tests.ps1 prueft das.

        Wird die UAC-Erhoehung verweigert, deaktiviert das Wartungsskript alle
        Schritte mit $true und laeuft im eingeschraenkten Benutzermodus
        weiter.

    .PARAMETER MikTexSetup
        Ergebnis der MiKTeX-Setup-Erkennung. 'User' und 'NotInstalled' setzen
        den Schritt auf Benutzerkontext; 'Shared' und der konservative
        Standard 'Unknown' verlangen erhoehte Rechte.

    .EXAMPLE
        (Get-MaintenanceStepElevation)['Sfc1']

    .EXAMPLE
        (Get-MaintenanceStepElevation -MikTexSetup 'User')['MikTex']

    .OUTPUTS
        Hashtable Schritt-Id -> System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [ValidateSet('Unknown', 'NotInstalled', 'Shared', 'User')]
        [string]$MikTexSetup = 'Unknown'
    )

    $mikTexRequiresElevation = $MikTexSetup -notin @('User', 'NotInstalled')

    return @{
        'DiskCleanup' = $true
        'Sfc1' = $true
        'Dism' = $true
        'Sfc2' = $true
        'Defrag' = $true
        'Choco' = $true
        'AdditionalPrograms' = $true
        'Bloatware' = $true
        'ComponentCleanup' = $true
        'MikTex' = $mikTexRequiresElevation
        'Java' = $true
        'ArtCraft' = $true
        'Games' = $false
        'VirtualBox' = $true
        'CliTools' = $false
        'Conda' = $false
        'DevCache' = $false
        'Wsl' = $false
        'RemoteLinux' = $false
        'UserScripts' = $false
        'WinUpdate' = $true
        'Defender' = $false
        'Spybot' = $false
        'Store' = $false
    }
}

function Test-IsTrustedUninstallPath {
    <#
    .SYNOPSIS
        Prueft, ob ein Deinstallationsprogramm in einem vertrauenswuerdigen
        Verzeichnis liegt.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ein ARP-Eintrag
        ('UninstallString') kann von einem Benutzer im HKCU-Hive angelegt
        werden. Laeuft die Bloatware-Entfernung erhoeht, darf sie deshalb nur
        Programme aus maschinenweiten, nicht benutzerbeschreibbaren
        Verzeichnissen starten:

            Program Files, Program Files (x86), System32, SysWOW64

        Relative Namen werden abgelehnt, weil sie ueber die geerbte PATH-
        Variable aufgeloest wuerden. Der Aufrufer prueft zusaetzlich eine
        Sperrliste fuer Skript-Interpreter (cmd.exe, powershell.exe, ...).

    .PARAMETER Path
        Pfad aus dem Deinstallationsbefehl.

    .EXAMPLE
        Test-IsTrustedUninstallPath -Path 'C:\Program Files\Test\uninstall.exe'

    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [string]$Path
    )

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return $false
    }

    $expanded = [Environment]::ExpandEnvironmentVariables($Path)
    if (-not [IO.Path]::IsPathRooted($expanded)) {
        return $false
    }

    try {
        $fullPath = [IO.Path]::GetFullPath($expanded)
    }
    catch {
        return $false
    }

    $trustedRoots = @(
        [Environment]::GetFolderPath('ProgramFiles'),
        [Environment]::GetFolderPath('ProgramFilesX86'),
        (Join-Path $env:SystemRoot 'System32'),
        (Join-Path $env:SystemRoot 'SysWOW64')
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

    foreach ($root in $trustedRoots) {
        $rootPath = [IO.Path]::GetFullPath($root).TrimEnd('\') + '\'
        if ($fullPath.StartsWith($rootPath, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }

    return $false
}

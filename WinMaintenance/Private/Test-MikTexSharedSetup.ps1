function Test-MikTexSharedSetup {
    <#
    .SYNOPSIS
        Ermittelt, ob MiKTeX als Shared-Setup installiert ist.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. 'miktex --admin' funktioniert nur bei
        einer systemweiten (Shared-)Installation. Bei einer Benutzerinstallation
        unter '%LOCALAPPDATA%' bricht MiKTeX mit
        'option --admin only makes sense for a shared MiKTeX setup' ab.

        Zuerst entscheidet der Installationspfad: Benutzerordner gelten als
        Benutzer-Setup, '%ProgramFiles%', '%ProgramFiles(x86)%' und
        'C:\LaTeX' als Shared-Setup. Nur bei einem Pfad ausserhalb dieser
        Standardorte wird 'initexmf --report' aus demselben Verzeichnis wie
        miktex.exe ausgewertet (Zeile 'SharedSetup: yes|no'), damit im
        Normalfall kein externer MiKTeX-Prozess vor dem TUI startet. Im Zweifel
        wird der Benutzermodus angenommen, weil '--admin' dort immer falsch ist.

    .PARAMETER MikTexCommand
        Pfad oder Befehlsname des gefundenen MiKTeX-Kommandos.

    .EXAMPLE
        Test-MikTexSharedSetup -MikTexCommand 'C:\LaTeX\MiKTeX\miktex\bin\x64\miktex.exe'

    .OUTPUTS
        System.Boolean ($true = Shared-Setup).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$MikTexCommand
    )

    $mikTexPath = $null
    if (Test-Path -LiteralPath $MikTexCommand -PathType Leaf) {
        $mikTexPath = (Resolve-Path -LiteralPath $MikTexCommand).Path
    }
    else {
        $command = Get-Command -Name $MikTexCommand -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $command -and $command.CommandType -eq 'Application' -and $command.Source) {
            $mikTexPath = $command.Source
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($mikTexPath)) {
        $normalizedPath = [IO.Path]::GetFullPath($mikTexPath)
        $userRoots = @($env:LOCALAPPDATA, $env:APPDATA) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        foreach ($root in $userRoots) {
            $normalizedRoot = [IO.Path]::GetFullPath($root)
            if ($normalizedPath.StartsWith($normalizedRoot, [StringComparison]::OrdinalIgnoreCase)) {
                return $false
            }
        }

        $sharedRoots = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, 'C:\LaTeX') |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        foreach ($root in $sharedRoots) {
            $normalizedRoot = [IO.Path]::GetFullPath($root)
            if ($normalizedPath.StartsWith($normalizedRoot, [StringComparison]::OrdinalIgnoreCase)) {
                return $true
            }
        }

        # Unbekannter Installationsort: den autoritativen MiKTeX-Report lesen.
        $binDirectory = Split-Path -Parent $mikTexPath
        $initexmfPath = Join-Path $binDirectory 'initexmf.exe'
        if (Test-Path -LiteralPath $initexmfPath -PathType Leaf) {
            try {
                $report = & $initexmfPath --report 2>&1 | Out-String
                if ($report -match '(?im)^\s*SharedSetup:\s*yes\s*$') {
                    return $true
                }
                if ($report -match '(?im)^\s*SharedSetup:\s*no\s*$') {
                    return $false
                }
            }
            catch {
                Write-Verbose "MiKTeX-Report nicht lesbar: $($_.Exception.Message)"
            }
        }
    }

    # Unbekannt: Benutzermodus ist die sichere Annahme. Bei einem Shared-Setup
    # ohne --admin meldet MiKTeX einen klaren Fehler, statt falsch zu laufen.
    return $false
}

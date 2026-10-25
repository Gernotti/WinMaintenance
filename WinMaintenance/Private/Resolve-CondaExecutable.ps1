function Resolve-CondaExecutable {
    <#
    .SYNOPSIS
        Ermittelt die ausfuehrbare Conda-Datei.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sucht conda in dieser Reihenfolge:

        1. expliziter Parameter -CondaRoot
        2. Umgebungsvariable CONDA_EXE (vom Conda-Hook gesetzt)
        3. Umgebungsvariable _CONDA_ROOT
        4. conda im PATH (nur ausfuehrbare Anwendungen, keine Funktionen)
        5. bekannte Installationsorte von Anaconda/Miniconda (system- und
           benutzerweit)

        Damit funktioniert das Conda-Update auch in einer erhoehten Shell, in
        der der Conda-Hook aus dem Benutzerprofil nicht geladen wurde.

    .PARAMETER CondaRoot
        Optionaler Installationsordner von Conda, z. B.
        'C:\ProgramData\anaconda3'.

    .EXAMPLE
        Resolve-CondaExecutable

    .EXAMPLE
        Resolve-CondaExecutable -CondaRoot 'C:\ProgramData\anaconda3'

    .OUTPUTS
        String mit dem Pfad zu conda.exe (oder conda.bat) oder $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$CondaRoot
    )

    $candidates = @()

    if ($CondaRoot) {
        $candidates += (Join-Path $CondaRoot 'Scripts\conda.exe')
        $candidates += (Join-Path $CondaRoot 'condabin\conda.bat')
    }

    if ($env:CONDA_EXE) {
        $candidates += $env:CONDA_EXE
    }

    if ($env:_CONDA_ROOT) {
        $candidates += (Join-Path $env:_CONDA_ROOT 'Scripts\conda.exe')
        $candidates += (Join-Path $env:_CONDA_ROOT 'condabin\conda.bat')
    }

    $command = Get-Command -Name 'conda' -ErrorAction SilentlyContinue
    if ($command -and $command.CommandType -eq 'Application' -and $command.Source) {
        $candidates += $command.Source
    }

    $knownRoots = @(
        (Join-Path $env:ProgramData 'anaconda3')
        (Join-Path $env:ProgramData 'miniconda3')
        (Join-Path $env:USERPROFILE 'anaconda3')
        (Join-Path $env:USERPROFILE 'miniconda3')
        (Join-Path $env:LOCALAPPDATA 'anaconda3')
        (Join-Path $env:LOCALAPPDATA 'miniconda3')
    )

    foreach ($root in $knownRoots) {
        $candidates += (Join-Path $root 'Scripts\conda.exe')
        $candidates += (Join-Path $root 'condabin\conda.bat')
    }

    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }

    return $null
}

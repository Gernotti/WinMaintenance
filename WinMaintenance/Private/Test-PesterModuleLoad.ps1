function Test-PesterModuleLoad {
    <#
    .SYNOPSIS
        Prueft in einem eigenen Prozess, ob eine Pester-Version laedt.

    .DESCRIPTION
        Startet die laufende Engine als Kindprozess, laedt genau die angegebene
        Pester-Version und prueft, dass Invoke-Pester verfuegbar ist. Der eigene
        Prozess verhindert, dass eine bereits geladene aeltere Version die
        Pruefung verfaelscht.

    .PARAMETER Version
        Die zu pruefende Pester-Version.

    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [version]$Version
    )

    $exe = (Get-Process -Id $PID).Path
    $check = "if ((Get-Module Pester).Version -eq [version]'$Version' -and (Get-Command Invoke-Pester -ErrorAction SilentlyContinue)) { 'PESTER-OK' }"
    $command = "Import-Module Pester -RequiredVersion $Version -ErrorAction Stop; $check"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & $exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded 2>$null
    }
    finally {
        $ErrorActionPreference = $previousPreference
    }
    return ((@($output) -join '') -match 'PESTER-OK')
}

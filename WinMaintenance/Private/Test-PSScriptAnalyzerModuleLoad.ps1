function Test-PSScriptAnalyzerModuleLoad {
    <#
    .SYNOPSIS
        Prueft in einem eigenen Prozess, ob eine PSScriptAnalyzer-Version laedt.

    .DESCRIPTION
        Startet die laufende Engine als Kindprozess, laedt genau die angegebene
        PSScriptAnalyzer-Version und prueft, dass Invoke-ScriptAnalyzer
        verfuegbar ist. Der eigene Prozess verhindert, dass ein bereits im
        Speicher befindliches Modul die Pruefung verfaelscht.

    .PARAMETER Version
        Die zu pruefende PSScriptAnalyzer-Version.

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
    $check = "if ((Get-Module PSScriptAnalyzer).Version -eq [version]'$Version' -and (Get-Command Invoke-ScriptAnalyzer -ErrorAction SilentlyContinue)) { 'PSSCRIPTANALYZER-OK' }"
    $command = "Import-Module PSScriptAnalyzer -RequiredVersion $Version -ErrorAction Stop; $check"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & $exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded 2>$null
    }
    finally {
        $ErrorActionPreference = $previousPreference
    }
    return ((@($output) -join '') -match 'PSSCRIPTANALYZER-OK')
}

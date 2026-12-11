function Invoke-PesterModuleUpdateInOtherEngine {
    <#
    .SYNOPSIS
        Fuehrt die Pester-6-Aktualisierung in der jeweils anderen Engine aus.

    .DESCRIPTION
        Windows PowerShell 5.1 und PowerShell 7 haben getrennte Modulpfade und
        PowerShellGet-Versionen. Die Aktualisierung laeuft deshalb je Engine. Die
        andere Engine wird als Kindprozess gestartet; dort werden die beiden
        Hilfsfunktionen aus dem Modul geladen und Update-PesterModule aufgerufen.
        Der PSModulePath wird in Windows PowerShell 5.1 auf die Vorgaben von
        Machine und Benutzer zurueckgesetzt, damit keine Core-Module aus
        PowerShell 7 geladen werden.

        Ist die andere Engine nicht vorhanden, wird $null zurueckgegeben.

    .OUTPUTS
        PSCustomObject (wie Update-PesterModule) oder $null.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        $pwsh = Get-Command pwsh -ErrorAction SilentlyContinue
        if ($null -eq $pwsh) { return $null }
        $exe = $pwsh.Source
    }
    else {
        $exe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        if (-not (Test-Path -LiteralPath $exe)) { return $null }
    }

    $module = Get-Module -Name WinMaintenance | Where-Object { -not [string]::IsNullOrWhiteSpace($_.ModuleBase) } | Select-Object -First 1
    if ($null -eq $module) { return $null }
    $moduleBase = [string]$module.ModuleBase
    $helpers = @('Get-RequiredPesterVersion.ps1', 'Update-PesterModule.ps1', 'Test-PesterModuleLoad.ps1') |
        ForEach-Object { Join-Path $moduleBase ('Private\' + $_) }

    $lines = @()
    $lines += 'if ($PSVersionTable.PSEdition -eq ''Desktop'') { $documents = [Environment]::GetFolderPath(''MyDocuments''); $paths = @([Environment]::GetEnvironmentVariable(''PSModulePath'', ''Machine''), [Environment]::GetEnvironmentVariable(''PSModulePath'', ''User'')); if ($documents) { $paths += (Join-Path $documents ''WindowsPowerShell\Modules'') }; $env:PSModulePath = ($paths | Where-Object { $_ }) -join '';'' }'
    foreach ($helper in $helpers) { $lines += ". '$helper'" }
    $whatIfArgument = if ($WhatIfPreference) { ' -WhatIf' } else { '' }
    # [version] wuerde ConvertTo-Json als Objekt {Major,Minor,Build,Revision}
    # schreiben; nach ConvertFrom-Json stuende dann '@{Major=6; ...}' in der
    # Pester-Logzeile. Die Versionswerte werden deshalb vor der Serialisierung
    # zu Zeichenketten.
    $versionToText = 'if ($null -ne $result) { $result.Required = [string]$result.Required; $result.Installed = [string]$result.Installed; $result.Available = [string]$result.Available }'
    $lines += "`$result = Update-PesterModule$whatIfArgument; $versionToText; `$result | ConvertTo-Json -Compress"
    $command = $lines -join '; '
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))

    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & $exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand $encoded 2>$null
    }
    finally {
        $ErrorActionPreference = $previousPreference
    }
    $json = (@($output) | Where-Object { $_ -match '^\s*\{' } | Select-Object -Last 1)
    if ([string]::IsNullOrWhiteSpace($json)) {
        return [pscustomobject]@{
            Engine = if ($PSVersionTable.PSEdition -eq 'Desktop') { 'PowerShell 7' } else { 'Windows PowerShell 5.1' }
            Status = 'fehlgeschlagen'
            Installed = $null
            Available = $null
            Reason = 'Kindprozess hat kein Ergebnis geliefert.'
        }
    }
    return ($json | ConvertFrom-Json)
}

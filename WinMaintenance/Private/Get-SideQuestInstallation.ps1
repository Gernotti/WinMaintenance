function Get-SideQuestInstallation {
    <#
    .SYNOPSIS
        Ermittelt die installierte SideQuest-Version und den Pfad.

    .DESCRIPTION
        Liest die Uninstall-Registrierung (DisplayName beginnt mit 'SideQuest')
        und die Dateiversion von SideQuest.exe. Die Dateiversion hat Vorrang.

        Im Integrationstest (WINMAINTENANCE_TEST_GAME_LAUNCHERS=1) wird nichts
        geliefert, damit der Wartungslauf SideQuest nicht aktualisiert.

    .OUTPUTS
        PSCustomObject mit Version und InstallDir oder $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    if ($env:WINMAINTENANCE_TEST_GAME_LAUNCHERS -eq '1') {
        return
    }

    $uninstallPaths = @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $bestVersion = $null
    $installDir = ''
    foreach ($uninstallPath in $uninstallPaths) {
        foreach ($item in @(Get-ItemProperty -Path $uninstallPath -ErrorAction SilentlyContinue)) {
            if (-not $item.PSObject.Properties['DisplayName']) { continue }
            $displayName = [string]$item.DisplayName
            if ($displayName -notmatch '^SideQuest(?:\s+([0-9][0-9A-Za-z.\-]*))?$') { continue }
            $versionText = ''
            if ($item.PSObject.Properties['DisplayVersion'] -and -not [string]::IsNullOrWhiteSpace([string]$item.DisplayVersion)) {
                $versionText = [string]$item.DisplayVersion
            }
            elseif ($Matches.Count -gt 1 -and -not [string]::IsNullOrWhiteSpace($Matches[1])) {
                $versionText = [string]$Matches[1]
            }
            $parsed = $null
            if (-not [version]::TryParse(($versionText -replace '^v', ''), [ref]$parsed)) { continue }
            if ($null -eq $bestVersion -or $parsed -gt $bestVersion) {
                $bestVersion = $parsed
                if ($item.PSObject.Properties['InstallLocation'] -and -not [string]::IsNullOrWhiteSpace([string]$item.InstallLocation)) {
                    $installDir = ([string]$item.InstallLocation).TrimEnd('\')
                }
            }
        }
    }

    if ([string]::IsNullOrWhiteSpace($installDir)) {
        $defaultDir = Join-Path $env:ProgramFiles 'Hardware\VR\SideQuest'
        if (Test-Path -LiteralPath (Join-Path $defaultDir 'SideQuest.exe')) {
            $installDir = $defaultDir
        }
    }
    if ([string]::IsNullOrWhiteSpace($installDir)) { return $null }

    $exePath = Join-Path $installDir 'SideQuest.exe'
    if (Test-Path -LiteralPath $exePath) {
        try {
            $productVersion = ([string](Get-Item -LiteralPath $exePath -ErrorAction Stop).VersionInfo.ProductVersion).Trim()
            $parsedFile = $null
            if ([version]::TryParse(($productVersion -replace '^v', ''), [ref]$parsedFile)) {
                $bestVersion = $parsedFile
            }
        }
        catch {
            Write-Verbose "SideQuest-Dateiversion nicht lesbar: $($_.Exception.Message)"
        }
    }
    if ($null -eq $bestVersion) { return $null }

    return [pscustomobject]@{
        Version = $bestVersion
        InstallDir = $installDir
    }
}

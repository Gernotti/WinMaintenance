function Get-LibreOfficeInstallation {
    <#
    .SYNOPSIS
        Ermittelt die installierte LibreOffice-Version, den Pfad und die
        vorhandenen Help-Pack-Sprachen.

    .DESCRIPTION
        Liest die Uninstall-Registrierung und die Dateiversion von soffice.exe.
        Die Dateiversion hat Vorrang, weil sie die tatsaechlich installierte
        Fassung widerspiegelt. Help-Pack-Sprachen werden aus den vorhandenen
        Verzeichnissen unter help\ ermittelt; ersatzweise wird der
        Help-Pack-Eintrag in der Registrierung ausgewertet.

    .OUTPUTS
        PSCustomObject mit Version, InstallDir und HelpLanguages oder $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $uninstallPaths = @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    $mainVersion = $null
    $installDir = ''
    $helpPackNames = @()
    foreach ($uninstallPath in $uninstallPaths) {
        foreach ($item in @(Get-ItemProperty -Path $uninstallPath -ErrorAction SilentlyContinue)) {
            if (-not $item.PSObject.Properties['DisplayName']) { continue }
            $displayName = [string]$item.DisplayName
            $mainMatch = [regex]::Match($displayName, '^LibreOffice\s+([0-9]+(?:\.[0-9]+){1,3})$')
            if ($mainMatch.Success) {
                $candidateVersion = [version]$mainMatch.Groups[1].Value
                if ($null -eq $mainVersion -or $candidateVersion -gt $mainVersion) {
                    $mainVersion = $candidateVersion
                    if ($item.PSObject.Properties['InstallLocation'] -and -not [string]::IsNullOrWhiteSpace([string]$item.InstallLocation)) {
                        $installDir = ([string]$item.InstallLocation).TrimEnd('\')
                    }
                }
                continue
            }
            if ($displayName -match '^LibreOffice\s+.*Help Pack\s+\((.+)\)$') {
                $helpPackNames += $Matches[1]
            }
        }
    }

    if ([string]::IsNullOrWhiteSpace($installDir)) {
        $defaultDir = Join-Path $env:ProgramFiles 'LibreOffice'
        if (Test-Path -LiteralPath (Join-Path $defaultDir 'program\soffice.exe')) {
            $installDir = $defaultDir
        }
    }
    if ([string]::IsNullOrWhiteSpace($installDir)) {
        return $null
    }

    $sofficePath = Join-Path $installDir 'program\soffice.exe'
    if (Test-Path -LiteralPath $sofficePath) {
        $fileVersion = $null
        try {
            $fileVersion = [string](Get-Item -LiteralPath $sofficePath -ErrorAction Stop).VersionInfo.ProductVersion
        }
        catch {
            $fileVersion = ''
        }
        if (-not [string]::IsNullOrWhiteSpace($fileVersion)) {
            $parsedFileVersion = $null
            if ([version]::TryParse($fileVersion.Trim(), [ref]$parsedFileVersion)) {
                $mainVersion = $parsedFileVersion
            }
        }
    }
    if ($null -eq $mainVersion) {
        return $null
    }

    $languageMap = @{
        'German' = 'de'
        'Deutsch' = 'de'
        'English' = 'en-US'
        'Englisch' = 'en-US'
        'English (UK)' = 'en-GB'
        'French' = 'fr'
        'Französisch' = 'fr'
        'Spanish' = 'es'
        'Italian' = 'it'
        'Dutch' = 'nl'
        'Polish' = 'pl'
        'Portuguese' = 'pt'
        'Portuguese (Brazil)' = 'pt-BR'
        'Russian' = 'ru'
        'Swedish' = 'sv'
        'Danish' = 'da'
        'Finnish' = 'fi'
        'Norwegian' = 'nb'
        'Czech' = 'cs'
        'Hungarian' = 'hu'
        'Japanese' = 'ja'
        'Chinese (simplified)' = 'zh-CN'
        'Chinese (traditional)' = 'zh-TW'
    }
    $languages = @()
    $helpRoot = Join-Path $installDir 'help'
    if (Test-Path -LiteralPath $helpRoot) {
        foreach ($directory in @(Get-ChildItem -LiteralPath $helpRoot -Directory -ErrorAction SilentlyContinue)) {
            $name = [string]$directory.Name
            if ($name -match '^[a-z]{2,3}(?:-[A-Za-z]{2,4})?$') {
                $languages += $name
            }
        }
    }
    if ($languages.Count -eq 0) {
        foreach ($name in $helpPackNames) {
            if ($languageMap.ContainsKey($name)) {
                $languages += $languageMap[$name]
            }
            elseif ($name -match '^[a-z]{2,3}(?:-[A-Za-z]{2,4})?$') {
                $languages += $name
            }
        }
    }

    return [pscustomobject]@{
        Version = $mainVersion
        InstallDir = $installDir
        HelpLanguages = @($languages | Select-Object -Unique | Sort-Object)
    }
}

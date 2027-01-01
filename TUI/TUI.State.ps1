<#
.SYNOPSIS
    Reine Zustands- und Tastenlogik der TUI (ohne Konsolenausgabe).

.DESCRIPTION
    Wird von 'TUI.ps1' dot-sourced. Die Datei enthaelt bewusst keine
    Ausgabe und keine Konsolenzugriffe, damit die Logik in den Pester-Tests
    ohne Terminal geprueft werden kann.

    Alle Zuordnungen von Wartungsschritten zu ihren Unteroptionen stehen nur
    noch hier und werden ueber die Schritt-Id aufgeloest. Frueher standen die
    Zeilennummern an mehreren Stellen im Rendering und in der Tastenlogik;
    dadurch blieb nach dem Einfuegen eines Schritts eine Unteroption
    umschaltbar bzw. nicht mehr umschaltbar.
#>

function Resolve-TuiModuleManifest {
    <#
    .SYNOPSIS
        Findet das Modulmanifest der TUI im Repository- und im Bundle-Layout.

    .DESCRIPTION
        Im Repository liegt das Manifest unter '..\WinMaintenance\WinMaintenance.psd1'.
        Im Deploy-Bundle liegt der extrahierte Modulordner direkt neben 'TUI',
        das Manifest also unter '..\WinMaintenance.psd1'. Ohne diese Suche zeigte
        die TUI im Bundle die Ersatzversion 0.0.0 an.

    .PARAMETER TuiRoot
        Verzeichnis der TUI-Dateien (im Regelfall der eigene PSScriptRoot).

    .OUTPUTS
        System.String - vollstaendiger Pfad des Manifests oder $null.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$TuiRoot
    )

    $candidates = @(
        (Join-Path $TuiRoot '..\WinMaintenance\WinMaintenance.psd1'),
        (Join-Path $TuiRoot '..\WinMaintenance.psd1')
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    return $null
}

function Get-TuiBuildSuffix {
    <#
    .SYNOPSIS
        Liefert die Build-Kennung der TUI-Variante.

    .DESCRIPTION
        Im Deploy-Bundle liegt das Modulmanifest im Ordner '.module'; dort
        lautet die Anzeige 'sf' (Single-File). Im Repository liegt es unter
        'WinMaintenance' und die Kennung bleibt leer. Die ModuleVersion selbst
        bleibt unveraendert, weil sie ein gueltiger System.Version-Wert sein
        muss.

    .PARAMETER ModuleManifest
        Aufgeloester Pfad des Modulmanifests (siehe
        Resolve-TuiModuleManifest).

    .OUTPUTS
        System.String - 'sf' im Bundle, sonst ein leerer String.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ModuleManifest
    )

    $moduleRoot = Split-Path -Parent $ModuleManifest
    if ([string]::IsNullOrWhiteSpace($moduleRoot)) {
        return ''
    }
    $leaf = Split-Path -Leaf ($moduleRoot.TrimEnd([char[]]@('\', '/')))
    if ($leaf -eq '.module') {
        return 'sf'
    }
    return ''
}

function Get-TuiStepDefinition {
    <#
    .SYNOPSIS
        Liefert die Standardliste der Wartungsschritte fuer die TUI.

    .DESCRIPTION
        Jeder Schritt ist eine Hashtable mit Id, Name, Gruppe, Enabled und
        Timeout in Minuten. Die Reihenfolge entspricht der Anzeige und der
        Nummerierung in der TUI; sie legt nicht die Ausfuehrungsreihenfolge
        des Hauptskripts fest.

    .EXAMPLE
        $steps = Get-TuiStepDefinition
    #>
    [CmdletBinding()]
    [OutputType([hashtable[]])]
    param()

    return @(
        @{ id = 'Sfc1'; name = 'SFC ScanNow'; group = 'Reparatur'; enabled = $true; requiresElevation = $true; timeout = 6 },
        @{ id = 'Choco'; name = 'Chocolatey Upgrade'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 11 },
        @{ id = 'AdditionalPrograms'; name = 'Zusatzprogramme aktualisieren'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 30 },
        @{ id = 'Bloatware'; name = 'Bloatware deinstallieren'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 0 },
        @{ id = 'Java'; name = 'Java-Updates'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 7 },
        @{ id = 'MikTex'; name = 'MiKTeX/LaTeX Update'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 15 },
        @{ id = 'ArtCraft'; name = 'ArtCraft-Apps aktualisieren'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 25 },
        @{ id = 'Games'; name = 'Spiele aktualisieren'; group = 'Updates'; enabled = $true; requiresElevation = $false; timeout = 29 },
        @{ id = 'Conda'; name = 'Conda Update (Python)'; group = 'Updates'; enabled = $true; requiresElevation = $false; timeout = 7 },
        @{ id = 'CliTools'; name = 'CLI-Tools aktualisieren'; group = 'Updates'; enabled = $true; requiresElevation = $false; timeout = 8 },
        @{ id = 'DiskCleanup'; name = 'Datentraegerbereinigung'; group = 'Bereinigung'; enabled = $true; requiresElevation = $true; timeout = 11 },
        @{ id = 'ComponentCleanup'; name = 'DISM WinSxS-Bereinigung'; group = 'Reparatur'; enabled = $false; requiresElevation = $true; timeout = 41 },
        @{ id = 'LinuxSystems'; name = 'Linux-Systeme aktualisieren'; group = 'Updates'; enabled = $true; requiresElevation = $false; timeout = 33 },
        @{ id = 'Defrag'; name = 'Defragmentierung'; group = 'Reparatur'; enabled = $true; requiresElevation = $true; timeout = 15 },
        @{ id = 'AvDefinitions'; name = 'AV- und Spyware-Definitionen'; group = 'Sicherheit'; enabled = $true; requiresElevation = $false; timeout = 11; defaultTimeout = 11; scanBonus = 35 },
        @{ id = 'Store'; name = 'Microsoft Store Updates'; group = 'Updates'; enabled = $true; requiresElevation = $false; timeout = 4 },
        @{ id = 'WinUpdate'; name = 'Windows Update'; group = 'Updates'; enabled = $true; requiresElevation = $true; timeout = 12 },
        @{ id = 'UserScripts'; name = 'Benutzereigene Skripte'; group = 'Bereinigung'; enabled = $false; requiresElevation = $false; timeout = 0 }
    )
}

function Get-TuiOptionDefinition {
    <#
    .SYNOPSIS
        Liefert die Unteroptionen mit ihrer Zuordnung zu Wartungsschritten.

    .DESCRIPTION
        Jede Unteroption nennt die Schritt-Id, das Zustandsfeld, das
        umgeschaltet wird, und den Anzeigetext. Die Zeilennummer im Menue wird
        daraus berechnet und nicht mehr fest verdrahtet.

    .EXAMPLE
        Get-TuiOptionDefinition | Where-Object StepId -eq 'AvDefinitions'
    #>
    [CmdletBinding()]
    param()

    return @(
        @{ StepId = 'Sfc1'; Flag = 'dismRestoreHealth'; Label = 'DISM RestoreHealth'; Gated = $false; RequiresAvailable = $true; RequiresElevation = $true },
        @{ StepId = 'DiskCleanup'; Flag = 'cleanupOldLogs'; Label = 'Alte WinMaintenance-Logs löschen'; Gated = $false; RequiresElevation = $false },
        @{ StepId = 'Bloatware'; Flag = 'bloatAutostart'; Label = 'Bloatware-Autostarts deaktivieren'; Gated = $false; RequiresElevation = $true; Children = @('bloatwareJavaAutoUpdater', 'bloatwareJackettService') },
        @{ StepId = 'Java'; Flag = 'javaStop'; Label = 'Java zum Updaten forciert beenden'; Gated = $true; RequiresElevation = $false },
        @{ StepId = 'Conda'; Flag = 'condaAllEnvironments'; Label = 'Alle Environments vollstaendig aktualisieren'; Gated = $true; RequiresElevation = $false },
        @{ StepId = 'WinUpdate'; Flag = 'winUpdateCache'; Label = 'Update-Cache vorher sicher leeren'; Gated = $false; RequiresElevation = $true },
        @{ StepId = 'AvDefinitions'; Flag = 'avSystemScan'; Label = 'Systemscan durchführen'; Gated = $true; RequiresElevation = $true; Children = @('defenderQuickScan', 'spybotScan'); MasterFlag = 'avSystemScan' },
        @{ StepId = 'Store'; Flag = 'storeExt'; Label = 'Store-fremde Apps (z.B. KeePassXC) mit aktualisieren'; Gated = $true; RequiresElevation = $false },
        @{ StepId = 'LinuxSystems'; Flag = 'remoteLinuxRebootForce'; Label = 'Neustart Remote-Geräte'; Gated = $true; RequiresElevation = $false }
    )
}

function Get-TuiDefaultCustomCleanupDirectory {
    <#
    .SYNOPSIS
        Liefert den initialen Pfad der benutzerdefinierten Verzeichnisse.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    return '%USERPROFILE%\Documents\temp\'
}

function New-TuiCustomDirectoryEntry {
    <#
    .SYNOPSIS
        Erzeugt einen Eintrag der benutzerdefinierten Verzeichnisliste.

    .DESCRIPTION
        Ein Eintrag bündelt den Pfad und den Schalter 'emptyOnly':
        $false loescht samt Inhalt, $true nur, wenn das Verzeichnis leer ist
        oder nur Verzeichnisverwaltungsdateien enthaelt.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur ein Datenobjekt im Speicher.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Path = '',

        [bool]$EmptyOnly = $false
    )

    return [pscustomobject]@{
        path = $Path
        emptyOnly = $EmptyOnly
    }
}

function New-TuiUserScriptEntry {
    <#
    .SYNOPSIS
        Erzeugt einen Eintrag der benutzereigenen Skriptliste.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur ein Datenobjekt im Speicher.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Name = '',

        [string]$Path = '',

        [bool]$Admin = $false,

        [bool]$Enabled = $true,

        [string]$Parameters = ''
    )

    return [pscustomobject]@{
        name = $Name
        path = $Path
        admin = $Admin
        enabled = $Enabled
        parameters = $Parameters
    }
}

function Get-TuiDefaultUserScriptList {
    <#
    .SYNOPSIS
        Liefert die initiale Liste der benutzereigenen Skripte.
    #>
    [CmdletBinding()]
    [OutputType([object[]])]
    param()

    return @(
        New-TuiUserScriptEntry -Name 'StartMenüCleaner' `
            -Path '%USERPROFILE%\Documents\QuellCode\OpenCode_default\StartMenüCleaner\Skripte\startmenu.ps1' `
            -Admin $true -Enabled $true -Parameters '-Repair -Backup'
    )
}

function Test-TuiCustomDirectoryEntry {
    <#
    .SYNOPSIS
        Prueft einen Eintrag der benutzerdefinierten Verzeichnisse.

    .OUTPUTS
        PSCustomObject mit Valid, Normalized, Expanded, Key und Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyString()]
        [string]$Text = ''
    )

    $result = [pscustomobject]@{
        Valid = $false
        Normalized = ''
        Expanded = ''
        Key = ''
        Reason = ''
    }

    $rawText = [string]$Text
    if (-not [string]::IsNullOrWhiteSpace($rawText)) {
        $rawText = $rawText.Trim()
        if ($rawText.Length -ge 2 -and $rawText.StartsWith('"') -and $rawText.EndsWith('"')) {
            $rawText = $rawText.Substring(1, $rawText.Length - 2).Trim()
        }
    }
    $result.Normalized = $rawText
    if ([string]::IsNullOrWhiteSpace($rawText)) {
        $result.Reason = 'leerer Pfad'
        return $result
    }
    if ($rawText -match '[*?]') {
        $result.Reason = 'Platzhalter sind nicht erlaubt'
        return $result
    }
    $expanded = [Environment]::ExpandEnvironmentVariables($rawText)
    if ($expanded -match '%[^%]+%') {
        $result.Reason = 'unbekannte Umgebungsvariable'
        return $result
    }
    if ($expanded -notmatch '^[A-Za-z]:[\\/]') {
        $result.Reason = 'kein absoluter lokaler Laufwerkspfad'
        return $result
    }
    try {
        $fullPath = [IO.Path]::GetFullPath($expanded).TrimEnd('\')
    }
    catch {
        $result.Reason = 'Pfad nicht aufloesbar'
        return $result
    }
    if ($fullPath -match '^[A-Za-z]:$' -or $fullPath -match '^[A-Za-z]:\\+$') {
        $result.Reason = 'Laufwerkswurzel ist nicht erlaubt'
        return $result
    }

    $testTarget = {
        param([string]$Candidate, [string]$Root, [switch]$IncludeChildren)
        if ([string]::IsNullOrWhiteSpace($Root)) { return $false }
        $normalizedRoot = ''
        try { $normalizedRoot = [IO.Path]::GetFullPath($Root).TrimEnd('\') } catch { return $false }
        if ([string]::IsNullOrWhiteSpace($normalizedRoot)) { return $false }
        if ([string]::Equals($Candidate, $normalizedRoot, [StringComparison]::OrdinalIgnoreCase)) { return $true }
        $candidatePrefix = $Candidate + '\'
        $rootPrefix = $normalizedRoot + '\'
        if ($Candidate.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            if ($IncludeChildren) { return $true }
            return $false
        }
        if ($normalizedRoot.StartsWith($candidatePrefix, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
        return $false
    }

    $criticalRoots = @(
        $env:SystemRoot,
        $env:ProgramFiles,
        ${env:ProgramFiles(x86)},
        $env:ProgramData
    )
    foreach ($root in $criticalRoots) {
        if (& $testTarget $fullPath $root -IncludeChildren) {
            $result.Reason = 'geschuetzter System- oder Programmbereich'
            return $result
        }
    }

    $sensitiveRoots = @(
        $env:USERPROFILE,
        [Environment]::GetFolderPath('MyDocuments'),
        [Environment]::GetFolderPath('Desktop'),
        [Environment]::GetFolderPath('UserProfile'),
        (Join-Path $env:USERPROFILE 'Downloads'),
        (Join-Path $env:USERPROFILE 'Documents'),
        (Join-Path $env:USERPROFILE 'Desktop'),
        $env:APPDATA,
        $env:LOCALAPPDATA,
        $env:TEMP,
        $env:TMP
    )
    try {
        $currentDirectory = (Get-Location).ProviderPath
        if (-not [string]::IsNullOrWhiteSpace($currentDirectory)) { $sensitiveRoots += $currentDirectory }
    }
    catch {
        Write-Verbose "Aktuelles Verzeichnis nicht ermittelbar: $($_.Exception.Message)"
    }
    foreach ($root in $sensitiveRoots) {
        if (& $testTarget $fullPath $root) {
            $result.Reason = 'geschuetzter Benutzer- oder Arbeitsbereich'
            return $result
        }
    }

    $result.Valid = $true
    $result.Expanded = $fullPath
    $result.Key = $fullPath.ToLowerInvariant()
    return $result
}

function ConvertTo-TuiCustomDirectoryList {
    <#
    .SYNOPSIS
        Bereinigt und prueft die Zeilen der Verzeichnisliste.

    .OUTPUTS
        PSCustomObject mit Valid, Directories und Error.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string[]]$Lines = @(),

        [bool[]]$EmptyOnly = @()
    )

    $directories = @()
    $seen = @{}
    $lineNumber = 0
    foreach ($line in @($Lines)) {
        $lineNumber++
        if ([string]::IsNullOrWhiteSpace([string]$line)) { continue }
        $check = Test-TuiCustomDirectoryEntry -Text ([string]$line)
        if (-not $check.Valid) {
            return [pscustomobject]@{
                Valid = $false
                Directories = @()
                Error = "Zeile $lineNumber`: $($check.Reason)"
            }
        }
        if ($seen.ContainsKey($check.Key)) { continue }
        $seen[$check.Key] = $true
        $emptyOnlyFlag = $false
        if ($lineNumber -le @($EmptyOnly).Count) { $emptyOnlyFlag = [bool]@($EmptyOnly)[$lineNumber - 1] }
        $directories += New-TuiCustomDirectoryEntry -Path $check.Normalized -EmptyOnly $emptyOnlyFlag
    }
    return [pscustomobject]@{ Valid = $true; Directories = @($directories); Error = '' }
}

function Format-TuiUserScriptLine {
    <#
    .SYNOPSIS
        Formatiert einen Skripteintrag fuer den Listeneditor.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        $Script
    )

    $adminText = if ([bool]$Script.admin) { 'ja' } else { 'nein' }
    $parameterText = ''
    if ($Script.PSObject.Properties.Name -contains 'parameters') { $parameterText = [string]$Script.parameters }
    return ("{0} | {1} | {2} | {3}" -f [string]$Script.name, [string]$Script.path, $adminText, $parameterText)
}

function ConvertTo-TuiUserScriptParameterList {
    <#
    .SYNOPSIS
        Zerlegt und prueft die Parameterzeichenkette eines Skripts.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyString()]
        [string]$Text = ''
    )

    $result = [pscustomobject]@{ Valid = $true; Arguments = @(); Error = '' }
    if ([string]::IsNullOrWhiteSpace($Text)) { return $result }

    $arguments = New-Object System.Collections.Generic.List[string]
    $current = New-Object System.Text.StringBuilder
    $inQuotes = $false
    $hasToken = $false
    $backslashes = 0
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $character = $Text[$i]
        if ($character -eq '\') { $backslashes++; continue }
        if ($character -eq '"') {
            if ($backslashes -gt 0) {
                $null = $current.Append('\' * [Math]::Floor($backslashes / 2))
                if (($backslashes % 2) -eq 1) { $null = $current.Append('"') } else { $inQuotes = -not $inQuotes }
            }
            else { $inQuotes = -not $inQuotes }
            $backslashes = 0
            $hasToken = $true
            continue
        }
        if ([char]::IsWhiteSpace($character) -and -not $inQuotes) {
            if ($backslashes -gt 0) { $null = $current.Append('\' * $backslashes); $backslashes = 0 }
            if ($hasToken) {
                $arguments.Add($current.ToString())
                $null = $current.Clear()
                $hasToken = $false
            }
            continue
        }
        if ($backslashes -gt 0) { $null = $current.Append('\' * $backslashes); $backslashes = 0 }
        $null = $current.Append($character)
        $hasToken = $true
    }
    if ($inQuotes) {
        $result.Valid = $false
        $result.Error = 'Anfuehrungszeichen in den Parametern nicht geschlossen'
        return $result
    }
    if ($backslashes -gt 0) { $null = $current.Append('\' * $backslashes); $hasToken = $true }
    if ($hasToken) { $arguments.Add($current.ToString()) }
    $result.Arguments = @($arguments.ToArray())
    return $result
}

function ConvertTo-TuiUserScriptList {
    <#
    .SYNOPSIS
        Prueft die Zeilen des Skriptlisteneditors.

    .OUTPUTS
        PSCustomObject mit Valid, Scripts und Error.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string[]]$Lines = @(),

        [object[]]$ExistingScripts = @()
    )

    $existingEnabled = @{}
    foreach ($existing in @($ExistingScripts)) {
        if ($null -eq $existing) { continue }
        $checkExisting = Test-TuiUserScriptPath -Path ([string]$existing.path) -AllowMissing
        if ($checkExisting.Valid) {
            $existingEnabled[$checkExisting.Key] = [bool]$existing.enabled
        }
    }

    $scripts = @()
    $seen = @{}
    $lineNumber = 0
    foreach ($line in @($Lines)) {
        $lineNumber++
        if ([string]::IsNullOrWhiteSpace([string]$line)) { continue }
        $parts = @(([string]$line) -split '\|', 4)
        if ($parts.Count -lt 3) {
            return [pscustomobject]@{ Valid = $false; Scripts = @(); Error = "Zeile $lineNumber`: Format Name | Pfad | Admin (ja/nein) | Parameter erwartet" }
        }
        $name = ([string]$parts[0]).Trim()
        $pathText = ([string]$parts[1]).Trim()
        $adminText = ([string]$parts[2]).Trim()
        $parameterText = ''
        if ($parts.Count -ge 4) { $parameterText = ([string]$parts[3]).Trim() }
        if ([string]::IsNullOrWhiteSpace($name)) {
            return [pscustomobject]@{ Valid = $false; Scripts = @(); Error = "Zeile $lineNumber`: Name fehlt" }
        }
        $admin = $false
        if ($adminText -ieq 'ja') { $admin = $true }
        elseif ($adminText -ine 'nein') {
            return [pscustomobject]@{ Valid = $false; Scripts = @(); Error = "Zeile $lineNumber`: Admin muss ja oder nein sein" }
        }
        $parameterCheck = ConvertTo-TuiUserScriptParameterList -Text $parameterText
        if (-not $parameterCheck.Valid) {
            return [pscustomobject]@{ Valid = $false; Scripts = @(); Error = "Zeile $lineNumber`: $($parameterCheck.Error)" }
        }
        $check = Test-TuiUserScriptPath -Path $pathText
        if (-not $check.Valid) {
            return [pscustomobject]@{ Valid = $false; Scripts = @(); Error = "Zeile $lineNumber`: $($check.Reason)" }
        }
        if ($seen.ContainsKey($check.Key)) { continue }
        $seen[$check.Key] = $true
        $enabled = $true
        if ($existingEnabled.ContainsKey($check.Key)) { $enabled = [bool]$existingEnabled[$check.Key] }
        $scripts += New-TuiUserScriptEntry -Name $name -Path $check.Normalized -Admin $admin -Enabled $enabled -Parameters $parameterText
    }
    return [pscustomobject]@{ Valid = $true; Scripts = @($scripts); Error = '' }
}

function Test-TuiUserScriptPath {
    <#
    .SYNOPSIS
        Prueft einen Skriptpfad fuer die TUI-Konfiguration.

    .OUTPUTS
        PSCustomObject mit Valid, Normalized, Key und Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyString()]
        [string]$Path = '',

        [switch]$AllowMissing
    )

    $result = [pscustomobject]@{ Valid = $false; Normalized = ''; Key = ''; Reason = '' }
    $rawText = [string]$Path
    if (-not [string]::IsNullOrWhiteSpace($rawText)) {
        $rawText = $rawText.Trim()
        if ($rawText.Length -ge 2 -and $rawText.StartsWith('"') -and $rawText.EndsWith('"')) {
            $rawText = $rawText.Substring(1, $rawText.Length - 2).Trim()
        }
    }
    $result.Normalized = $rawText
    if ([string]::IsNullOrWhiteSpace($rawText)) {
        $result.Reason = 'Pfad fehlt'
        return $result
    }
    if ($rawText -match '[*?]') {
        $result.Reason = 'Platzhalter sind nicht erlaubt'
        return $result
    }
    $expanded = [Environment]::ExpandEnvironmentVariables($rawText)
    if ($expanded -match '%[^%]+%') {
        $result.Reason = 'unbekannte Umgebungsvariable'
        return $result
    }
    if ($expanded -notmatch '^[A-Za-z]:[\\/]') {
        $result.Reason = 'kein absoluter lokaler Laufwerkspfad'
        return $result
    }
    try {
        $fullPath = [IO.Path]::GetFullPath($expanded)
    }
    catch {
        $result.Reason = 'Pfad nicht aufloesbar'
        return $result
    }
    $extension = [IO.Path]::GetExtension($fullPath).ToLowerInvariant()
    if ($extension -notin @('.ps1', '.cmd', '.bat', '.vbs', '.vbe', '.js', '.jse', '.wsf', '.wsh')) {
        $result.Reason = "nicht unterstuetzte Dateiendung '$extension'"
        return $result
    }
    if (-not $AllowMissing) {
        if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
            $result.Reason = 'Datei nicht vorhanden'
            return $result
        }
        $item = Get-Item -LiteralPath $fullPath -Force -ErrorAction SilentlyContinue
        if ($null -eq $item -or $item -isnot [IO.FileInfo]) {
            $result.Reason = 'keine regulaere Datei'
            return $result
        }
        if ([bool]($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $result.Reason = 'Verknuepfung ist nicht erlaubt'
            return $result
        }
    }
    $result.Valid = $true
    $result.Key = $fullPath.ToLowerInvariant()
    return $result
}

function Open-TuiUserScriptEditor {
    <#
    .SYNOPSIS
        Oeffnet den Editor fuer die Liste der benutzereigenen Skripte.
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    $lines = @()
    foreach ($script in @($State.userScripts)) {
        if ($null -ne $script) { $lines += Format-TuiUserScriptLine -Script $script }
    }
    if ($lines.Count -eq 0) { $lines = @('') }
    $State.editor = @{
        Kind = 'UserScriptList'
        StepId = [string]$State.detailStep
        Lines = @($lines)
        CursorLine = 0
        CursorColumn = 0
        Error = ''
    }
    return $true
}

function Complete-TuiUserScriptEditor {
    <#
    .SYNOPSIS
        Uebernimmt die bearbeitete Skriptliste in den TUI-Zustand.
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    if ($null -eq $State.editor) { return $false }
    $editor = $State.editor
    $converted = ConvertTo-TuiUserScriptList -Lines @($editor.Lines) -ExistingScripts @($State.userScripts)
    if (-not $converted.Valid) {
        $editor.Error = [string]$converted.Error
        return $false
    }
    $State.userScripts = @($converted.Scripts)
    $State.editor = $null
    Update-TuiDependency -State $State
    return $true
}

function Open-TuiDirectoryEditor {
    <#
    .SYNOPSIS
        Oeffnet den Editor fuer die Verzeichnisliste der aktuellen Detailseite.
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    $descriptor = Get-TuiDetailOptionDescriptor -State $State -StepId ([string]$State.detailStep) -Index ([int]$State.detailCursor)
    if ($null -eq $descriptor -or [string]::IsNullOrWhiteSpace([string]$descriptor.Editor)) { return $false }
    if ([string]$descriptor.Editor -eq 'UserScriptList') {
        return (Open-TuiUserScriptEditor -State $State)
    }
    $lines = @()
    $emptyOnlyFlags = @()
    foreach ($entry in @($State[$descriptor.ListFlag])) {
        if ($null -eq $entry) { continue }
        if ($entry -is [string]) {
            $lines += [string]$entry
            $emptyOnlyFlags += $false
        }
        else {
            $lines += [string]$entry.path
            $emptyOnlyFlags += [bool]$entry.emptyOnly
        }
    }
    if ($lines.Count -eq 0) {
        $lines = @('')
        $emptyOnlyFlags = @($false)
    }
    $State.editor = @{
        Kind = 'DirectoryList'
        StepId = [string]$State.detailStep
        Flag = [string]$descriptor.ListFlag
        EnabledFlag = [string]$descriptor.Flag
        Index = [int]$State.detailCursor
        Lines = @($lines)
        EmptyOnly = @($emptyOnlyFlags)
        CursorLine = 0
        CursorColumn = 0
        Error = ''
    }
    return $true
}

function Complete-TuiDirectoryEditor {
    <#
    .SYNOPSIS
        Uebernimmt die bearbeitete Verzeichnisliste in den TUI-Zustand.

    .OUTPUTS
        System.Boolean; bei Gueltigkeit wird der Editor geschlossen.
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    if ($null -eq $State.editor) { return $false }
    $editor = $State.editor
    if ([string]$editor.Kind -eq 'UserScriptList') {
        return (Complete-TuiUserScriptEditor -State $State)
    }
    $editorEmptyOnly = if ($editor.ContainsKey('EmptyOnly')) { @($editor.EmptyOnly) } else { @() }
    $converted = ConvertTo-TuiCustomDirectoryList -Lines @($editor.Lines) -EmptyOnly @($editorEmptyOnly)
    if (-not $converted.Valid) {
        $editor.Error = [string]$converted.Error
        return $false
    }
    $wasEmpty = (@($State[$editor.Flag]).Count -eq 0)
    $State[$editor.Flag] = @($converted.Directories)
    if (@($converted.Directories).Count -eq 0) {
        $State[$editor.EnabledFlag] = $false
    }
    elseif ($wasEmpty) {
        $State[$editor.EnabledFlag] = $true
    }
    $State.editor = $null
    Update-TuiDependency -State $State
    return $true
}

function Invoke-TuiEditorKey {
    <#
    .SYNOPSIS
        Verarbeitet eine Taste im Verzeichnislisten-Editor.

    .DESCRIPTION
        Liefert 'weiter', 'editor-apply' oder 'editor-cancel'.
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [System.ConsoleKeyInfo]$Key
    )

    if ($null -eq $State.editor) { return 'weiter' }
    $editor = $State.editor

    if ($Key.Key -eq 'Escape' -or ($Key.Key -eq 'C' -and ($Key.Modifiers -band [ConsoleModifiers]::Control))) {
        $State.editor = $null
        return 'editor-cancel'
    }
    if ($Key.Key -eq 'F2') {
        if (Complete-TuiDirectoryEditor -State $State) { return 'editor-apply' }
        return 'weiter'
    }
    if ($Key.Key -eq 'F3') {
        $lines = @($editor.Lines | ForEach-Object { [string]$_ })
        if ($lines.Count -eq 0) { $lines = @('') }
        $existingFlags = if ($editor.ContainsKey('EmptyOnly')) { @($editor.EmptyOnly) } else { @() }
        $flags = @()
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $flag = $false
            if ($i -lt $existingFlags.Count) { $flag = [bool]$existingFlags[$i] }
            $flags += $flag
        }
        $line = [Math]::Max(0, [Math]::Min([int]$editor.CursorLine, $lines.Count - 1))
        $flags[$line] = -not $flags[$line]
        $editor.Lines = @($lines)
        $editor.EmptyOnly = @($flags)
        return 'weiter'
    }

    $lines = @($editor.Lines | ForEach-Object { [string]$_ })
    if ($lines.Count -eq 0) { $lines = @('') }
    $existingFlags = if ($editor.ContainsKey('EmptyOnly')) { @($editor.EmptyOnly) } else { @() }
    $flags = @()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $flag = $false
        if ($i -lt $existingFlags.Count) { $flag = [bool]$existingFlags[$i] }
        $flags += $flag
    }
    $line = [Math]::Max(0, [Math]::Min([int]$editor.CursorLine, $lines.Count - 1))
    $column = [Math]::Max(0, [Math]::Min([int]$editor.CursorColumn, $lines[$line].Length))
    $mutated = $false

    switch ($Key.Key) {
        'UpArrow' {
            if ($line -gt 0) { $line-- }
        }
        'DownArrow' {
            if ($line -lt ($lines.Count - 1)) { $line++ }
        }
        'PageUp' {
            $line = [Math]::Max(0, $line - 10)
        }
        'PageDown' {
            $line = [Math]::Min($lines.Count - 1, $line + 10)
        }
        'LeftArrow' {
            if ($column -gt 0) { $column-- }
            elseif ($line -gt 0) { $line--; $column = $lines[$line].Length }
        }
        'RightArrow' {
            if ($column -lt $lines[$line].Length) { $column++ }
            elseif ($line -lt ($lines.Count - 1)) { $line++; $column = 0 }
        }
        'Home' {
            $column = 0
        }
        'End' {
            $column = $lines[$line].Length
        }
        'Enter' {
            $before = $lines[$line].Substring(0, $column)
            $after = $lines[$line].Substring($column)
            $newLines = @()
            $newFlags = @()
            for ($i = 0; $i -lt $lines.Count; $i++) {
                if ($i -eq $line) {
                    $newLines += $before
                    $newFlags += $flags[$i]
                    $newLines += $after
                    $newFlags += $flags[$i]
                }
                else {
                    $newLines += $lines[$i]
                    $newFlags += $flags[$i]
                }
            }
            $lines = @($newLines)
            $flags = @($newFlags)
            $line++
            $column = 0
            $mutated = $true
        }
        'Backspace' {
            if ($column -gt 0) {
                $lines[$line] = $lines[$line].Remove($column - 1, 1)
                $column--
                $mutated = $true
            }
            elseif ($line -gt 0) {
                $column = $lines[$line - 1].Length
                $lines[$line - 1] = $lines[$line - 1] + $lines[$line]
                $newLines = @()
                $newFlags = @()
                for ($i = 0; $i -lt $lines.Count; $i++) {
                    if ($i -ne $line) {
                        $newLines += $lines[$i]
                        $newFlags += $flags[$i]
                    }
                }
                $lines = @($newLines)
                $flags = @($newFlags)
                $line--
                $mutated = $true
            }
        }
        'Delete' {
            if ($column -lt $lines[$line].Length) {
                $lines[$line] = $lines[$line].Remove($column, 1)
                $mutated = $true
            }
            elseif ($line -lt ($lines.Count - 1)) {
                $lines[$line] = $lines[$line] + $lines[$line + 1]
                $newLines = @()
                $newFlags = @()
                for ($i = 0; $i -lt $lines.Count; $i++) {
                    if ($i -ne ($line + 1)) {
                        $newLines += $lines[$i]
                        $newFlags += $flags[$i]
                    }
                }
                $lines = @($newLines)
                $flags = @($newFlags)
                $mutated = $true
            }
        }
        'V' {
            if ($Key.Modifiers -band [ConsoleModifiers]::Control) {
                $clipboard = ''
                try { $clipboard = [string](Get-Clipboard -Raw -ErrorAction Stop) } catch { $clipboard = '' }
                if (-not [string]::IsNullOrEmpty($clipboard)) {
                    $clipboard = $clipboard -replace "`r`n", "`n"
                    $clipboard = $clipboard -replace "`r", "`n"
                    $parts = @($clipboard -split "`n")
                    $before = $lines[$line].Substring(0, $column)
                    $after = $lines[$line].Substring($column)
                    $inserted = @()
                    $insertedFlags = @()
                    for ($i = 0; $i -lt $parts.Count; $i++) {
                        $part = [string]$parts[$i]
                        if ($i -eq 0) { $part = $before + $part }
                        if ($i -eq ($parts.Count - 1)) { $part = $part + $after }
                        $inserted += $part
                        if ($i -eq 0) { $insertedFlags += $flags[$line] } else { $insertedFlags += $false }
                    }
                    $newLines = @()
                    $newFlags = @()
                    for ($i = 0; $i -lt $lines.Count; $i++) {
                        if ($i -eq $line) {
                            $newLines += $inserted
                            $newFlags += $insertedFlags
                        }
                        else {
                            $newLines += $lines[$i]
                            $newFlags += $flags[$i]
                        }
                    }
                    $lines = @($newLines)
                    $flags = @($newFlags)
                    $line = $line + $parts.Count - 1
                    if ($parts.Count -eq 1) { $column = $before.Length + ([string]$parts[0]).Length }
                    else { $column = ([string]$parts[$parts.Count - 1]).Length }
                    $mutated = $true
                }
            }
        }
        default {
            if ($Key.KeyChar -and [int]$Key.KeyChar -ge 32 -and -not ($Key.Modifiers -band [ConsoleModifiers]::Control)) {
                $lines[$line] = $lines[$line].Insert($column, [string]$Key.KeyChar)
                $column++
                $mutated = $true
            }
        }
    }

    $editor.Lines = @($lines)
    $editor.EmptyOnly = @($flags)
    $editor.CursorLine = $line
    $editor.CursorColumn = [Math]::Max(0, [Math]::Min($column, $lines[$line].Length))
    if ($mutated) { $editor.Error = '' }
    return 'weiter'
}

function Get-TuiDetailOptionDefinition {
    <#
    .SYNOPSIS
        Liefert alle Optionen der Detaileinstellungen je Hauptpunkt.

    .DESCRIPTION
        Die Detaileinstellungen sind die zweite Seite der TUI. Jeder Eintrag
        gehoert ueber StepId zu einem Hauptpunkt und beschreibt neben Label
        und Default auch Kontext fuer den Detailblock (Ende): ConfigKey,
        Hint, Description, Abhaengigkeiten und ob der Wert abgeleitet ist.
        Abgeleitete Optionen (SFC 2, Entwickler-Caches) werden als Modus
        'auto'/'on'/'off' gespeichert.

    .EXAMPLE
        Get-TuiDetailOptionDefinition | Where-Object StepId -eq 'AvDefinitions'
    #>
    [CmdletBinding()]
    [OutputType([hashtable[]])]
    param()

    $options = @()
    $options += @{
        StepId = 'Sfc1'; Flag = 'dismRestoreHealth'; Label = 'DISM RestoreHealth'; Default = $false
        Gated = $false; IndependentWhenParentOff = $true; RequiresElevation = $true; RequiresAvailable = $true
        ConfigKey = 'dismRestoreHealth'; Hint = 'Timeout 25m · schaltet SFC mit ein'
        Description = 'Startet DISM RestoreHealth im Umfeld von SFC ScanNow und schaltet SFC automatisch mit ein.'
    }
    $options += @{
        StepId = 'Sfc1'; Flag = 'sfcSecondPass'; Label = 'SFC (zweiter Durchlauf)'; Default = 'auto'; Derived = $true
        Gated = $false; RequiresElevation = $true; RequiresAvailable = $true
        ConfigKey = 'sfcSecondPass'; Hint = 'abgeleitet (auto) · nur nach Reparatur'
        AutoHint = 'folgt DISM + SFC; läuft nur nach gemeldeter Reparatur.'
        Description = 'Zweiter SFC-Durchlauf nach gemeldeter Reparatur; ohne Reparaturergebnis wirkungslos.'
    }
    $autostartItems = @(
        @('bloatwareJavaAutoUpdater', 'Java Auto Updater (jusched)', 'Autostart', 'Deaktiviert den Autostart-Eintrag des Java Auto Updaters und setzt die Java-Update-Policy.'),
        @('bloatwareJackettService', 'JackettService', 'Autostart', 'Erkennt den Run-Eintrag sowie den Windows-Dienst Jackett (C:\ProgramData\Jackett\JackettService.exe); stoppt den Dienst und deaktiviert den Starttyp.')
    )
    foreach ($item in $autostartItems) {
        $options += @{
            StepId = 'Bloatware'; Flag = $item[0]; Label = $item[1]; Default = $true
            Gated = $false; IndependentWhenParentOff = $true; RequiresElevation = $true
            ConfigKey = $item[0]; Hint = ($item[2] + ' · Autostart aus')
            Description = $item[3]
        }
    }
    $bloatwareItems = @(
        @('bloatwareNvidiaApp', 'NVIDIA App', 'Registry', 'NVIDIA-App (Nachfolger von GeForce Experience).'),
        @('bloatwareNvidiaHdAudio', 'NVIDIA HD-Audiotreiber', 'Registry', 'NVIDIA-HDMI-Audiotreiber, wird bei Treiberupdates mitinstalliert.'),
        @('bloatwareGameBar', 'Game Bar', 'Appx', 'Xbox Game Bar (Microsoft.XboxGamingOverlay).'),
        @('bloatwareXbox', 'Xbox', 'Appx', 'Xbox-App und zugehörige Store-Pakete.'),
        @('bloatwareXboxService', 'Xbox-Service', 'Dienst', 'Xbox-Dienst; wird deaktiviert, nicht gelöscht.'),
        @('bloatwareEdgeGameBar', 'Microsoft Edge fuer Game Bar', 'Appx', 'Edge Game Assist in der Game Bar.'),
        @('bloatwareM365Companions', 'Microsoft 365 Companions', 'Appx', 'Begleit-Apps Calendar, People und Files; alle Benutzer.'),
        @('bloatwareCortana', 'Cortana', 'Appx', 'Cortana-App; seit August 2023 deaktiviert.'),
        @('bloatwareTeamsClassic', 'Teams (classic)', 'Appx', 'Microsoft Teams classic/free; das neue Teams (MSTeams) bleibt.'),
        @('bloatwareTeamsMachineWide', 'Teams Machine-Wide Installer', 'Registry', 'Maschinenweiter Teams-Installer für neue Benutzer.'),
        @('bloatwareWsa', 'Windows Subsystem for Android', 'Appx', 'WSA inklusive Android-Apps; Support endete am 05.03.2025.'),
        @('bloatwareAmazonAppstore', 'Amazon Appstore', 'Appx', 'Amazon Appstore für Windows; Support endete am 05.03.2025.'),
        @('bloatwareSkype', 'Skype', 'Appx', 'Skype-App; Dienst am 05.05.2025 eingestellt.'),
        @('bloatwareXboxConsoleCompanion', 'Xbox Console Companion', 'Appx', 'Alte Xbox Console Companion App (Nachfolger: Xbox-App).'),
        @('bloatwareWordPad', 'WordPad', 'Capability', 'WordPad-Capability; ab Windows 11 24H2 nicht mehr enthalten.'),
        @('bloatwarePowerShell2', 'Windows PowerShell 2.0', 'OptionalFeature', 'Optionales Feature Windows PowerShell 2.0; ab August 2025 aus Windows entfernt.')
    )
    foreach ($item in $bloatwareItems) {
        $options += @{
            StepId = 'Bloatware'; Flag = $item[0]; Label = $item[1]; Default = $true
            Gated = $true; RequiresElevation = $true
            ConfigKey = $item[0]; Hint = ($item[2] + ' · entfernen')
            Description = ('Bloatware-Liste: ' + $item[3])
        }
    }
    $options += @{
        StepId = 'Java'; Flag = 'javaStop'; Label = 'Java zum Updaten forciert beenden'; Default = $false
        Gated = $true; RequiresElevation = $false
        ConfigKey = 'javaStopProcesses'; Hint = 'nur bei aktivem Hauptpunkt'
        Description = 'Beendet laufende JRE-8-Java-Prozesse vor dem Update; nur bei aktivem Hauptpunkt.'
    }
    $options += @{
        StepId = 'MikTex'; Flag = 'miktexPackageDatabase'; Label = 'MiKTeX-Paketdatenbank aktualisieren'; Default = $true
        Gated = $true; RequiresElevation = $false
        ConfigKey = 'miktexPackageDatabase'; Hint = 'miktex packages update-package-database'
        Description = 'Aktualisiert die MiKTeX-Paketdatenbank (miktex packages update-package-database).'
    }
    $options += @{
        StepId = 'MikTex'; Flag = 'miktexPackages'; Label = 'MiKTeX-Pakete aktualisieren'; Default = $true
        Gated = $true; RequiresElevation = $false
        ConfigKey = 'miktexPackages'; Hint = 'miktex packages update'
        Description = 'Aktualisiert die installierten MiKTeX-Pakete (miktex packages update).'
    }
    $options += @{
        StepId = 'MikTex'; Flag = 'miktexFndb'; Label = 'MiKTeX-FNDB aktualisieren'; Default = $true
        Gated = $true; RequiresElevation = $false
        ConfigKey = 'miktexFndb'; Hint = 'miktex fndb refresh'
        Description = 'Aktualisiert die MiKTeX-Dateinamendatenbank (miktex fndb refresh).'
    }
    $options += @{
        StepId = 'MikTex'; Flag = 'lyxUpdate'; Label = 'LyX-Update'; Default = $true
        Gated = $true; RequiresElevation = $false
        ConfigKey = 'lyxUpdate'; Hint = 'offizieller LyX-Installer'
        Description = 'Vergleicht die LyX-Version und installiert bei Bedarf den offiziellen 64-Bit-Installer still; laufendes LyX wird übersprungen.'
    }
    $gameItems = @(
        @('gameSteam', 'Steam', 'Client + ausstehende Spiel-Downloads', 'Aktualisiert den Steam-Client und ausstehende Spiel-Downloads; läuft zuerst.'),
        @('gameUbisoft', 'Ubisoft Connect', 'Launcher und verwaltete Spiele', 'Aktualisiert Ubisoft Connect und die darüber verwalteten Spiele.'),
        @('gameEpic', 'Epic Games Launcher', 'Launcher, Engines und Apps', 'Aktualisiert Epic Games Launcher, Engines und installierte Apps.'),
        @('gameKnossos', 'Knossos.NET', 'Launcher, Kampagnen und FSO-Engine', 'Aktualisiert Knossos.NET, installierte Kampagnen und die FSO-Engine.'),
        @('gameMetaHorizon', 'Meta Horizon Link', 'Client, Kernpaket und Spielebibliothek', 'Aktualisiert Meta Horizon Link, Kernpaket und installierte Spielebibliothek.'),
        @('gameSideQuest', 'SideQuest', 'offizielles GitHub-Release · NSIS still', 'Aktualisiert SideQuest über das offizielle GitHub-Release mit Prüfsumme; laufendes SideQuest wird übersprungen.'),
        @('gameRaiPal', 'Rai Pal', 'Programm-Update vorab, danach Spielescan', 'Aktualisiert Rai Pal vorab und startet danach den Spielescan; läuft bewusst zuletzt.')
    )
    foreach ($item in $gameItems) {
        $options += @{
            StepId = 'Games'; Flag = $item[0]; Label = $item[1]; Default = $true
            Gated = $true; RequiresElevation = $false
            ConfigKey = $item[0]; Hint = $item[2]; Description = $item[3]
        }
    }
    $options += @{
        StepId = 'Conda'; Flag = 'condaAllEnvironments'; Label = 'Alle Environments vollstaendig aktualisieren'; Default = $true
        Gated = $true; RequiresElevation = $false
        ConfigKey = 'condaAllEnvironments'; Hint = 'nur bei aktivem Hauptpunkt'
        Description = 'Aktualisiert alle Conda-Environments außer base vollständig; nur bei aktivem Hauptpunkt.'
    }
    $cliItems = @(
        @('cliOpencode', 'opencode', 'opencode update', 'Aktualisiert die OpenCode-Kommandozeile (opencode update).', $false),
        @('cliOpencodePlugins', 'opencode-Plugins', 'opencode plugin update', 'Aktualisiert die OpenCode-Plugins (opencode plugin update).', $false),
        @('cliOpenspec', 'OpenSpec', 'openspec update · install nur bei neuerer Version (Standalone)', 'Aktualisiert die OpenSpec-Installations-/Skill-Dateien per openspec update; die Standalone-CLI nur bei neuerer Version per openspec install.', $false),
        @('cliLlmfit', 'llmfit', 'llmfit update', 'Aktualisiert die llmfit-Modelldatenbank (llmfit update).', $false),
        @('cliPi', 'pi', 'pi update', 'Aktualisiert den pi-Agenten (pi update).', $false),
        @('cliPiExtensions', 'pi-Erweiterungen', 'pi update --extensions', 'Aktualisiert die pi-Erweiterungen (pi update --extensions).', $false),
        @('cliPester', 'Pester', 'PowerShell 5.1 + 7 · Projekt-Pin 6.3.0', 'Aktualisiert Pester in PowerShell 5.1 und 7 innerhalb der Hauptversion 6; Projekt-Pin 6.3.0.', $false),
        @('cliPSScriptAnalyzer', 'PSScriptAnalyzer', 'PowerShell 5.1 + 7 · nur vorhandene Installationen', 'Aktualisiert PSScriptAnalyzer in PowerShell 5.1 und 7 über die PowerShell Gallery, sofern er dort bereits installiert ist.', $false),
        @('cliJDownloader', 'JDownloader 2', 'JDownloader 2 · headless -forceupdate', 'Aktualisiert JDownloader 2 headless im Benutzerkontext; Downloads sind für den Lauf deaktiviert.', $false),
        @('cliBleachBit', 'BleachBit (winapp2.ini)', 'bleachbit_console.exe --update-winapp2', 'Aktualisiert die BleachBit-winapp2.ini per bleachbit_console.exe --update-winapp2.', $false),
        @('cliOcct', 'OCCT (portable)', 'OCCT Personal · Manifest + Signatur', 'Prüft das neueste OCCT-Personal-Manifest, verifiziert SHA-256 und Signatur und ersetzt die portable OCCT.exe.', $true),
        @('cliReaAgents', 'rea-agents', 'rea update · OpenCode-Skill/Einstellungen', 'Aktualisiert rea-agents über rea update und gleicht den OpenCode-Skill sowie vorhandene REA-Einstellungen ab (disabled: true bleibt erhalten).', $false)
    )
    foreach ($item in $cliItems) {
        $options += @{
            StepId = 'CliTools'; Flag = $item[0]; Label = $item[1]; Default = $true
            Gated = $true; RequiresElevation = [bool]$item[4]
            ConfigKey = $item[0]; Hint = $item[2]; Description = $item[3]
        }
    }
    $options += @{
        StepId = 'DiskCleanup'; Flag = 'cleanupTempDirectories'; Label = 'Temporäre Verzeichnisse leeren'; Default = $true
        Gated = $true; RequiresElevation = $true
        ConfigKey = 'cleanupTempDirectories'; Hint = 'Temp-Verzeichnisse · benötigt Admin'
        Description = 'Leert die temporären Verzeichnisse (Benutzer-, Windows- und Dienst-Temp sowie weitere Ziele aus Get-TempDirectoryDefinition); benötigt Admin-Rechte.'
    }
    $options += @{
        StepId = 'DiskCleanup'; Flag = 'cleanupRecycleBin'; Label = 'Papierkorb leeren'; Default = $true
        Gated = $true; RequiresElevation = $true
        ConfigKey = 'cleanupRecycleBin'; Hint = 'Clear-RecycleBin · benötigt Admin'
        Description = 'Leert den Papierkorb über Clear-RecycleBin in einem eigenen Prozess; benötigt Admin-Rechte.'
    }
    $options += @{
        StepId = 'DiskCleanup'; Flag = 'cleanupCleanMgr'; Label = 'cleanmgr ausführen'; Default = $true
        Gated = $true; RequiresElevation = $true
        ConfigKey = 'cleanupCleanMgr'; Hint = 'VolumeCaches-Allowlist · benötigt Admin'
        Description = 'Führt cleanmgr mit der festen VolumeCaches-Allowlist aus; benötigt Admin-Rechte.'
    }
    $options += @{
        StepId = 'DiskCleanup'; Flag = 'cleanupCustomDirectoriesEnabled'; Label = 'Benutzerdefinierte Verzeichnisse'; Default = $true
        Gated = $true; ToggleWhenParentOff = $true; RequiresElevation = $false
        ConfigKey = 'cleanupCustomDirectoriesEnabled'
        ListFlag = 'cleanupCustomDirectories'; Editor = 'DirectoryList'
        Hint = 'EINFÜGEN = bearbeiten · 1 Eintrag'
        Description = 'Löscht die eingetragenen Verzeichnisse: je Eintrag samt Inhalt oder nur, falls leer (leer oder nur Verzeichnisverwaltungsdateien wie desktop.ini und .DS_Store); Einträge, die in den letzten zehn Minuten geändert wurden oder in Benutzung sind, bleiben erhalten. Auch bei abgewähltem Hauptpunkt auf dieser Seite aktivierbar; der Hauptpunkt bleibt davon unabhängig.'
    }
    $options += @{
        StepId = 'DiskCleanup'; Flag = 'devCache'; Label = 'Entwickler-Caches leeren'; Default = 'auto'; Derived = $true
        Gated = $false; IndependentWhenParentOff = $true; RequiresElevation = $false
        ConfigKey = 'devCache'; Hint = 'abgeleitet (auto) · folgt Datenträgerbereinigung'
        AutoHint = 'folgt Datenträgerbereinigung; hier einzeln übersteuerbar.'
        Description = 'Leert Entwickler-Caches (pip/NuGet); folgt automatisch der Datenträgerbereinigung, hier übersteuerbar.'
    }
    $options += @{
        StepId = 'DiskCleanup'; Flag = 'cleanupOldLogs'; Label = 'Alte WinMaintenance-Logs löschen'; Default = $false
        Gated = $false; IndependentWhenParentOff = $true; RequiresElevation = $false
        ConfigKey = 'cleanupOldLogs'; Hint = 'unabhängig vom Hauptpunkt schaltbar'
        Description = 'Löscht alte WinMaintenance-Logs im Benutzerprofil; unabhängig vom Hauptpunkt schaltbar.'
    }
    $options += @{
        StepId = 'AvDefinitions'; Flag = 'defenderSignatures'; Label = 'Definitions-Update'; Default = $true
        Gated = $true; RequiresElevation = $false
        ConfigKey = 'defenderSignatures'; Hint = 'Update-MpSignature · an Hauptpunkt gekoppelt'
        Description = 'Aktualisiert die Windows-Defender-Signaturen per Update-MpSignature und protokolliert Version und Stand.'
    }
    $options += @{
        StepId = 'AvDefinitions'; Flag = 'spybotUpdate'; Label = 'Definitionen- und Programmupdate'; Default = $true
        Gated = $true; RequiresElevation = $false
        ConfigKey = 'spybotUpdate'; Hint = 'SDUpdateCmd.exe · an Hauptpunkt gekoppelt'
        Description = 'Aktualisiert Spybot-Signaturen und Programm über SDUpdateCmd.exe; unabhängig vom Systemscan.'
    }
    $options += @{
        StepId = 'AvDefinitions'; Flag = 'defenderQuickScan'; Label = 'Defender-Schnellscan'; Default = $true
        Gated = $true; CoupledOption = 'avSystemScan'; RequiresElevation = $false
        ConfigKey = 'defenderQuickScan'; Hint = 'Start-MpScan -ScanType QuickScan · an Systemscan gekoppelt'
        Description = 'Startet den Windows-Defender-Schnellscan per Start-MpScan -ScanType QuickScan; nur bei aktiver Unteroption „Systemscan durchführen“.'
    }
    $options += @{
        StepId = 'AvDefinitions'; Flag = 'spybotScan'; Label = 'Spybot-Systemscan'; Default = $false
        Gated = $true; CoupledOption = 'avSystemScan'; RequiresElevation = $true
        ConfigKey = 'spybotScan'; Hint = 'Scan + Bereinigung · an Systemscan gekoppelt · benötigt Admin'
        Description = 'Vollständiger System-Scan mit Bereinigung (SDScan.exe), benötigt Admin-Rechte; nur bei aktiver Unteroption „Systemscan durchführen“. Aktiviert als Vorschlag das Definitionen-Update mit.'
    }
    $options += @{
        StepId = 'Store'; Flag = 'storeExt'; Label = 'Store-fremde Apps (z.B. KeePassXC) mit aktualisieren'; Default = $false
        Gated = $true; RequiresElevation = $false
        ConfigKey = 'storeExternalUpdates'; Hint = 'nur bei aktivem Hauptpunkt'
        Description = 'Aktualisiert zusätzlich Store-fremde Apps (z.B. KeePassXC) über winget; nur bei aktivem Hauptpunkt.'
    }
    $options += @{
        StepId = 'WinUpdate'; Flag = 'winUpdateCache'; Label = 'Update-Cache vorher sicher leeren'; Default = $false
        Gated = $false; IndependentWhenParentOff = $true; RequiresElevation = $true
        ConfigKey = 'windowsUpdateCacheClear'; Hint = 'isoliert schaltbar · Hauptpunkt aus wählt ab'
        Description = 'Leert den Windows-Update-Cache vor der Update-Suche; isoliert schaltbar. Wird Windows Update abgewählt, wird die Option mit abgewählt.'
    }
    $options += @{
        StepId = 'LinuxSystems'; Flag = 'virtualBoxUpdate'; Label = 'VirtualBox-Update'; Default = $true
        Gated = $true; RequiresElevation = $true
        ConfigKey = 'virtualBoxUpdate'; Hint = 'winget + Extension Pack · benötigt Admin'
        Description = 'Aktualisiert VirtualBox über winget und bringt das Extension Pack auf dieselbe Version; laufende virtuelle Maschinen führen zum Skip.'
    }
    $options += @{
        StepId = 'LinuxSystems'; Flag = 'remoteLinuxRPi3'; Label = 'Raspberry Pi 3B (pi3)'; Default = $true
        Gated = $true; RequiresElevation = $false
        ConfigKey = 'remoteLinuxRPi3'; Hint = 'SSH pi3 · apt + Header-Pflege'
        Description = 'Aktualisiert das Gerät über den SSH-Alias pi3 per apt und pflegt die Linux-Header für den laufenden Kernel.'
    }
    $options += @{
        StepId = 'LinuxSystems'; Flag = 'remoteLinuxRPi5'; Label = 'Raspberry Pi 5 (docker)'; Default = $true
        Gated = $true; RequiresElevation = $false
        ConfigKey = 'remoteLinuxRPi5'; Hint = 'SSH docker · apt + Header-Pflege'
        Description = 'Aktualisiert das Gerät über den SSH-Alias docker per apt und pflegt die Linux-Header für den laufenden Kernel.'
    }
    $options += @{
        StepId = 'LinuxSystems'; Flag = 'remoteLinuxReboot'; Label = 'Neustart bei Bedarf ausführen'; Default = $false
        Gated = $true; RequiresElevation = $false
        ConfigKey = 'remoteLinuxReboot'; Hint = 'nur bei neuerem Kernel oder reboot-required'
        Description = 'Startet ein Gerät nach erfolgreicher Aktualisierung neu, wenn ein neuerer Kernel oder /var/run/reboot-required einen Neustart verlangt; wartet auf die Rückkehr.'
    }
    $options += @{
        StepId = 'LinuxSystems'; Flag = 'remoteLinuxRebootForce'; Label = 'Neustart Remote-Geräte'; Default = $false
        Gated = $true; RequiresElevation = $false
        ConfigKey = 'remoteLinuxRebootForce'; Hint = 'startet alle ausgewählten Geräte immer neu'
        Description = 'Startet jedes in den Detaileinstellungen ausgewählte Gerät nach erfolgreicher Aktualisierung neu – unabhängig davon, ob ein neuerer Kernel oder /var/run/reboot-required einen Neustart verlangt; wartet auf die Rückkehr.'
    }
    return $options
}

function Get-TuiDetailStepList {
    <#
    .SYNOPSIS
        Liefert die Schritt-Ids mit Detaileinstellungen in TUI-Reihenfolge.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    $defined = @(Get-TuiDetailOptionDefinition | ForEach-Object { [string]$_.StepId } | Select-Object -Unique)
    if ($defined -notcontains 'AdditionalPrograms') { $defined += 'AdditionalPrograms' }
    if ($defined -notcontains 'UserScripts') { $defined += 'UserScripts' }
    $ids = @()
    foreach ($step in (Get-TuiStepDefinition)) {
        if ($defined -contains $step.id) { $ids += [string]$step.id }
    }
    return $ids
}

function Test-TuiDetailStep {
    <#
    .SYNOPSIS
        Prueft, ob ein Hauptpunkt Detaileinstellungen besitzt.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [string]$StepId
    )
    if ($StepId -eq 'UserScripts' -or $StepId -eq 'AdditionalPrograms') { return $true }
    return (@(Get-TuiDetailOptionDefinition | Where-Object { $_.StepId -eq $StepId }).Count -gt 0)
}

function Get-TuiNextDetailStepId {
    <#
    .SYNOPSIS
        Liefert den naechsten feinkonfigurierbaren Punkt (zyklisch).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$StepId
    )
    $ids = @(Get-TuiDetailStepList)
    if ($ids.Count -eq 0) { return '' }
    $index = [Array]::IndexOf($ids, $StepId)
    if ($index -lt 0) { return $ids[0] }
    return $ids[($index + 1) % $ids.Count]
}

function Get-TuiDetailStepNote {
    <#
    .SYNOPSIS
        Liefert den Hinweistext einer Detaileinstellungen-Seite.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$StepId
    )
    switch ($StepId) {
        'Sfc1' { return 'Hinweis: DISM RestoreHealth ist wie bisher im Hauptbild als Unteroption sichtbar. SFC (zweiter Durchlauf) ist hier eigenständig schaltbar und läuft nur nach gemeldeter Reparatur.' }
        'AdditionalPrograms' { return 'Hinweis: Jedes Zusatzprogramm und LibreOffice lässt sich einzeln mit der Leertaste abwählen. Nicht installierte Programme werden weiterhin übersprungen; sind alle abgewählt, wird der Schritt übersprungen.' }
        'Bloatware' { return 'Hinweis: Jedes der 16 Programme kann einzeln von der Entfernung ausgenommen werden. Die zwei Autostart-Unterpunkte (Java Auto Updater, JackettService) deaktivieren ihre Autostart-Einträge bzw. den Jackett-Dienst; nicht installierte Einträge werden übersprungen. „Bloatware-Autostarts deaktivieren“ schaltet alle Autostart-Unterpunkte zusammen.' }
        'Java' { return 'Hinweis: „Java zum Updaten forciert beenden“ beendet laufende JRE-8-Prozesse vor dem Update; nur bei aktivem Hauptpunkt wirksam.' }
        'MikTex' { return 'Hinweis: MiKTeX-Befehle und LyX-Update sind einzeln abwählbar. LyX wird über den offiziellen Installer aktualisiert; ein laufendes LyX wird übersprungen.' }
        'Games' { return 'Hinweis: Die sieben Anbieter laufen in dieser Reihenfolge; Rai Pal zuletzt, damit sein Scan die zuvor aktualisierten Stände sieht. SideQuest wird über das offizielle GitHub-Release aktualisiert.' }
        'Conda' { return 'Hinweis: „Alle Environments vollständig aktualisieren“ betrifft Conda-Umgebungen außer base; nur bei aktivem Hauptpunkt schaltbar.' }
        'CliTools' { return 'Hinweis: Jedes Werkzeug wird nur ausgeführt, wenn der jeweilige Befehl installiert ist; OCCT benötigt Admin-Rechte. Pester bleibt auf den Projekt-Pin 6.3.0 begrenzt. PSScriptAnalyzer wird nur aktualisiert, wenn er bereits installiert ist. rea-agents aktualisiert bei Bedarf den OpenCode-Skill und vorhandene REA-Einstellungen.' }
        'DiskCleanup' { return 'Hinweis: Temporäre Verzeichnisse, Papierkorb und cleanmgr bilden die Datenträgerbereinigung und sind einzeln abwählbar. Entwickler-Caches folgen automatisch der Datenträgerbereinigung; alte WinMaintenance-Logs sowie Benutzerdefinierte Verzeichnisse sind unabhängig schaltbar und ändern den Hauptpunkt nicht. EINFÜGEN bearbeitet die Verzeichnisliste; F3 schaltet je Eintrag zwischen löschen samt Inhalt und löschen falls leer.' }
        'UserScripts' { return 'Hinweis: Ein Eintrag pro Skript. EINFÜGEN öffnet die Liste (Name | Pfad | Admin ja/nein | Parameter); Leertaste schaltet das markierte Skript. Enter startet die Wartung. Admin-Skripte benötigen eine erhöhte Ausführung, Benutzer-Skripte laufen im Benutzerkontext.' }
        'LinuxSystems' { return 'Hinweis: VirtualBox-Update, Ubuntu-Update (WSL) und Remote Linux werden in diesem Punkt ausgeführt. Die Geräte werden per SSH (pi3, docker) aktualisiert; nicht erreichbare Geräte werden übersprungen. Bereits installierte Header werden nicht erneut installiert. „Neustart Remote-Geräte“ startet alle ausgewählten Geräte unabhängig vom Bedarf neu; „Neustart bei Bedarf ausführen“ nur bei neuerem Kernel oder reboot-required.' }
        'AvDefinitions' { return 'Hinweis: Die Definitionsupdates für Defender und Spybot sind an den Hauptpunkt gekoppelt. Defender-Schnellscan und Spybot-Systemscan sind an die Unteroption „Systemscan durchführen“ gekoppelt; diese benötigt Admin-Rechte. Ein Spybot-Systemscan schlägt das Definitionen-Update vor und aktiviert es automatisch mit.' }
        'Store' { return 'Hinweis: Store-fremde Apps werden zusätzlich über winget aktualisiert; nur bei aktivem Hauptpunkt schaltbar.' }
        'WinUpdate' { return 'Hinweis: Der Update-Cache ist isoliert schaltbar, auch bei ausgeschaltetem Windows Update. Wird der Hauptpunkt Windows Update abgewählt, wird die Option automatisch mit abgewählt.' }
        default { return '' }
    }
}

function Get-TuiSfcSecondPassStoredValue {
    <#
    .SYNOPSIS
        Liefert den effektiven SFC-2-Wert fuer die Konfiguration (ohne Rechtepruefung).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )
    $mode = [string]$State.sfcSecondPass
    if ($mode -eq 'on') { return $true }
    if ($mode -eq 'off') { return $false }
    $sfcIndex = Find-TuiStepIndex -State $State -Id 'Sfc1'
    return ([bool]$State.dismRestoreHealth -and $sfcIndex -ge 0 -and [bool]$State.steps[$sfcIndex].enabled)
}

function Get-TuiDevCacheStoredValue {
    <#
    .SYNOPSIS
        Liefert den effektiven Entwickler-Caches-Wert fuer die Konfiguration.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )
    $mode = [string]$State.devCache
    if ($mode -eq 'on') { return $true }
    if ($mode -eq 'off') { return $false }
    $aggregate = Get-TuiAggregateByStep -StepId 'DiskCleanup'
    if ($null -eq $aggregate) {
        $diskIndex = Find-TuiStepIndex -State $State -Id 'DiskCleanup'
        return ($diskIndex -ge 0 -and [bool]$State.steps[$diskIndex].enabled)
    }
    return ((Get-TuiAggregateRawState -State $State -Aggregate $aggregate) -ne 'Off')
}

function Get-TuiAdditionalProgramDetailDescriptor {
    <#
    .SYNOPSIS
        Liefert eine dynamische Detailzeile fuer ein Zusatzprogramm.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [int]$Index
    )

    $stepIndex = Find-TuiStepIndex -State $State -Id 'AdditionalPrograms'
    if ($stepIndex -lt 0) { return $null }
    $catalog = @($State.additionalProgramCatalog | Where-Object { $null -ne $_ })
    if ($Index -lt 0 -or $Index -ge $catalog.Count) { return $null }
    $program = $catalog[$Index]
    $step = $State.steps[$stepIndex]
    $stepAvailable = Test-TuiStepAvailable -State $State -Index $stepIndex
    $stepEnabled = [bool]$step.enabled
    $programId = [string]$program.Id
    $disabledIds = @($State.additionalProgramsDisabled | ForEach-Object { [string]$_ })
    $selected = -not ($disabledIds -contains $programId)
    $usable = $stepAvailable -and $stepEnabled
    $effective = $selected -and $usable
    $unavailableReason = ''
    if (-not $stepAvailable) { $unavailableReason = 'Hauptpunkt nicht verfuegbar' }
    elseif (-not $stepEnabled) { $unavailableReason = 'Hauptpunkt ist aus' }
    $statusText = if ($effective) { 'an · schaltbar' }
    elseif ($usable) { 'aus · schaltbar' }
    else { "aus · gesperrt ($unavailableReason)" }
    if (-not $selected -and $usable) { $statusText = 'aus · schaltbar' }
    $hint = if ($program.PSObject.Properties.Name -contains 'Hint') { [string]$program.Hint } else { [string]$program.Reference }

    return [pscustomobject]@{
        StepId = 'AdditionalPrograms'
        StepNumber = $stepIndex + 1
        StepName = [string]$step.name
        StepGroup = [string]$step.group
        StepEnabled = $stepEnabled
        StepAvailable = $stepAvailable
        Flag = "additionalProgramsDisabled[$Index]"
        Label = [string]$program.Name
        Hint = $hint
        Description = "Aktualisiert $([string]$program.Name) ueber $hint; einzeln abwaehlbar."
        AutoHint = ''
        ConfigKey = 'additionalProgramsDisabled'
        Derived = $false
        Mode = ''
        Editor = ''
        ListFlag = ''
        ListCount = 0
        CanToggle = $usable
        ScriptIndex = -1
        ScriptAdmin = $false
        ProgramIndex = $Index
        ProgramId = $programId
        TypeLabel = 'Programm'
        Gated = $true
        RequiresElevation = $true
        RequiresAvailable = $false
        Enabled = $selected
        Usable = $usable
        Effective = $effective
        UnavailableReason = $unavailableReason
        DependencyText = 'ja · nur bei aktivem Hauptpunkt'
        StatusText = $statusText
        TimeoutText = if ([int]$step.timeout -ne 0) { "$([int]$step.timeout)m" } else { 'kein' }
    }
}

function Get-TuiUserScriptDetailDescriptor {
    <#
    .SYNOPSIS
        Liefert eine dynamische Detailzeile fuer benutzereigene Skripte.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [int]$Index
    )

    $stepIndex = Find-TuiStepIndex -State $State -Id 'UserScripts'
    if ($stepIndex -lt 0) { return $null }
    $step = $State.steps[$stepIndex]
    $stepAvailable = Test-TuiStepAvailable -State $State -Index $stepIndex
    $stepEnabled = [bool]$step.enabled
    $scripts = @($State.userScripts | Where-Object { $null -ne $_ })
    if ($Index -lt 0 -or $Index -ge $scripts.Count) { return $null }
    $script = $scripts[$Index]
    $isAdmin = [bool]$script.admin
    $adminText = if ($isAdmin) { 'Admin' } else { 'Benutzer' }
    $usable = $stepAvailable -and $stepEnabled
    $effective = [bool]$script.enabled -and $usable
    $unavailableReason = ''
    if (-not $stepAvailable) { $unavailableReason = 'Hauptpunkt nicht verfuegbar' }
    elseif (-not $stepEnabled) { $unavailableReason = 'Hauptpunkt ist aus' }
    $statusText = "$adminText · " + $(if ($effective) { 'an' } elseif ($usable) { 'aus' } else { "aus · gesperrt ($unavailableReason)" })
    if ($isAdmin -and -not [bool]$State.elevationAvailable) { $statusText += ' · UAC fehlt' }

    return [pscustomobject]@{
        StepId = 'UserScripts'
        StepNumber = $stepIndex + 1
        StepName = [string]$step.name
        StepGroup = [string]$step.group
        StepEnabled = $stepEnabled
        StepAvailable = $stepAvailable
        Flag = "userScripts[$Index].enabled"
        Label = [string]$script.name
        Hint = "$adminText · $([string]$script.path)"
        Description = "Skript $([string]$script.path) · Admin-Rechte: $(if ($isAdmin) { 'ja' } else { 'nein' }) · Parameter: $(if ($script.PSObject.Properties.Name -contains 'parameters' -and -not [string]::IsNullOrWhiteSpace([string]$script.parameters)) { [string]$script.parameters } else { 'keine' })"
        AutoHint = ''
        ConfigKey = 'userScripts'
        Derived = $false
        Mode = ''
        Editor = 'UserScriptList'
        ListFlag = ''
        ListCount = 0
        CanToggle = $usable
        ScriptIndex = $Index
        ScriptAdmin = $isAdmin
        TypeLabel = 'Skript'
        Gated = $true
        RequiresElevation = $isAdmin
        RequiresAvailable = $false
        Enabled = [bool]$script.enabled
        Usable = $usable
        Effective = $effective
        UnavailableReason = $unavailableReason
        DependencyText = 'ja · nur bei aktivem Hauptpunkt'
        StatusText = $statusText
        TimeoutText = if ([int]$step.timeout -ne 0) { "$([int]$step.timeout)m" } else { 'kein' }
    }
}

function Get-TuiDetailOptionDescriptor {
    <#
    .SYNOPSIS
        Liefert eine Option der Detaileinstellungen inklusive Status und Kontext.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [string]$StepId,

        [Parameter(Mandatory = $true)]
        [int]$Index
    )

    if ($StepId -eq 'AdditionalPrograms') {
        return (Get-TuiAdditionalProgramDetailDescriptor -State $State -Index $Index)
    }

    if ($StepId -eq 'UserScripts') {
        $scriptCount = @($State.userScripts | Where-Object { $null -ne $_ }).Count
        if ($scriptCount -gt 0) {
            return (Get-TuiUserScriptDetailDescriptor -State $State -Index $Index)
        }
        if ($Index -ne 0) { return $null }
        $stepIndex = Find-TuiStepIndex -State $State -Id 'UserScripts'
        $step = $State.steps[$stepIndex]
        $stepAvailable = Test-TuiStepAvailable -State $State -Index $stepIndex
        return [pscustomobject]@{
            StepId = 'UserScripts'
            StepNumber = $stepIndex + 1
            StepName = [string]$step.name
            StepGroup = [string]$step.group
            StepEnabled = [bool]$step.enabled
            StepAvailable = $stepAvailable
            Flag = 'userScriptsEdit'
            Label = 'Skriptliste bearbeiten'
            Hint = 'EINFÜGEN = bearbeiten · 0 Einträge'
            Description = 'Noch keine Skripte eingetragen; EINFÜGEN öffnet den Listeneditor.'
            AutoHint = ''
            ConfigKey = 'userScripts'
            Derived = $false
            Mode = ''
            Editor = 'UserScriptList'
            ListFlag = ''
            ListCount = 0
            CanToggle = $false
            ScriptIndex = -1
            ScriptAdmin = $false
            TypeLabel = 'Skriptliste'
            Gated = $true
            RequiresElevation = $false
            RequiresAvailable = $false
            Enabled = $false
            Usable = $stepAvailable
            Effective = $false
            UnavailableReason = if ($stepAvailable) { '' } else { 'Hauptpunkt nicht verfuegbar' }
            DependencyText = 'ja · nur bei aktivem Hauptpunkt'
            StatusText = 'Liste leer'
            TimeoutText = if ([int]$step.timeout -ne 0) { "$([int]$step.timeout)m" } else { 'kein' }
        }
    }

    $definitions = @(Get-TuiDetailOptionDefinition | Where-Object { $_.StepId -eq $StepId })
    if ($Index -lt 0 -or $Index -ge $definitions.Count) { return $null }
    $definition = $definitions[$Index]

    $derived = $false
    if ($definition.ContainsKey('Derived')) { $derived = [bool]$definition.Derived }
    $editor = ''
    if ($definition.ContainsKey('Editor')) { $editor = [string]$definition.Editor }
    $listFlag = ''
    if ($definition.ContainsKey('ListFlag')) { $listFlag = [string]$definition.ListFlag }
    $listCount = 0
    if (-not [string]::IsNullOrWhiteSpace($listFlag)) { $listCount = @($State[$listFlag]).Count }
    $gated = $false
    if ($definition.ContainsKey('Gated')) { $gated = [bool]$definition.Gated }
    $toggleWhenParentOff = $false
    if ($definition.ContainsKey('ToggleWhenParentOff')) { $toggleWhenParentOff = [bool]$definition.ToggleWhenParentOff }
    $requiresElevation = $false
    if ($definition.ContainsKey('RequiresElevation')) { $requiresElevation = [bool]$definition.RequiresElevation }
    $requiresAvailable = $false
    if ($definition.ContainsKey('RequiresAvailable')) { $requiresAvailable = [bool]$definition.RequiresAvailable }
    $coupledOptionFlag = ''
    if ($definition.ContainsKey('CoupledOption')) { $coupledOptionFlag = [string]$definition.CoupledOption }

    $stepIndex = Find-TuiStepIndex -State $State -Id $StepId
    $step = $null
    $stepAvailable = $false
    $stepEnabled = $false
    $stepNumber = 0
    $stepName = ''
    $stepGroup = ''
    if ($stepIndex -ge 0) {
        $step = $State.steps[$stepIndex]
        $stepAvailable = Test-TuiStepAvailable -State $State -Index $stepIndex
        $stepEnabled = [bool]$step.enabled
        $stepNumber = $stepIndex + 1
        $stepName = [string]$step.name
        $stepGroup = [string]$step.group
    }

    $optionAvailable = -not ($requiresElevation -and -not [bool]$State.elevationAvailable)
    $usable = $optionAvailable
    if ($requiresAvailable) { $usable = $usable -and $stepAvailable }
    if ($gated) {
        if ($toggleWhenParentOff) {
            # Bleibt bei ausgeschaltetem Hauptpunkt bedienbar, sofern der
            # Hauptpunkt in diesem Lauf verfuegbar ist.
            $usable = $usable -and $stepAvailable
        }
        else {
            $usable = $usable -and $stepEnabled -and $stepAvailable
        }
    }
    $coupledOptionEnabled = $true
    $coupledOptionAvailable = $true
    $coupledOptionLabel = ''
    if (-not [string]::IsNullOrWhiteSpace($coupledOptionFlag)) {
        $coupledOptionEnabled = [bool]$State[$coupledOptionFlag]
        $coupledDefinitions = @(Get-TuiOptionDefinition | Where-Object {
                $_.StepId -eq $StepId -and [string]$_.Flag -eq $coupledOptionFlag
            })
        if ($coupledDefinitions.Count -gt 0) {
            $coupledDefinition = $coupledDefinitions[0]
            $coupledOptionLabel = [string]$coupledDefinition.Label
            if ([bool]$coupledDefinition.RequiresElevation -and -not [bool]$State.elevationAvailable) {
                $coupledOptionAvailable = $false
            }
        }
        if (-not $coupledOptionEnabled -or -not $coupledOptionAvailable) { $usable = $false }
    }

    $enabled = $false
    $mode = ''
    if ($derived) {
        $mode = [string]$State[$definition.Flag]
        if ($mode -notin @('auto', 'on', 'off')) { $mode = 'auto' }
        if ($mode -eq 'on') { $enabled = $true }
        elseif ($mode -eq 'off') { $enabled = $false }
        elseif ($definition.Flag -eq 'sfcSecondPass') {
            $enabled = Get-TuiSfcSecondPassStoredValue -State $State
        }
        elseif ($definition.Flag -eq 'devCache') {
            $enabled = Get-TuiDevCacheStoredValue -State $State
            if ($mode -eq 'auto' -and -not $stepAvailable) { $enabled = $false }
        }
    }
    elseif ($definition.ContainsKey('Default') -and $null -ne $State[$definition.Flag]) {
        $enabled = [bool]$State[$definition.Flag]
    }
    if (-not [string]::IsNullOrWhiteSpace($listFlag) -and $listCount -eq 0) {
        $enabled = $false
    }
    $effective = $enabled -and $usable

    $unavailableReason = ''
    if (-not $usable) {
        if ($requiresElevation -and -not [bool]$State.elevationAvailable) {
            $unavailableReason = 'Admin-Rechte (UAC) fehlen'
        }
        elseif ($State.blockedSteps -and $State.blockedSteps.ContainsKey($StepId)) {
            $unavailableReason = 'Windows-Servicing aktiv'
        }
        elseif ($gated -and -not $stepEnabled) {
            $unavailableReason = 'Hauptpunkt ist aus'
        }
        elseif (-not [string]::IsNullOrWhiteSpace($coupledOptionFlag) -and -not $coupledOptionEnabled) {
            if (-not [string]::IsNullOrWhiteSpace($coupledOptionLabel)) {
                $unavailableReason = 'Unteroption "' + $coupledOptionLabel + '" ist aus'
            }
            else {
                $unavailableReason = 'gekoppelte Unteroption ist aus'
            }
        }
        elseif (-not [string]::IsNullOrWhiteSpace($coupledOptionFlag) -and -not $coupledOptionAvailable) {
            if (-not [string]::IsNullOrWhiteSpace($coupledOptionLabel)) {
                $unavailableReason = 'Unteroption "' + $coupledOptionLabel + '" benoetigt Admin-Rechte'
            }
            else {
                $unavailableReason = 'gekoppelte Unteroption nicht verfuegbar'
            }
        }
        elseif (-not $stepAvailable) {
            $unavailableReason = 'Hauptpunkt nicht verfuegbar'
        }
        else {
            $unavailableReason = 'nicht verfuegbar'
        }
    }

    $typeLabel = 'normal'
    if (-not [string]::IsNullOrWhiteSpace($listFlag)) {
        $typeLabel = 'Verzeichnisliste'
    }
    elseif ($derived) {
        if ($mode -eq 'auto') { $typeLabel = 'abgeleitet (auto)' }
        elseif ($mode -eq 'on') { $typeLabel = 'manuell (ein)' }
        else { $typeLabel = 'manuell (aus)' }
    }
    if (-not [string]::IsNullOrWhiteSpace($coupledOptionFlag)) {
        $coupledLabelText = if (-not [string]::IsNullOrWhiteSpace($coupledOptionLabel)) { $coupledOptionLabel } else { $coupledOptionFlag }
        $dependencyText = 'ja · nur bei aktiver Unteroption "' + $coupledLabelText + '" und aktivem Hauptpunkt'
    }
    elseif ($gated) {
        if ($toggleWhenParentOff) { $dependencyText = 'ja · schaltet mit Hauptpunkt ab · hier einzeln aktivierbar' }
        else { $dependencyText = 'ja · nur bei aktivem Hauptpunkt' }
    }
    elseif ($requiresElevation) {
        $dependencyText = 'nein · benötigt Admin-Rechte'
    }
    else {
        $dependencyText = 'nein · unabhängig schaltbar'
    }
    $hintText = if ($definition.ContainsKey('Hint')) { [string]$definition.Hint } else { '' }
    if (-not [string]::IsNullOrWhiteSpace($listFlag)) {
        $entryWord = if ($listCount -eq 1) { 'Eintrag' } else { 'Einträge' }
        $hintText = "EINFÜGEN = bearbeiten · $listCount $entryWord"
    }
    $statusText = ''
    if (-not [string]::IsNullOrWhiteSpace($listFlag) -and $listCount -eq 0) {
        if ($usable) { $statusText = 'aus · Liste leer' } else { $statusText = "aus · gesperrt ($unavailableReason)" }
    }
    elseif ($effective) { $statusText = 'an · schaltbar' }
    elseif ($usable) { $statusText = 'aus · schaltbar' }
    else { $statusText = "aus · gesperrt ($unavailableReason)" }

    return [pscustomobject]@{
        StepId = $StepId
        StepNumber = $stepNumber
        StepName = $stepName
        StepGroup = $stepGroup
        StepEnabled = $stepEnabled
        StepAvailable = $stepAvailable
        Flag = [string]$definition.Flag
        Label = [string]$definition.Label
        Hint = $hintText
        Description = if ($definition.ContainsKey('Description')) { [string]$definition.Description } else { '' }
        AutoHint = if ($definition.ContainsKey('AutoHint')) { [string]$definition.AutoHint } else { '' }
        ConfigKey = if ($definition.ContainsKey('ConfigKey')) { [string]$definition.ConfigKey } else { [string]$definition.Flag }
        Derived = $derived
        Mode = $mode
        Editor = $editor
        ListFlag = $listFlag
        ListCount = $listCount
        CanToggle = ($usable -and ([string]::IsNullOrWhiteSpace($listFlag) -or $listCount -gt 0))
        ScriptIndex = -1
        ScriptAdmin = $false
        TypeLabel = $typeLabel
        Gated = $gated
        ToggleWhenParentOff = $toggleWhenParentOff
        CoupledOption = $coupledOptionFlag
        RequiresElevation = $requiresElevation
        RequiresAvailable = $requiresAvailable
        Enabled = $enabled
        Usable = $usable
        Effective = $effective
        UnavailableReason = $unavailableReason
        DependencyText = $dependencyText
        StatusText = $statusText
        TimeoutText = if ($step -and [int]$step.timeout -ne 0) { "$([int]$step.timeout)m" } else { 'kein' }
    }
}

function Get-TuiDetailOptionList {
    <#
    .SYNOPSIS
        Liefert alle Optionen der Detaileinstellungen eines Hauptpunkts.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [string]$StepId
    )

    $optionCount = 0
    if ($StepId -eq 'AdditionalPrograms') {
        $catalog = @($State.additionalProgramCatalog | Where-Object { $null -ne $_ })
        $programOptions = @()
        for ($programIndex = 0; $programIndex -lt $catalog.Count; $programIndex++) {
            $programOptions += Get-TuiAdditionalProgramDetailDescriptor -State $State -Index $programIndex
        }
        return $programOptions
    }
    elseif ($StepId -eq 'UserScripts') {
        $optionCount = [Math]::Max(1, @($State.userScripts | Where-Object { $null -ne $_ }).Count)
    }
    else {
        $optionCount = @(Get-TuiDetailOptionDefinition | Where-Object { $_.StepId -eq $StepId }).Count
    }
    $result = @()
    for ($i = 0; $i -lt $optionCount; $i++) {
        $result += Get-TuiDetailOptionDescriptor -State $State -StepId $StepId -Index $i
    }
    return $result
}

function Get-TuiAggregateDefinition {
    <#
    .SYNOPSIS
        Liefert die zusammengefassten Drei-Zustands-Knoten der TUI.

    .DESCRIPTION
        Ein Aggregat fasst ausschliesslich gekoppelte Detailoptionen
        zusammen. Unabhaengige Optionen (IndependentWhenParentOff oder
        ToggleWhenParentOff) sind nicht enthalten und beeinflussen den
        Hauptpunkt daher weder als [x] noch als [·].
    #>
    [CmdletBinding()]
    param()

    $bloatwareFlags = @(
        'bloatwareNvidiaApp', 'bloatwareNvidiaHdAudio', 'bloatwareGameBar', 'bloatwareXbox',
        'bloatwareXboxService', 'bloatwareEdgeGameBar', 'bloatwareM365Companions', 'bloatwareCortana',
        'bloatwareTeamsClassic', 'bloatwareTeamsMachineWide', 'bloatwareWsa', 'bloatwareAmazonAppstore',
        'bloatwareSkype', 'bloatwareXboxConsoleCompanion', 'bloatwareWordPad', 'bloatwarePowerShell2'
    )
    return @(
        @{ Key = 'step:AdditionalPrograms'; Kind = 'Step'; StepId = 'AdditionalPrograms'; Dynamic = 'AdditionalPrograms'; Members = @() }
        @{ Key = 'step:Bloatware'; Kind = 'Step'; StepId = 'Bloatware'; Dynamic = ''; Members = $bloatwareFlags }
        @{ Key = 'step:MikTex'; Kind = 'Step'; StepId = 'MikTex'; Dynamic = ''; Members = @('miktexPackageDatabase', 'miktexPackages', 'miktexFndb', 'lyxUpdate') }
        @{ Key = 'step:Games'; Kind = 'Step'; StepId = 'Games'; Dynamic = ''; Members = @('gameSteam', 'gameUbisoft', 'gameEpic', 'gameKnossos', 'gameMetaHorizon', 'gameSideQuest', 'gameRaiPal') }
        @{ Key = 'step:CliTools'; Kind = 'Step'; StepId = 'CliTools'; Dynamic = ''; Members = @('cliOpencode', 'cliOpencodePlugins', 'cliOpenspec', 'cliLlmfit', 'cliPi', 'cliPiExtensions', 'cliPester', 'cliPSScriptAnalyzer', 'cliJDownloader', 'cliBleachBit', 'cliOcct', 'cliReaAgents') }
        @{ Key = 'step:DiskCleanup'; Kind = 'Step'; StepId = 'DiskCleanup'; Dynamic = ''; Members = @('cleanupTempDirectories', 'cleanupRecycleBin', 'cleanupCleanMgr') }
        @{ Key = 'step:AvDefinitions'; Kind = 'Step'; StepId = 'AvDefinitions'; Dynamic = ''; Members = @('defenderSignatures', 'spybotUpdate') }
        @{ Key = 'step:UserScripts'; Kind = 'Step'; StepId = 'UserScripts'; Dynamic = 'UserScripts'; Members = @() }
        @{ Key = 'option:AvDefinitions:avSystemScan'; Kind = 'Option'; StepId = 'AvDefinitions'; Flag = 'avSystemScan'; MasterFlag = 'avSystemScan'; Members = @('defenderQuickScan', 'spybotScan') }
        @{ Key = 'option:Bloatware:bloatAutostart'; Kind = 'Option'; StepId = 'Bloatware'; Flag = 'bloatAutostart'; MasterFlag = ''; Members = @('bloatwareJavaAutoUpdater', 'bloatwareJackettService') }
    )
}

function Get-TuiAggregateByStep {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$StepId)
    $aggregate = @(Get-TuiAggregateDefinition | Where-Object {
            $_.Kind -eq 'Step' -and [string]$_.StepId -eq $StepId
        })
    if ($aggregate.Count -eq 0) { return $null }
    return $aggregate[0]
}

function Get-TuiAggregateByOption {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$StepId, [Parameter(Mandatory = $true)][string]$Flag)
    $aggregate = @(Get-TuiAggregateDefinition | Where-Object {
            $_.Kind -eq 'Option' -and [string]$_.StepId -eq $StepId -and [string]$_.Flag -eq $Flag
        })
    if ($aggregate.Count -eq 0) { return $null }
    return $aggregate[0]
}

function Get-TuiAggregateRawState {
    <#
    .SYNOPSIS
        Ermittelt [ ] (Off), [·] (Partial) oder [x] (Full) aus den Details.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param($State, [Parameter(Mandatory = $true)]$Aggregate)

    if ([string]$Aggregate.Kind -eq 'Option') {
        if (-not [string]::IsNullOrWhiteSpace([string]$Aggregate.MasterFlag)) {
            if (-not [bool]$State[[string]$Aggregate.MasterFlag]) { return 'Off' }
        }
        $active = 0
        foreach ($flag in @($Aggregate.Members)) {
            if ([bool]$State[[string]$flag]) { $active++ }
        }
        $total = @($Aggregate.Members).Count
        if ($total -eq 0 -or $active -eq 0) { return 'Off' }
        if ($active -eq $total) { return 'Full' }
        return 'Partial'
    }

    $index = Find-TuiStepIndex -State $State -Id ([string]$Aggregate.StepId)
    if ($index -lt 0 -or -not [bool]$State.steps[$index].enabled) { return 'Off' }
    if ([string]$Aggregate.Dynamic -eq 'AdditionalPrograms') {
        $catalog = @($State.additionalProgramCatalog | Where-Object { $null -ne $_ })
        if ($catalog.Count -eq 0) { return 'Full' }
        $disabled = @($State.additionalProgramsDisabled | ForEach-Object { [string]$_ })
        $active = 0
        foreach ($program in $catalog) {
            if ($disabled -notcontains [string]$program.Id) { $active++ }
        }
        if ($active -eq 0) { return 'Off' }
        if ($active -eq $catalog.Count) { return 'Full' }
        return 'Partial'
    }
    if ([string]$Aggregate.Dynamic -eq 'UserScripts') {
        $scripts = @($State.userScripts | Where-Object { $null -ne $_ })
        if ($scripts.Count -eq 0) { return 'Off' }
        $active = @($scripts | Where-Object { [bool]$_.enabled }).Count
        if ($active -eq 0) { return 'Off' }
        if ($active -eq $scripts.Count) { return 'Full' }
        return 'Partial'
    }
    $active = 0
    foreach ($flag in @($Aggregate.Members)) {
        if ([bool]$State[[string]$flag]) { $active++ }
    }
    $total = @($Aggregate.Members).Count
    if ($total -eq 0 -or $active -eq 0) { return 'Off' }
    if ($active -eq $total) { return 'Full' }
    return 'Partial'
}

function Get-TuiAggregateSnapshotData {
    [CmdletBinding()]
    param($State, [Parameter(Mandatory = $true)]$Aggregate)
    $snapshot = @{}
    if ([string]$Aggregate.Dynamic -eq 'AdditionalPrograms') {
        $snapshot.additionalProgramsDisabled = @($State.additionalProgramsDisabled | ForEach-Object { [string]$_ })
        return $snapshot
    }
    if ([string]$Aggregate.Dynamic -eq 'UserScripts') {
        $snapshot.userScriptsEnabled = @($State.userScripts | ForEach-Object { [bool]$_.enabled })
        return $snapshot
    }
    $values = @{}
    foreach ($flag in @($Aggregate.Members)) { $values[[string]$flag] = [bool]$State[[string]$flag] }
    $snapshot.flags = $values
    return $snapshot
}

function Update-TuiPartialSnapshots {
    <#
    .SYNOPSIS
        Merkt die letzte gemischte Detailauswahl je Aggregat.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Benennt die gesammelten Teilauswahl-Snapshots.')]
    [CmdletBinding()]
    param($State)
    if (-not $State.ContainsKey('partialSnapshots')) { $State.partialSnapshots = @{} }
    foreach ($aggregate in (Get-TuiAggregateDefinition)) {
        if ((Get-TuiAggregateRawState -State $State -Aggregate $aggregate) -eq 'Partial') {
            $State.partialSnapshots[[string]$aggregate.Key] = Get-TuiAggregateSnapshotData -State $State -Aggregate $aggregate
        }
    }
}

function Set-TuiAggregateState {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.')]
    [CmdletBinding()]
    param(
        $State,
        [Parameter(Mandatory = $true)]$Aggregate,
        [Parameter(Mandatory = $true)][ValidateSet('Off', 'Partial', 'Full')][string]$Mode,
        $Snapshot = $null
    )

    if ([string]$Aggregate.Kind -eq 'Option') {
        $turnOn = $Mode -ne 'Off'
        if (-not [string]::IsNullOrWhiteSpace([string]$Aggregate.MasterFlag)) {
            if ([string]$Aggregate.MasterFlag -eq 'avSystemScan') {
                Set-TuiAvSystemScan -State $State -Enabled $turnOn
            }
            else {
                $State[[string]$Aggregate.MasterFlag] = $turnOn
            }
        }
        foreach ($flag in @($Aggregate.Members)) {
            if ($Mode -eq 'Full') { $State[[string]$flag] = $true }
            elseif ($Mode -eq 'Off' -and [string]::IsNullOrWhiteSpace([string]$Aggregate.MasterFlag)) { $State[[string]$flag] = $false }
            elseif ($Mode -eq 'Partial' -and $null -ne $Snapshot -and $Snapshot.ContainsKey('flags')) {
                $State[[string]$flag] = [bool]$Snapshot.flags[[string]$flag]
            }
        }
        if ($Mode -eq 'Off' -and -not [string]::IsNullOrWhiteSpace([string]$Aggregate.MasterFlag)) {
            # Der Master-Schalter deaktiviert die Scanarten; ihre Einzelwerte
            # bleiben wie bisher als gespeicherte Detailauswahl erhalten.
        }
        Update-TuiDependency -State $State
        return
    }

    $index = Find-TuiStepIndex -State $State -Id ([string]$Aggregate.StepId)
    if ($index -lt 0) { return }
    if ($Mode -eq 'Off') {
        Reset-TuiStepDisableSideEffects -State $State -StepId ([string]$Aggregate.StepId)
        $State.steps[$index].enabled = $false
        Update-TuiDependency -State $State
        return
    }
    $State.steps[$index].enabled = $true
    if ([string]$Aggregate.Dynamic -eq 'AdditionalPrograms') {
        if ($Mode -eq 'Full') { $State.additionalProgramsDisabled = @() }
        elseif ($null -ne $Snapshot -and $Snapshot.ContainsKey('additionalProgramsDisabled')) {
            $State.additionalProgramsDisabled = @($Snapshot.additionalProgramsDisabled)
        }
    }
    elseif ([string]$Aggregate.Dynamic -eq 'UserScripts') {
        $scripts = @($State.userScripts | Where-Object { $null -ne $_ })
        for ($scriptIndex = 0; $scriptIndex -lt $scripts.Count; $scriptIndex++) {
            if ($Mode -eq 'Full') { $scripts[$scriptIndex].enabled = $true }
            elseif ($null -ne $Snapshot -and $Snapshot.ContainsKey('userScriptsEnabled') -and $scriptIndex -lt @($Snapshot.userScriptsEnabled).Count) {
                $scripts[$scriptIndex].enabled = [bool]$Snapshot.userScriptsEnabled[$scriptIndex]
            }
        }
    }
    else {
        foreach ($flag in @($Aggregate.Members)) {
            if ($Mode -eq 'Full') { $State[[string]$flag] = $true }
            elseif ($Mode -eq 'Partial' -and $null -ne $Snapshot -and $Snapshot.ContainsKey('flags')) {
                $State[[string]$flag] = [bool]$Snapshot.flags[[string]$flag]
            }
        }
    }
    Update-TuiDependency -State $State
}

function Invoke-TuiAggregateSpace {
    [CmdletBinding()]
    param($State, [Parameter(Mandatory = $true)]$Aggregate)
    $current = Get-TuiAggregateRawState -State $State -Aggregate $Aggregate
    $next = 'Full'
    if ($current -eq 'Full') { $next = 'Off' }
    elseif ($current -eq 'Partial') { $next = 'Full' }
    elseif ($current -eq 'Off') {
        if ($State.partialSnapshots.ContainsKey([string]$Aggregate.Key)) { $next = 'Partial' }
        else { $next = 'Full' }
    }
    $snapshot = $null
    if ($next -eq 'Partial') { $snapshot = $State.partialSnapshots[[string]$Aggregate.Key] }
    Set-TuiAggregateState -State $State -Aggregate $Aggregate -Mode $next -Snapshot $snapshot
    return $next
}

function Reset-TuiStepDisableSideEffects {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Benennt die Nebenwirkungen beim Abwaehlen eines Schritts.')]
    [CmdletBinding()]
    param($State, [Parameter(Mandatory = $true)][string]$StepId)
    if ($StepId -eq 'WinUpdate') { $State.winUpdateCache = $false }
    foreach ($definition in (Get-TuiDetailOptionDefinition)) {
        if ([string]$definition.StepId -ne $StepId) { continue }
        if (-not $definition.ContainsKey('ToggleWhenParentOff')) { continue }
        if (-not [bool]$definition.ToggleWhenParentOff) { continue }
        $State[[string]$definition.Flag] = $false
    }
}

function Get-TuiStepPresentationState {
    <#
    .SYNOPSIS
        Liefert den sichtbaren Zustand eines Hauptpunkts (Off/Partial/Full).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param($State, [Parameter(Mandatory = $true)][string]$StepId)
    $index = Find-TuiStepIndex -State $State -Id $StepId
    if ($index -lt 0 -or -not (Test-TuiStepAvailable -State $State -Index $index)) { return 'Off' }
    $aggregate = Get-TuiAggregateByStep -StepId $StepId
    if ($null -ne $aggregate) { return (Get-TuiAggregateRawState -State $State -Aggregate $aggregate) }
    if ([bool]$State.steps[$index].enabled) { return 'Full' }
    return 'Off'
}

function Test-TuiStepPartialActive {
    <#
    .SYNOPSIS
        Prueft, ob ein Hauptpunkt sichtbar den Zustand [·] hat.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [string]$StepId
    )

    return ((Get-TuiStepPresentationState -State $State -StepId $StepId) -eq 'Partial')
}

function Set-TuiDetailOptionToggle {
    <#
    .SYNOPSIS
        Schaltet die aktuell markierte Option der Detaileinstellungen um.

    .DESCRIPTION
        Liefert 'weiter' oder 'detail-suggestion', wenn ein System-Scan das
        Definitionen-Update als Vorschlag mit aktiviert hat.
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [string]$StepId,

        [Parameter(Mandatory = $true)]
        [int]$Index
    )

    $descriptor = Get-TuiDetailOptionDescriptor -State $State -StepId $StepId -Index $Index
    if ($null -eq $descriptor -or -not $descriptor.Usable) { return 'weiter' }
    if (-not [string]::IsNullOrWhiteSpace([string]$descriptor.ListFlag) -and [int]$descriptor.ListCount -eq 0) { return 'weiter' }
    if ($descriptor.PSObject.Properties.Name -contains 'ProgramId' -and -not [string]::IsNullOrWhiteSpace([string]$descriptor.ProgramId)) {
        $programId = [string]$descriptor.ProgramId
        $disabledIds = @($State.additionalProgramsDisabled | ForEach-Object { [string]$_ } | Where-Object { $_ -ine $programId })
        if ([bool]$descriptor.Enabled) {
            $disabledIds = @($disabledIds) + $programId
        }
        $State.additionalProgramsDisabled = @($disabledIds)
        Update-TuiDependency -State $State
        Update-TuiPartialSnapshots -State $State
        return 'weiter'
    }
    if ([string]$descriptor.Editor -eq 'UserScriptList') {
        if ([int]$descriptor.ScriptIndex -lt 0) { return 'weiter' }
        $script = $State.userScripts[[int]$descriptor.ScriptIndex]
        if ($null -eq $script) { return 'weiter' }
        $script.enabled = -not [bool]$script.enabled
        Update-TuiDependency -State $State
        Update-TuiPartialSnapshots -State $State
        return 'weiter'
    }

    if ($descriptor.Derived) {
        $newMode = if ($descriptor.Effective) { 'off' } else { 'on' }
        $State[$descriptor.Flag] = $newMode
        Update-TuiDependency -State $State
        return 'weiter'
    }

    if ($descriptor.Flag -eq 'spybotScan') {
        $next = -not [bool]$State.spybotScan
        $State.spybotScan = $next
        if ($next -and -not [bool]$State.spybotUpdate) {
            $State.spybotUpdate = $true
            Update-TuiDependency -State $State
            Update-TuiPartialSnapshots -State $State
            return 'detail-suggestion'
        }
        Update-TuiDependency -State $State
        Update-TuiPartialSnapshots -State $State
        return 'weiter'
    }

    $newValue = -not [bool]$State[$descriptor.Flag]
    $State[$descriptor.Flag] = $newValue
    if ($descriptor.Flag -eq 'dismRestoreHealth' -and $newValue) {
        $sfcIndex = Find-TuiStepIndex -State $State -Id 'Sfc1'
        if ($sfcIndex -ge 0) { $State.steps[$sfcIndex].enabled = $true }
    }
    Update-TuiDependency -State $State
    Update-TuiPartialSnapshots -State $State
    return 'weiter'
}

function New-TuiState {
    <#
    .SYNOPSIS
        Erzeugt einen frischen TUI-Zustand mit den Standardwerten.

    .EXAMPLE
        $state = New-TuiState
    #>
    # Reine Zustandserzeugung im Speicher, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [bool]$ElevationAvailable = $true,
        [bool]$WslAvailable = $true,
        [bool]$WslPasswordRequired = $false,
        [string]$WslBlockedReason = '',
        [bool]$DisableWatchdog = $false,
        [hashtable]$BlockedSteps = @{},
        [bool]$MikTexRequiresElevation = $true,
        [bool]$StartBlocked = $false,
        [string]$StartBlockedReason = '',
        [object[]]$AdditionalProgramCatalog = @()
    )

    $state = @{
        steps = @(Get-TuiStepDefinition)
        javaStop = $false
        storeExt = $false
        winUpdateCache = $false
        avSystemScan = $false
        spybotScan = $false
        spybotUpdate = $true
        condaAllEnvironments = $true
        cleanupOldLogs = $false
        cleanupCustomDirectories = @(New-TuiCustomDirectoryEntry -Path (Get-TuiDefaultCustomCleanupDirectory) -EmptyOnly $false)
        cleanupCustomDirectoriesEnabled = $true
        additionalProgramCatalog = @($AdditionalProgramCatalog)
        additionalProgramsDisabled = @()
        userScripts = @(Get-TuiDefaultUserScriptList)
        editor = $null
        sfcSecondPass = 'auto'
        devCache = 'auto'
        elevationAvailable = $ElevationAvailable
        mikTexRequiresElevation = $MikTexRequiresElevation
        wslAvailable = $WslAvailable
        wslPasswordRequired = $WslPasswordRequired
        wslBlockedReason = $WslBlockedReason
        watchdogDisabled = $DisableWatchdog
        blockedSteps = $BlockedSteps
        startBlocked = $StartBlocked
        startBlockedReason = $StartBlockedReason
        dismRestoreHealth = $false
        dismTimeout = 25
        cursor = 0
        pane = 0
        prevCursor = 0
        page = 'main'
        detailStep = ''
        detailCursor = 0
        partialSnapshots = @{}
    }
    foreach ($definition in (Get-TuiDetailOptionDefinition)) {
        if (-not $state.ContainsKey($definition.Flag)) {
            if ($definition.ContainsKey('Default')) {
                $state[$definition.Flag] = $definition.Default
            }
            else {
                $state[$definition.Flag] = $false
            }
        }
    }
    return $state
}

function Find-TuiStepIndex {
    <#
    .SYNOPSIS
        Ermittelt die Zeilennummer eines Schritts anhand seiner Id.

    .DESCRIPTION
        Liefert -1, wenn die Id nicht vorkommt.

    .EXAMPLE
        Find-TuiStepIndex -State $state -Id 'AvDefinitions'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [string]$Id
    )

    for ($i = 0; $i -lt $State.steps.Count; $i++) {
        if ($State.steps[$i].id -eq $Id) { return $i }
    }
    return -1
}

function Set-TuiAvSystemScan {
    <#
    .SYNOPSIS
        Schaltet die Unteroption 'Systemscan durchführen' um und passt das Zeitlimit an.

    .DESCRIPTION
        Die Unteroption 'Systemscan durchführen' erhoeht den Vorgabewert des
        Timeouts von 'AV- und Spyware-Definitionen' um 35 Minuten (11 -> 46).
        Wird sie wieder abgewaehlt, sinkt das Zeitlimit um 35 Minuten, aber
        nie unter den Standardwert von 11 Minuten. Ein manuell mit Cursor
        links/rechts gesetzter Wert bleibt sonst erhalten.

    .EXAMPLE
        Set-TuiAvSystemScan -State $state -Enabled $true
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [bool]$Enabled
    )

    if ([bool]$State.avSystemScan -eq $Enabled) { return }

    $index = Find-TuiStepIndex -State $State -Id 'AvDefinitions'
    if ($index -ge 0) {
        $step = $State.steps[$index]
        $bonus = 35
        if ($step.ContainsKey('scanBonus')) { $bonus = [int]$step.scanBonus }
        $defaultTimeout = 11
        if ($step.ContainsKey('defaultTimeout')) { $defaultTimeout = [int]$step.defaultTimeout }

        if ($Enabled) {
            $step.timeout = [int]$step.timeout + $bonus
        }
        else {
            $step.timeout = [Math]::Max($defaultTimeout, [int]$step.timeout - $bonus)
        }
    }

    $State.avSystemScan = $Enabled
}

function Test-TuiStepAvailable {
    <#
    .SYNOPSIS
        Prueft, ob ein Schritt in diesem Lauf ausfuehrbar ist.

    .DESCRIPTION
        Ohne UAC-Freigabe (State-Feld 'elevationAvailable' ist falsch) sind
        Schritte mit 'requiresElevation' nicht verfuegbar. Sie werden in der
        TUI als abgewaehlt dargestellt und lassen sich nicht einschalten; die
        gespeicherte Auswahl bleibt aber erhalten.

        Schritte im Feld 'blockedSteps' sind fuer diesen Lauf gesperrt, etwa
        SFC und DISM bei aktivem Windows-Servicing. Auch sie erscheinen
        abgewaehlt, ohne die gespeicherte Auswahl zu veraendern.

        MiKTeX bildet einen Sonderfall: Ein Benutzer-Setup laeuft ohne
        Administratorrechte, ein Shared-Setup nicht. Das Feld
        'mikTexRequiresElevation' des Zustands ueberschreibt deshalb den
        statischen Wert aus der Schrittdefinition.

        Im reinen Konfigurationsmodus eines aktiven parallelen Laufs
        ('startBlocked') sind keine Schritte gesperrt, weil der Start ohnehin
        ausgesetzt ist; dort bleiben alle Auswahlpunkte aenderbar.

    .EXAMPLE
        Test-TuiStepAvailable -State $state -Index 0
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [int]$Index
    )

    if ($Index -lt 0 -or $Index -ge $State.steps.Count) { return $false }
    if ($State.blockedSteps -and $State.blockedSteps.ContainsKey([string]$State.steps[$Index].id)) { return $false }
    $requiresElevation = [bool]$State.steps[$Index].requiresElevation
    if ($State.steps[$Index].id -eq 'MikTex' -and $State.ContainsKey('mikTexRequiresElevation')) {
        $requiresElevation = [bool]$State.mikTexRequiresElevation
    }
    if ([bool]$State.elevationAvailable) { return $true }
    return -not $requiresElevation
}

function Get-TuiOptionRow {
    <#
    .SYNOPSIS
        Liefert die Zeilennummern aller Schritte mit Unteroption.

    .EXAMPLE
        Get-TuiOptionRow -State $state
    #>
    [CmdletBinding()]
    [OutputType([int[]])]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    $rows = @()
    foreach ($definition in (Get-TuiOptionDefinition)) {
        $index = Find-TuiStepIndex -State $State -Id $definition.StepId
        if ($index -ge 0) { $rows += $index }
    }
    return @($rows | Sort-Object)
}

function Get-NearestOptionRow {
    <#
    .SYNOPSIS
        Liefert die naechste Zeile mit Unteroption ab dem Cursor.

    .DESCRIPTION
        Springt beim Wechsel in die rechte Spalte zur naechsten Zeile mit
        Unteroption; gibt es keine mehr, wird die letzte genommen.

    .EXAMPLE
        Get-NearestOptionRow -Cursor 5 -OptionRows @(6, 8, 13, 16, 17)
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int]$Cursor,

        [Parameter(Mandatory = $true)]
        [int[]]$OptionRows
    )

    foreach ($row in $OptionRows) {
        if ($row -ge $Cursor) { return $row }
    }
    return $OptionRows[-1]
}

function Get-TuiOptionAggregateState {
    <#
    .SYNOPSIS
        Ermittelt den Sammelzustand einer Hauptbild-Unteroption aus ihren Kindern.

    .DESCRIPTION
        Optionen mit 'Children' fassen die in der Detailliste enthaltenen
        Schalter zusammen. Der Zustand ist aktiv, sobald mindestens ein Kind
        aktiv ist; 'Partial' ist wahr, wenn nur ein Teil der Kinder aktiv ist.
        Ist 'MasterFlag' gesetzt, zaehlen die Kinder nur, wenn der Schalter
        dieses Flags aktiv ist (Systemscan durchfuehren: Defender-Schnellscan
        und Spybot-Systemscan).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        $Definition
    )

    if (-not $Definition.ContainsKey('Children') -or @($Definition.Children).Count -eq 0) {
        return [pscustomobject]@{
            Enabled = [bool]$State[$Definition.Flag]
            Partial = $false
            Children = @()
        }
    }

    $children = @($Definition.Children)
    $aggregate = Get-TuiAggregateByOption -StepId ([string]$Definition.StepId) -Flag ([string]$Definition.Flag)
    if ($null -ne $aggregate) {
        $rawState = Get-TuiAggregateRawState -State $State -Aggregate $aggregate
        return [pscustomobject]@{
            Enabled = ($rawState -ne 'Off')
            Partial = ($rawState -eq 'Partial')
            Children = $children
        }
    }
    $masterEnabled = $true
    if ($Definition.ContainsKey('MasterFlag')) {
        $masterEnabled = [bool]$State[[string]$Definition.MasterFlag]
    }
    $active = 0
    if ($masterEnabled) {
        foreach ($childFlag in $children) {
            if ([bool]$State[$childFlag]) { $active++ }
        }
    }
    return [pscustomobject]@{
        Enabled = ($active -gt 0)
        Partial = ($active -gt 0 -and $active -lt $children.Count)
        Children = $children
    }
}

function Get-TuiOptionDescriptor {
    <#
    .SYNOPSIS
        Liefert die Unteroption einer Zeile (oder $null).

    .DESCRIPTION
        Das Ergebnis enthaelt Id, Flag, Label, den aktuellen Wert und ob die
        Unteroption bedienbar ist (Hauptpunkt aktiv, Erhoehung vorhanden).
        Bei Sammeloptionen mit Kindern kommt Partial hinzu.

    .EXAMPLE
        Get-TuiOptionDescriptor -State $state -Index 15
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [int]$Index
    )

    if ($Index -lt 0 -or $Index -ge $State.steps.Count) { return $null }

    $id = $State.steps[$Index].id
    foreach ($definition in (Get-TuiOptionDefinition)) {
        if ($definition.StepId -eq $id) {
            $aggregate = Get-TuiOptionAggregateState -State $State -Definition $definition
            $enabled = [bool]$aggregate.Enabled
            $optionRequiresElevation = [bool]$definition.RequiresElevation
            $optionAvailable = -not ($optionRequiresElevation -and -not [bool]$State.elevationAvailable)
            $stepAvailable = Test-TuiStepAvailable -State $State -Index $Index
            $stepEnabled = [bool]$State.steps[$Index].enabled

            $usable = $optionAvailable
            $effective = $enabled -and $optionAvailable
            if ($definition.ContainsKey('RequiresAvailable') -and [bool]$definition.RequiresAvailable) {
                $usable = $usable -and $stepAvailable
                $effective = $effective -and $stepAvailable
            }
            if ($definition.Gated) {
                $usable = $usable -and $stepEnabled -and $stepAvailable
                $effective = $effective -and $stepEnabled -and $stepAvailable
            }

            return [pscustomobject]@{
                Id = $id
                Flag = $definition.Flag
                Label = $definition.Label
                Enabled = $enabled
                Partial = ([bool]$aggregate.Partial -and $effective)
                Children = @($aggregate.Children)
                Usable = $usable
                Gated = [bool]$definition.Gated
                RequiresElevation = $optionRequiresElevation
                Effective = $effective
            }
        }
    }
    return $null
}

function Update-TuiDependency {
    <#
    .SYNOPSIS
        Setzt Abhaengigkeiten zwischen Hauptpunkten und Unteroptionen durch.

    .DESCRIPTION
        Unteroptionen werden abgeschaltet, wenn ihr Hauptpunkt nicht laeuft.
        DISM ist eine Unteroption von SFC ScanNow; ist sie aktiv, bleibt SFC
        davor eingeschaltet. Den zweiten SFC-Durchlauf steuert das Skript
        anhand des Reparaturergebnisses, nicht die TUI.

    .EXAMPLE
        Update-TuiDependency -State $state
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    # SFC und DISM sind unabhaengig waehlbar. Die TUI schaltet SFC nur beim
    # Einschalten von DISM automatisch mit ein; ein spaeteres Abwaehlen von
    # SFC laesst DISM aktiv. Deshalb gibt es hier keine Zwangsbeziehung.

    foreach ($definition in (Get-TuiOptionDefinition)) {
        if (-not $definition.Gated) { continue }
        $index = Find-TuiStepIndex -State $State -Id $definition.StepId
        if ($index -lt 0) { continue }
        if (-not $State.steps[$index].enabled) {
            # Wird der System-Scan durch das Abwaehlen des Hauptpunkts
            # automatisch beendet, faellt auch sein Zeitaufschlag weg.
            if ($definition.Flag -eq 'avSystemScan' -and [bool]$State.avSystemScan) {
                Set-TuiAvSystemScan -State $State -Enabled $false
            }
            $State[$definition.Flag] = $false
        }
    }

    # Detaileinstellungen: gekoppelte Unteroptionen folgen ihrem Hauptpunkt.
    # Punkt 18 (winUpdateCache) ist bewusst entkoppelt und bleibt auch bei
    # abgewaehltem Windows Update isoliert waehlbar; das Abwaehlen des
    # Hauptpunkts setzt ihn direkt beim Umschalten zurueck. Optionen mit
    # ToggleWhenParentOff bleiben bei ausgeschaltetem Hauptpunkt manuell
    # aktivierbar und werden ebenfalls direkt beim Abwaehlen zurueckgesetzt.
    foreach ($definition in (Get-TuiDetailOptionDefinition)) {
        if (-not $definition.ContainsKey('Gated') -or -not [bool]$definition.Gated) { continue }
        if ($definition.ContainsKey('ToggleWhenParentOff') -and [bool]$definition.ToggleWhenParentOff) { continue }
        $index = Find-TuiStepIndex -State $State -Id $definition.StepId
        if ($index -lt 0) { continue }
        if (-not $State.steps[$index].enabled) {
            $State[$definition.Flag] = $false
        }
    }

    # Benutzerdefinierte Verzeichnisse: ohne Eintrag bleibt der Punkt aus.
    foreach ($definition in (Get-TuiDetailOptionDefinition)) {
        if (-not $definition.ContainsKey('ListFlag')) { continue }
        if (@($State[[string]$definition.ListFlag]).Count -eq 0) {
            $State[$definition.Flag] = $false
        }
    }
}

function ConvertTo-TuiConfigObject {
    <#
    .SYNOPSIS
        Wandelt den TUI-Zustand in das Konfigurationsobjekt (JSON-Form).

    .EXAMPLE
        ConvertTo-TuiConfigObject -State $state | ConvertTo-Json -Depth 5
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    $steps = @()
    foreach ($step in $State.steps) {
        $steps += [ordered]@{ id = $step.id; name = $step.name; group = $step.group; enabled = $step.enabled; timeout = $step.timeout }
    }

    $config = [ordered]@{
        steps = $steps
    }
    foreach ($definition in (Get-TuiDetailOptionDefinition)) {
        $key = [string]$definition.ConfigKey
        if ($key.Contains('[')) { continue }
        if ($definition.ContainsKey('Derived') -and [bool]$definition.Derived) {
            $config[$key] = [string]$State[$definition.Flag]
        }
        else {
            $config[$key] = [bool]$State[$definition.Flag]
        }
    }
    $config['avSystemScan'] = [bool]$State.avSystemScan
    $customDirectoryEntries = @()
    foreach ($directoryEntry in @($State.cleanupCustomDirectories)) {
        if ($null -eq $directoryEntry) { continue }
        if ($directoryEntry -is [string]) {
            $customDirectoryEntries += [ordered]@{ path = [string]$directoryEntry; emptyOnly = $false }
        }
        else {
            $customDirectoryEntries += [ordered]@{ path = [string]$directoryEntry.path; emptyOnly = [bool]$directoryEntry.emptyOnly }
        }
    }
    $config['cleanupCustomDirectories'] = @($customDirectoryEntries)
    $config['additionalProgramsDisabled'] = @($State.additionalProgramsDisabled | ForEach-Object { [string]$_ })
    $scriptEntries = @()
    foreach ($script in @($State.userScripts)) {
        if ($null -eq $script) { continue }
        $scriptEntries += [ordered]@{
            name = [string]$script.name
            path = [string]$script.path
            admin = [bool]$script.admin
            enabled = [bool]$script.enabled
            parameters = if ($script.PSObject.Properties.Name -contains 'parameters') { [string]$script.parameters } else { '' }
        }
    }
    $config['userScripts'] = @($scriptEntries)
    return $config
}

function Export-TuiConfig {
    <#
    .SYNOPSIS
        Schreibt den TUI-Zustand als JSON-Konfiguration.

    .EXAMPLE
        Export-TuiConfig -State $state -Path '.\WinMaintenance.json'
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not $PSCmdlet.ShouldProcess($Path, 'TUI-Konfiguration schreiben')) { return }

    $directory = Split-Path -Parent $Path
    if ($directory -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $json = ConvertTo-TuiConfigObject -State $State | ConvertTo-Json -Depth 5
    Set-Content -LiteralPath $Path -Value $json -Encoding UTF8
}

function Test-TuiConfigObject {
    <#
    .SYNOPSIS
        Prueft ein Konfigurationsobjekt auf das aktuelle JSON-Schema.

    .DESCRIPTION
        Akzeptiert nur die vollstaendige aktuelle Struktur: alle Schritte mit
        id, name, group, enabled und timeout sowie alle Detailoptionen in der
        erwarteten Schreibweise. Alte oder unvollstaendige Schemata gelten als
        ungueltig und werden nicht uebernommen.

    .EXAMPLE
        Test-TuiConfigObject -Config $config

    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowNull()]
        $Config
    )

    if ($null -eq $Config -or $Config -isnot [pscustomobject]) { return $false }

    $expectedKeys = @('steps', 'avSystemScan', 'cleanupCustomDirectories', 'additionalProgramsDisabled', 'userScripts')
    foreach ($definition in (Get-TuiDetailOptionDefinition)) {
        $key = [string]$definition.ConfigKey
        if ($key.Contains('[')) { continue }
        if ($expectedKeys -notcontains $key) { $expectedKeys += $key }
    }
    $actualPropertyNames = @($Config.PSObject.Properties | ForEach-Object { $_.Name })
    if ($actualPropertyNames.Count -ne $expectedKeys.Count) { return $false }
    foreach ($key in $expectedKeys) {
        if ($actualPropertyNames -notcontains $key) { return $false }
    }

    if ($null -eq $Config.steps -or $Config.steps -isnot [System.Array]) { return $false }
    $entries = @($Config.steps)
    $expectedStepIds = @(Get-TuiStepDefinition | ForEach-Object { [string]$_.id })
    if ($entries.Count -ne $expectedStepIds.Count) { return $false }
    $seenIds = @{}
    foreach ($entry in $entries) {
        if ($null -eq $entry -or $entry -isnot [pscustomobject]) { return $false }
        $entryPropertyNames = @($entry.PSObject.Properties | ForEach-Object { $_.Name })
        if ($entryPropertyNames.Count -ne 5) { return $false }
        foreach ($propertyName in @('id', 'name', 'group', 'enabled', 'timeout')) {
            if ($entryPropertyNames -notcontains $propertyName) { return $false }
        }
        $stepId = [string]$entry.id
        if ([string]::IsNullOrWhiteSpace($stepId)) { return $false }
        if ($expectedStepIds -notcontains $stepId) { return $false }
        if ($seenIds.ContainsKey($stepId)) { return $false }
        if ($entry.name -isnot [string] -or $entry.group -isnot [string]) { return $false }
        if ($entry.enabled -isnot [bool]) { return $false }
        if (-not ($entry.timeout -is [int] -or $entry.timeout -is [long])) { return $false }
        if ([int64]$entry.timeout -lt 0 -or [int64]$entry.timeout -gt 1440) { return $false }
        $seenIds[$stepId] = $true
    }

    foreach ($definition in (Get-TuiDetailOptionDefinition)) {
        $key = [string]$definition.ConfigKey
        if ($key.Contains('[')) { continue }
        $value = $Config.PSObject.Properties[$key].Value
        if ($definition.ContainsKey('Derived') -and [bool]$definition.Derived) {
            if ($value -isnot [string] -or $value -notin @('auto', 'on', 'off')) { return $false }
        }
        else {
            if ($value -isnot [bool]) { return $false }
        }
    }

    $customDirectoryValue = $Config.PSObject.Properties['cleanupCustomDirectories'].Value
    if ($null -eq $customDirectoryValue -or $customDirectoryValue -isnot [System.Array]) { return $false }
    foreach ($directoryEntry in @($customDirectoryValue)) {
        if ($null -eq $directoryEntry -or $directoryEntry -isnot [pscustomobject]) { return $false }
        $directoryKeys = @($directoryEntry.PSObject.Properties | ForEach-Object { $_.Name })
        if ($directoryKeys.Count -ne 2) { return $false }
        foreach ($directoryKey in @('path', 'emptyOnly')) {
            if ($directoryKeys -notcontains $directoryKey) { return $false }
        }
        if ($directoryEntry.path -isnot [string] -or [string]::IsNullOrWhiteSpace($directoryEntry.path)) { return $false }
        if ($directoryEntry.emptyOnly -isnot [bool]) { return $false }
    }

    $additionalProgramValue = $Config.PSObject.Properties['additionalProgramsDisabled'].Value
    if ($null -eq $additionalProgramValue -or $additionalProgramValue -isnot [System.Array]) { return $false }
    foreach ($programId in @($additionalProgramValue)) {
        if ($programId -isnot [string] -or [string]::IsNullOrWhiteSpace($programId)) { return $false }
    }

    $userScriptValue = $Config.PSObject.Properties['userScripts'].Value
    if ($null -eq $userScriptValue -or $userScriptValue -isnot [System.Array]) { return $false }
    foreach ($scriptEntry in @($userScriptValue)) {
        if ($null -eq $scriptEntry -or $scriptEntry -isnot [pscustomobject]) { return $false }
        $scriptKeys = @($scriptEntry.PSObject.Properties | ForEach-Object { $_.Name })
        if ($scriptKeys.Count -ne 5) { return $false }
        foreach ($scriptKey in @('name', 'path', 'admin', 'enabled', 'parameters')) {
            if ($scriptKeys -notcontains $scriptKey) { return $false }
        }
        if ($scriptEntry.name -isnot [string] -or [string]::IsNullOrWhiteSpace($scriptEntry.name)) { return $false }
        if ($scriptEntry.path -isnot [string] -or [string]::IsNullOrWhiteSpace($scriptEntry.path)) { return $false }
        if ($scriptEntry.admin -isnot [bool] -or $scriptEntry.enabled -isnot [bool]) { return $false }
        if ($scriptEntry.parameters -isnot [string]) { return $false }
    }
    return $true
}

function Import-TuiConfig {
    <#
    .SYNOPSIS
        Uebernimmt eine vorhandene JSON-Konfiguration in den TUI-Zustand.

    .DESCRIPTION
        Prueft die Datei auf das aktuelle JSON-Schema. Ungueltige, unlesbare
        oder veraltete Dateien werden verworfen; der Zustand bleibt dann auf
        seinen Standardwerten, und die Rueckgabe meldet Invalid = $true mit
        einer kurzen Meldung fuer die TUI. Eine fehlende Datei ist kein Fehler.

    .EXAMPLE
        Import-TuiConfig -State $state -Path '.\WinMaintenance.json'

    .OUTPUTS
        PSCustomObject mit Loaded, Invalid und Message.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return [pscustomobject]@{ Loaded = $false; Invalid = $false; Message = '' }
    }

    $config = $null
    try {
        $config = (Get-Content -LiteralPath $Path -Raw -Encoding UTF8 -ErrorAction Stop) | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        $config = $null
    }
    if ($null -eq $config -or -not (Test-TuiConfigObject -Config $config)) {
        return [pscustomobject]@{
            Loaded = $false
            Invalid = $true
            Message = 'Konfiguration ungueltig - Standardwerte werden verwendet.'
        }
    }

    $byId = @{}
    foreach ($entry in $config.steps) { $byId[[string]$entry.id] = $entry }
    foreach ($step in $State.steps) {
        $entry = $byId[$step.id]
        $step.enabled = [bool]$entry.enabled
        $step.timeout = [int]$entry.timeout
    }
    foreach ($definition in (Get-TuiDetailOptionDefinition)) {
        $configKey = [string]$definition.ConfigKey
        if ($configKey.Contains('[')) { continue }
        $value = $config.PSObject.Properties[$configKey].Value
        if ($definition.ContainsKey('Derived') -and [bool]$definition.Derived) {
            $State[$definition.Flag] = [string]$value
        }
        else {
            $State[$definition.Flag] = [bool]$value
        }
    }
    $State.avSystemScan = [bool]$config.avSystemScan
    $State.cleanupCustomDirectories = @(
        foreach ($directoryEntry in @($config.cleanupCustomDirectories)) {
            New-TuiCustomDirectoryEntry -Path ([string]$directoryEntry.path) -EmptyOnly ([bool]$directoryEntry.emptyOnly)
        }
    )
    if (@($State.cleanupCustomDirectories).Count -eq 0) {
        $State.cleanupCustomDirectoriesEnabled = $false
    }
    $State.additionalProgramsDisabled = @($config.additionalProgramsDisabled | ForEach-Object { [string]$_ })
    $importedScripts = @()
    foreach ($scriptEntry in @($config.userScripts)) {
        $importedScripts += New-TuiUserScriptEntry -Name ([string]$scriptEntry.name) -Path ([string]$scriptEntry.path) -Admin ([bool]$scriptEntry.admin) -Enabled ([bool]$scriptEntry.enabled) -Parameters ([string]$scriptEntry.parameters)
    }
    $State.userScripts = @($importedScripts)
    Update-TuiPartialSnapshots -State $State

    return [pscustomobject]@{ Loaded = $true; Invalid = $false; Message = '' }
}

function Reset-TuiState {
    <#
    .SYNOPSIS
        Setzt den Zustand auf die Standardwerte zurueck (F5).

    .EXAMPLE
        Reset-TuiState -State $state
    #>
    # Aendert nur den uebergebenen Speicherzustand, kein Systemzustand.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )

    $elevationAvailable = [bool]$State.elevationAvailable
    $mikTexRequiresElevation = [bool]$State.mikTexRequiresElevation
    $wslAvailable = [bool]$State.wslAvailable
    $wslPasswordRequired = [bool]$State.wslPasswordRequired
    $wslBlockedReason = [string]$State.wslBlockedReason
    $watchdogDisabled = [bool]$State.watchdogDisabled
    $blockedSteps = $State.blockedSteps
    $startBlocked = [bool]$State.startBlocked
    $startBlockedReason = [string]$State.startBlockedReason
    $currentPage = [string]$State.page
    $currentDetailStep = [string]$State.detailStep
    $additionalProgramCatalog = @($State.additionalProgramCatalog)
    $fresh = New-TuiState -AdditionalProgramCatalog $additionalProgramCatalog
    foreach ($key in @($fresh.Keys)) {
        $State[$key] = $fresh[$key]
    }
    # F5 setzt die Auswahl zurueck; auf einer Detailseite bleibt der Punkt
    # geoeffnet, damit die Standardwerte dort sichtbar werden.
    if ($currentPage -eq 'detail' -and (Test-TuiDetailStep -StepId $currentDetailStep)) {
        $State.page = 'detail'
        $State.detailStep = $currentDetailStep
        $State.detailCursor = 0
    }
    # Die Verfuegbarkeit der Erhoehung und der WSL-Status sind
    # Eigenschaften des Laufs, keine Auswahl: F5 darf sie nicht zuruecksetzen.
    $State.elevationAvailable = $elevationAvailable
    $State.mikTexRequiresElevation = $mikTexRequiresElevation
    $State.wslAvailable = $wslAvailable
    $State.wslPasswordRequired = $wslPasswordRequired
    $State.wslBlockedReason = $wslBlockedReason
    # Der Watchdog-Modus kommt aus dem Startparameter und bleibt bei F5.
    $State.watchdogDisabled = $watchdogDisabled
    # Servicing-Sperren sind Eigenschaften des Laufs, keine Auswahl.
    $State.blockedSteps = $blockedSteps
    # Ein aktiver paralleler Lauf sperrt den Start, nicht die Konfiguration.
    $State.startBlocked = $startBlocked
    $State.startBlockedReason = $startBlockedReason
    Update-TuiDependency -State $State
}

function Invoke-TuiKey {
    <#
    .SYNOPSIS
        Verarbeitet einen Tastendruck im TUI-Zustand.

    .DESCRIPTION
        Aendert nur den uebergebenen Zustand und liefert eine Aktion zurueck:

          'weiter'    - Neuzeichnen
          'unbehandelt' - Taste ohne Wirkung (Anzeige bleibt unveraendert)
          'json'      - JSON-Vorschau anfordern
          'detail-block' - Ende auf der Detaileinstellungen-Seite: Detailblock anzeigen
          'detail-missing' - Bild↓ auf einem Punkt ohne Detaileinstellungen
          'detail-suggestion' - System-Scan hat Definitionen-Update als Vorschlag aktiviert
          'speichern' - F2: speichern, weiter anzeigen
          'start'     - Enter: speichern und Wartung starten
          'start-blocked' - Enter bei aktivem parallelem Lauf: nur Warnung
          'abbrechen' - Escape, c oder Strg+C: ohne Speichern beenden

    .EXAMPLE
        $action = Invoke-TuiKey -State $state -Key ([ConsoleKeyInfo]::new([char]9, 'Tab', $false, $false, $false))
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [Parameter(Mandatory = $true)]
        [System.ConsoleKeyInfo]$Key
    )

    $optionRows = @(Get-TuiOptionRow -State $State)
    $isDetailPage = ([string]$State.page -eq 'detail')

    # Strg+C kommt bei TreatControlCAsInput als Tasteneingabe an und soll
    # wie Escape abbrechen.
    if ($Key.Key -eq 'C' -and ($Key.Modifiers -band [ConsoleModifiers]::Control)) {
        return 'abbrechen'
    }

    switch ($Key.Key) {
        'J' {
            return 'json'
        }
        'UpArrow' {
            if ($isDetailPage) {
                $detailDefinitions = @(Get-TuiDetailOptionList -State $State -StepId $State.detailStep)
                if ($detailDefinitions.Count -gt 0) {
                    if ($State.detailCursor -gt 0) { $State.detailCursor-- } else { $State.detailCursor = $detailDefinitions.Count - 1 }
                }
                return 'weiter'
            }
            if ($State.pane -eq 0) {
                if ($State.cursor -gt 0) { $State.cursor-- } else { $State.cursor = $State.steps.Count - 1 }
            }
            else {
                $index = [Array]::IndexOf($optionRows, $State.cursor)
                if ($index -le 0) { $index = $optionRows.Count - 1 } else { $index-- }
                $State.cursor = $optionRows[$index]
            }
            return 'weiter'
        }
        'DownArrow' {
            if ($isDetailPage) {
                $detailDefinitions = @(Get-TuiDetailOptionList -State $State -StepId $State.detailStep)
                if ($detailDefinitions.Count -gt 0) {
                    if ($State.detailCursor -lt ($detailDefinitions.Count - 1)) { $State.detailCursor++ } else { $State.detailCursor = 0 }
                }
                return 'weiter'
            }
            if ($State.pane -eq 0) {
                if ($State.cursor -lt ($State.steps.Count - 1)) { $State.cursor++ } else { $State.cursor = 0 }
            }
            else {
                $index = [Array]::IndexOf($optionRows, $State.cursor)
                if ($index -lt 0 -or $index -ge ($optionRows.Count - 1)) { $index = 0 } else { $index++ }
                $State.cursor = $optionRows[$index]
            }
            return 'weiter'
        }
        'Tab' {
            if ($isDetailPage) { return 'unbehandelt' }
            if ($State.pane -eq 0) {
                $State.prevCursor = $State.cursor
                $State.pane = 1
                $State.cursor = Get-NearestOptionRow -Cursor $State.prevCursor -OptionRows $optionRows
            }
            else {
                $State.pane = 0
                $State.cursor = $State.prevCursor
            }
            return 'weiter'
        }
        'Spacebar' {
            if ($isDetailPage) {
                return (Set-TuiDetailOptionToggle -State $State -StepId $State.detailStep -Index $State.detailCursor)
            }
            if ($State.pane -eq 0) {
                # Ohne UAC nicht verfuegbare Schritte bleiben aus; die
                # gespeicherte Auswahl wird nicht veraendert.
                if (-not (Test-TuiStepAvailable -State $State -Index $State.cursor)) {
                    return 'weiter'
                }

                # Linux-Systeme: Fehlt das WSL-Passwort, loest das Aktivieren
                # des Punktes die Abfrage im aufrufenden TUI aus. Im reinen
                # Konfigurationsmodus eines aktiven Laufs wird nicht gefragt.
                $linuxIndex = Find-TuiStepIndex -State $State -Id 'LinuxSystems'
                if ($State.cursor -eq $linuxIndex -and -not [bool]$State.steps[$linuxIndex].enabled) {
                    if ([bool]$State.wslPasswordRequired -and -not [bool]$State.startBlocked) {
                        return 'wsl-prompt'
                    }
                }

                $stepId = [string]$State.steps[$State.cursor].id
                $stepAggregate = Get-TuiAggregateByStep -StepId $stepId
                if ($null -ne $stepAggregate) {
                    Invoke-TuiAggregateSpace -State $State -Aggregate $stepAggregate | Out-Null
                }
                else {
                    $wasEnabled = [bool]$State.steps[$State.cursor].enabled
                    $sfc1 = Find-TuiStepIndex -State $State -Id 'Sfc1'
                    if ($State.cursor -eq $sfc1 -and $State.steps[$sfc1].enabled) {
                        # SFC ScanNow abwaehlen: DISM bleibt unabhaengig waehlbar.
                        $State.steps[$sfc1].enabled = $false
                    }
                    else {
                        $State.steps[$State.cursor].enabled = -not $State.steps[$State.cursor].enabled
                    }
                    if ($wasEnabled -and -not [bool]$State.steps[$State.cursor].enabled) {
                        Reset-TuiStepDisableSideEffects -State $State -StepId $stepId
                    }
                    Update-TuiDependency -State $State
                }
            }
            else {
                # Unteroptionen nur umschalten, wenn die Option bedienbar ist.
                $descriptor = Get-TuiOptionDescriptor -State $State -Index $State.cursor
                if ($null -ne $descriptor -and $descriptor.Usable) {
                    $children = @($descriptor.Children)
                    if ($children.Count -gt 0) {
                        $optionAggregate = Get-TuiAggregateByOption -StepId ([string]$descriptor.Id) -Flag ([string]$descriptor.Flag)
                        if ($null -ne $optionAggregate) {
                            Invoke-TuiAggregateSpace -State $State -Aggregate $optionAggregate | Out-Null
                        }
                        else {
                            $aggregateNext = -not [bool]$descriptor.Enabled
                            foreach ($childFlag in $children) {
                                $State[$childFlag] = $aggregateNext
                            }
                        }
                    }
                    else {
                        $State[$descriptor.Flag] = -not $State[$descriptor.Flag]
                    }
                    # DISM aktivieren schaltet SFC automatisch mit ein. Ein
                    # spaeteres Abwaehlen von SFC laesst DISM aktiv.
                    if ($descriptor.Flag -eq 'dismRestoreHealth' -and [bool]$State.dismRestoreHealth) {
                        $sfcIndex = Find-TuiStepIndex -State $State -Id 'Sfc1'
                        if ($sfcIndex -ge 0) { $State.steps[$sfcIndex].enabled = $true }
                    }
                    Update-TuiDependency -State $State
                }
            }
            return 'weiter'
        }
        'LeftArrow' {
            if ($isDetailPage) { return 'unbehandelt' }
            if ($State.pane -eq 1) {
                $State.pane = 0
                $State.cursor = $State.prevCursor
            }
            elseif (-not $State.watchdogDisabled -and $State.steps[$State.cursor].timeout -gt 0) {
                $State.steps[$State.cursor].timeout--
            }
            return 'weiter'
        }
        'RightArrow' {
            if ($isDetailPage) { return 'unbehandelt' }
            if ($State.pane -eq 0 -and -not $State.watchdogDisabled) { $State.steps[$State.cursor].timeout++ }
            return 'weiter'
        }
        'PageDown' {
            if ($isDetailPage) {
                $nextStepId = Get-TuiNextDetailStepId -StepId $State.detailStep
                if (-not [string]::IsNullOrWhiteSpace($nextStepId)) {
                    $State.detailStep = $nextStepId
                    $State.detailCursor = 0
                }
                return 'weiter'
            }
            $currentStep = $State.steps[$State.cursor]
            if (Test-TuiDetailStep -StepId $currentStep.id) {
                $State.page = 'detail'
                $State.detailStep = [string]$currentStep.id
                $State.detailCursor = 0
                return 'weiter'
            }
            return 'detail-missing'
        }
        'PageUp' {
            if ($isDetailPage) {
                $State.page = 'main'
                $State.detailStep = ''
                $State.detailCursor = 0
                return 'weiter'
            }
            return 'unbehandelt'
        }
        'End' {
            if ($isDetailPage) { return 'detail-block' }
            return 'unbehandelt'
        }
        'Enter' {
            if ([bool]$State.startBlocked) { return 'start-blocked' }
            return 'start'
        }
        'Insert' {
            if ($isDetailPage) {
                $descriptor = Get-TuiDetailOptionDescriptor -State $State -StepId ([string]$State.detailStep) -Index ([int]$State.detailCursor)
                if ($null -ne $descriptor -and -not [string]::IsNullOrWhiteSpace([string]$descriptor.Editor)) {
                    return 'detail-edit'
                }
            }
            return 'unbehandelt'
        }
        'F2' {
            return 'speichern'
        }
        'F5' {
            Reset-TuiState -State $State
            return 'weiter'
        }
        'C' {
            return 'abbrechen'
        }
        'Escape' {
            return 'abbrechen'
        }
        default {
            return 'unbehandelt'
        }
    }
}

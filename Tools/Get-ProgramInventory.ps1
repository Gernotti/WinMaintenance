#Requires -Version 5.1
<#
.SYNOPSIS
    Erstellt ein Inventar der installierten Programme mit Update-Klassifizierung.

.DESCRIPTION
    Liest die Deinstallations-Eintraege aus der Registry (HKLM x64/x86, HKCU),
    die Store-/MSIX-Pakete (erhoeht auch fuer alle Benutzer), Chocolatey
    (inklusive offener Updates), winget (Liste, offene Updates, Pins), global
    installierte npm-Pakete, die Store-CLI (Store-fremde Anwendungen) sowie
    portable Programme in festgelegten Verzeichnissen.

    Fuer jeden Eintrag wird der Update-Weg bestimmt und in eine von vier
    Rubriken eingeordnet: 'sinnvoll automatisierbar', 'nur mit
    Whitelist/Freigabe', 'nur melden' oder 'nicht ins Skript'. Eintraege, die
    bereits von einem vorhandenen Wartungsschritt abgedeckt sind, erhalten die
    Rubrik 'bereits abgedeckt' und die konkrete Schrittangabe.

    Verglichen wird mit den echten Definitionen des Moduls
    (CLI-Tools, ArtCraft-Apps, Bloatware) und der aktuellen Schrittliste des
    Wartungsskripts. Die Zuordnung zu Chocolatey- und winget-Paketen ist
    heuristisch; die Spalte 'Hinweis' nennt die Grundlage.

    Das Skript veraendert nichts ausser den Berichtsdateien. Es startet sich
    fuer den Scan einmalig erhoeht (UAC); wird die Erhoehung abgelehnt, laeuft
    der Scan ohne Erhoehung weiter und vermerkt das in den Metadaten.

.PARAMETER OutputDirectory
    Zielordner fuer CSV und Scan-Metadaten. Ohne Angabe 'Reports' im Projektordner.

.PARAMETER DateStamp
    Datumsteil des Dateinamens (Standard: heutiges Datum, yyyy-MM-dd).

.PARAMETER SkipElevation
    Intern: startet keine UAC-Erhoehung. Wird beim Selbststart des erhoehten
    Kindprozesses und fuer Tests verwendet.

.EXAMPLE
    .\Tools\Get-ProgramInventory.ps1

.EXAMPLE
    .\Tools\Get-ProgramInventory.ps1 -OutputDirectory C:\Temp -DateStamp 2026-12-22 -SkipElevation

.OUTPUTS
    Pfad der erzeugten CSV (und der Scan-Metadaten).
#>
[CmdletBinding()]
param(
    [string]$OutputDirectory,

    [string]$DateStamp,

    [switch]$SkipElevation
)

$ErrorActionPreference = 'Stop'

$script:RepoRoot = Split-Path -Parent $PSScriptRoot
$script:ScriptPath = $PSCommandPath
$script:Dash = [string][char]0x2014
$script:CheckMark = [string][char]0x2013
$script:InventoryLabel = 'Inventar'

if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path $script:RepoRoot 'Reports'
}
elseif (-not [IO.Path]::IsPathRooted($OutputDirectory)) {
    $OutputDirectory = Join-Path (Get-Location).Path $OutputDirectory
}
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)

if ([string]::IsNullOrWhiteSpace($DateStamp)) {
    $DateStamp = Get-Date -Format 'yyyy-MM-dd'
}

$csvPath = Join-Path $OutputDirectory ("Programm-Inventar-{0}.csv" -f $DateStamp)
$metaPath = Join-Path $OutputDirectory ("Programm-Inventar-{0}.scan.json" -f $DateStamp)

function Write-InventoryProgress {
    param([string]$Message)

    Write-Host ("[{0}] {1}" -f $script:InventoryLabel, $Message)
}

function Test-IsElevated {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-CurrentProcessExecutable {
    try {
        $processPath = (Get-Process -Id $PID).Path
        if (-not [string]::IsNullOrWhiteSpace($processPath)) {
            return $processPath
        }
    }
    catch {
        $null = $_
    }
    if ($PSVersionTable.PSEdition -eq 'Core') {
        return (Join-Path $PSHOME 'pwsh.exe')
    }
    return (Join-Path $PSHOME 'powershell.exe')
}

function ConvertTo-NativeArgument {
    param([AllowEmptyString()][string]$Value)

    if ([string]::IsNullOrEmpty($Value)) {
        return '""'
    }
    if ($Value -notmatch '[\s"]') {
        return $Value
    }
    return '"' + ($Value -replace '"', '\"') + '"'
}

# ---------------------------------------------------------------------------
# Erhoehung: einmalige UAC-Anfrage per Selbststart
# ---------------------------------------------------------------------------
$elevationNote = ''
$isElevated = Test-IsElevated

if (-not $isElevated) {
    if ($SkipElevation) {
        $elevationNote = 'Lauf ohne Erhoehung (-SkipElevation).'
    }
    else {
        Write-InventoryProgress 'Erhoehung wird einmalig per UAC angefragt...'
        try {
            $executable = Get-CurrentProcessExecutable
            $arguments = @(
                '-NoProfile',
                '-ExecutionPolicy', 'Bypass',
                '-File', (ConvertTo-NativeArgument $script:ScriptPath),
                '-OutputDirectory', (ConvertTo-NativeArgument $OutputDirectory),
                '-DateStamp', (ConvertTo-NativeArgument $DateStamp),
                '-SkipElevation'
            )
            $process = Start-Process -FilePath $executable -ArgumentList $arguments -Verb RunAs -PassThru -ErrorAction Stop
            Write-InventoryProgress 'Erhoehte Ausfuehrung laeuft in einem eigenen Fenster. Bitte dort abschliessen lassen.'
            $process.WaitForExit()
            $exitCode = $process.ExitCode
            if ($exitCode -ne 0) {
                Write-InventoryProgress ("Erhoehte Ausfuehrung endete mit Exit-Code {0}." -f $exitCode)
                exit $exitCode
            }
            if (Test-Path -LiteralPath $csvPath) {
                Write-Output $csvPath
                exit 0
            }
            Write-InventoryProgress 'Erhoehte Ausfuehrung hat keine CSV erzeugt.'
            exit 1
        }
        catch {
            $elevationNote = "UAC-Erhoehung abgebrochen oder fehlgeschlagen ($($_.Exception.Message)); Scan laeuft ohne Erhoehung."
            Write-InventoryProgress $elevationNote
        }
    }
}

if (-not (Test-Path -LiteralPath $OutputDirectory)) {
    New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
}

# ---------------------------------------------------------------------------
# Allgemeine Helfer
# ---------------------------------------------------------------------------
function Get-PropertyText {
    param($InputObject, [string]$Name)

    if ($null -eq $InputObject) {
        return ''
    }
    $property = $InputObject.PSObject.Properties[$Name]
    if ($null -eq $property -or $null -eq $property.Value) {
        return ''
    }
    return ([string]$property.Value).Trim()
}

function ConvertTo-NormalizedName {
    param([AllowEmptyString()][string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return ''
    }
    $text = $Name.ToLowerInvariant()
    $text = $text -replace '\(x64\)|\(x86\)|64-bit|32-bit|64 bit|32 bit', ' '
    $text = $text -replace '[\u2122\u00AE\u00A9]', ' '
    $text = $text -replace '[^a-z0-9]+', ' '
    return ($text.Trim() -replace '\s+', ' ')
}

function Get-NameToken {
    param([AllowEmptyString()][string]$Name)

    return @((ConvertTo-NormalizedName $Name) -split ' ' | Where-Object { $_.Length -ge 4 } | Select-Object -Unique)
}

function Get-InstallLocationFromCommand {
    param([AllowEmptyString()][string]$Command)

    if ([string]::IsNullOrWhiteSpace($Command)) {
        return ''
    }
    $text = $Command.Trim()
    if ($text.StartsWith('"')) {
        $end = $text.IndexOf('"', 1)
        if ($end -gt 1) {
            return $text.Substring(1, $end - 1)
        }
    }
    $match = [regex]::Match($text, '^([A-Za-z]:\\[^"]+?\.exe)')
    if ($match.Success) {
        return $match.Groups[1].Value
    }
    return ''
}

function ConvertTo-NormalizedFilesystemPath {
    param([AllowEmptyString()][string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return ''
    }
    $text = $Path.Trim().Trim('"').Trim("'")
    if ([string]::IsNullOrWhiteSpace($text)) {
        return ''
    }
    $text = $text -replace '/', '\'
    $text = $text.TrimEnd('\')
    if ($text -match '^[A-Za-z]:$') {
        $text = $text + '\'
    }
    return $text
}

function Test-AnyPathRelation {
    param(
        [AllowEmptyString()][string]$Path,
        [AllowEmptyString()][string[]]$References
    )

    $normalizedPath = ConvertTo-NormalizedFilesystemPath $Path
    if ([string]::IsNullOrWhiteSpace($normalizedPath)) {
        return $false
    }
    foreach ($reference in @($References)) {
        $normalizedReference = ConvertTo-NormalizedFilesystemPath $reference
        if ([string]::IsNullOrWhiteSpace($normalizedReference)) {
            continue
        }
        if ($normalizedPath.Equals($normalizedReference, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
        $pathPrefix = $normalizedPath.TrimEnd('\') + '\'
        $referencePrefix = $normalizedReference.TrimEnd('\') + '\'
        if ($normalizedPath.StartsWith($referencePrefix, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
        if ($normalizedReference.StartsWith($pathPrefix, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}

function Get-DriveLabel {
    param([AllowEmptyString()][string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path)) {
        return $script:Dash
    }
    try {
        $root = [IO.Path]::GetPathRoot($Path)
        if (-not [string]::IsNullOrWhiteSpace($root)) {
            return $root.TrimEnd('\')
        }
    }
    catch {
        $null = $_
    }
    return $script:Dash
}

function Get-ExecutablePath {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [string[]]$FallbackPaths = @()
    )

    $command = Get-Command -Name $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $command -and -not [string]::IsNullOrWhiteSpace($command.Source) -and (Test-Path -LiteralPath $command.Source -PathType Leaf)) {
        return $command.Source
    }
    foreach ($fallback in @($FallbackPaths)) {
        if (-not [string]::IsNullOrWhiteSpace($fallback) -and (Test-Path -LiteralPath $fallback -PathType Leaf)) {
            return $fallback
        }
    }
    return ''
}

function Invoke-CapturedProcess {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [int]$TimeoutSeconds = 120
    )

    $result = [pscustomobject]@{
        ExitCode = $null
        Output = ''
        Error = ''
        TimedOut = $false
        ErrorMessage = ''
    }

    try {
        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = $FilePath
        $startInfo.Arguments = (($ArgumentList | ForEach-Object { ConvertTo-NativeArgument $_ }) -join ' ')
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.RedirectStandardInput = $true
        $startInfo.StandardOutputEncoding = [System.Text.Encoding]::UTF8
        $startInfo.StandardErrorEncoding = [System.Text.Encoding]::UTF8
        $tempRoot = Join-Path ([IO.Path]::GetTempPath()) 'opencode'
        if (-not (Test-Path -LiteralPath $tempRoot)) {
            New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
        }
        $startInfo.WorkingDirectory = $tempRoot

        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $startInfo
        if (-not $process.Start()) {
            throw 'Prozess konnte nicht gestartet werden.'
        }
        try {
            $process.StandardInput.Close()
        }
        catch {
            $null = $_
        }
        $outputTask = $process.StandardOutput.ReadToEndAsync()
        $errorTask = $process.StandardError.ReadToEndAsync()
        $finished = $process.WaitForExit($TimeoutSeconds * 1000)
        if (-not $finished) {
            $result.TimedOut = $true
            try {
                $process.Kill()
            }
            catch {
                $null = $_
            }
            try {
                $process.WaitForExit(5000) | Out-Null
            }
            catch {
                $null = $_
            }
        }
        try {
            $result.Output = $outputTask.GetAwaiter().GetResult()
        }
        catch {
            $result.Output = ''
        }
        try {
            $result.Error = $errorTask.GetAwaiter().GetResult()
        }
        catch {
            $result.Error = ''
        }
        if (-not $result.TimedOut) {
            $result.ExitCode = $process.ExitCode
        }
        $process.Dispose()
    }
    catch {
        $result.ErrorMessage = $_.Exception.Message
    }
    return $result
}

function ConvertFrom-AnsiEscape {
    param([AllowEmptyString()][string]$Text)

    if ([string]::IsNullOrEmpty($Text)) {
        return ''
    }
    return ($Text -replace "$([char]27)\[[0-?]*[ -/]*[@-~]", '')
}

function Get-TextSlice {
    param(
        [AllowEmptyString()][string]$Line,
        [int]$Start,
        [int]$End
    )

    if ($null -eq $Line -or $Start -lt 0 -or $Start -ge $Line.Length) {
        return ''
    }
    if ($End -lt 0 -or $End -gt $Line.Length) {
        $End = $Line.Length
    }
    if ($End -le $Start) {
        return ''
    }
    return $Line.Substring($Start, $End - $Start).Trim()
}

function Test-IsMajorUpgrade {
    param(
        [AllowEmptyString()][string]$Installed,
        [AllowEmptyString()][string]$Available
    )

    if ([string]::IsNullOrWhiteSpace($Installed) -or [string]::IsNullOrWhiteSpace($Available)) {
        return $false
    }
    if ($Installed -match '^(?i:unknown)$' -or $Available -match '^(?i:unknown)$') {
        return $false
    }
    $installedMatch = [regex]::Match($Installed.Trim(), '^[vV]?(\d+)')
    $availableMatch = [regex]::Match($Available.Trim(), '^[vV]?(\d+)')
    if (-not $installedMatch.Success -or -not $availableMatch.Success) {
        return $false
    }
    return ([int]$availableMatch.Groups[1].Value -gt [int]$installedMatch.Groups[1].Value)
}

# ---------------------------------------------------------------------------
# Moduldefinitionen und Schrittliste
# ---------------------------------------------------------------------------
function Get-InventoryContext {
    $context = [pscustomobject]@{
        ModuleLoaded = $false
        ModuleVersion = ''
        CliTools = @()
        ArtCraftNames = @()
        Bloatware = @()
        StepLabels = @{}
        Note = ''
    }

    $scriptPath = Join-Path $script:RepoRoot 'Scripts\WinMaintenance.ps1'
    $stepNumbersByDisplay = @{}
    if (Test-Path -LiteralPath $scriptPath -PathType Leaf) {
        $text = [IO.File]::ReadAllText($scriptPath)
        foreach ($match in [regex]::Matches($text, "Invoke-MaintenanceStep\s+-DisplayName\s+'([^']+)'\s+-StepExitCode\s+(\d+)")) {
            $stepNumbersByDisplay[$match.Groups[1].Value] = [int]$match.Groups[2].Value
        }
        foreach ($match in [regex]::Matches($text, "Write-StepDiagnostic\s+-StepName\s+'([^']+)'[^\r\n]*-StepExitCode\s+(\d+)")) {
            $displayName = $match.Groups[1].Value
            if (-not $stepNumbersByDisplay.ContainsKey($displayName)) {
                $stepNumbersByDisplay[$displayName] = [int]$match.Groups[2].Value
            }
        }
    }
    else {
        $context.Note = "Wartungsskript nicht gefunden: $scriptPath"
    }

    $semanticByDisplay = [ordered]@{
        Choco = 'Chocolatey Upgrade'
        Bloatware = 'Bloatware deinstallieren'
        MikTex = 'MiKTeX/LaTeX Update'
        Java = 'Java-Updates'
        ArtCraft = 'ArtCraft-Apps aktualisieren'
        Games = 'Spiele aktualisieren'
        VirtualBox = 'VirtualBox-Update'
        Conda = 'Conda Update (Python)'
        CliTools = 'CLI-Tools aktualisieren'
        Wsl = 'Ubuntu-Update (WSL)'
        Spybot = 'Spybot-Update'
        Store = 'Microsoft Store Updates'
    }
    $fallbackNumbers = @{
        Choco = 4; Bloatware = 5; MikTex = 7; Java = 8; ArtCraft = 9; Games = 10
        VirtualBox = 11; Conda = 12; CliTools = 13; Wsl = 16; Spybot = 20; Store = 22
    }
    foreach ($key in $semanticByDisplay.Keys) {
        $display = $semanticByDisplay[$key]
        if ($stepNumbersByDisplay.ContainsKey($display)) {
            $context.StepLabels[$key] = "Schritt {0} {1}" -f $stepNumbersByDisplay[$display], $display
        }
        else {
            $context.StepLabels[$key] = "Schritt {0} {1}" -f $fallbackNumbers[$key], $display
        }
    }

    try {
        $manifestPath = Join-Path $script:RepoRoot 'WinMaintenance\WinMaintenance.psd1'
        Import-Module -Name $manifestPath -Force -ErrorAction Stop
        $module = Get-Module -Name 'WinMaintenance'
        $context.ModuleVersion = [string]$module.Version
        $context.CliTools = @(& $module { Get-CliToolDefinition })
        $context.ArtCraftNames = @(& $module { Get-ArtCraftDefinition } | ForEach-Object { [string]$_.Name })
        $context.Bloatware = @(& $module { Get-BloatwareDefinition })
        $context.ModuleLoaded = $true
    }
    catch {
        $moduleNote = "Moduldefinitionen nicht lesbar: $($_.Exception.Message)"
        $context.Note = if ([string]::IsNullOrWhiteSpace($context.Note)) { $moduleNote } else { $context.Note + ' ' + $moduleNote }
    }

    return $context
}

$script:Context = Get-InventoryContext

if ($script:Context.ArtCraftNames.Count -gt 0) {
    $escapedNames = @($script:Context.ArtCraftNames | ForEach-Object { [regex]::Escape($_) })
    $script:ArtCraftPattern = '^(?:' + ($escapedNames -join '|') + ')(?:\s|$|\d)'
}
else {
    $script:ArtCraftPattern = ''
}

$script:CliCoveragePattern = '^(?:opencode|@opencode/cli|openspec|@fission-ai/openspec|llmfit|pi|JDownloader|BleachBit|OCCT)(?:\s|$)'
$script:StoreExternalWhitelist = @('keepassxc')

$script:ChocoOverrides = @(
    @{ Pattern = '^7 zip'; Id = '7zip' },
    @{ Pattern = '^eclipse temurin'; Id = 'Temurin' },
    @{ Pattern = '^microsoft visual c v14'; Id = 'vcredist140' },
    @{ Pattern = '^microsoft windows desktop runtime 10'; Id = 'dotnet-10.0-desktopruntime' },
    @{ Pattern = '^node js'; Id = 'nodejs.install' },
    @{ Pattern = '^python 3 15|^python launcher'; Id = 'python315' },
    @{ Pattern = '^git$'; Id = 'git.install' },
    @{ Pattern = '^gimp'; Id = 'gimp' },
    @{ Pattern = '^inkscape'; Id = 'InkScape' },
    @{ Pattern = '^krita'; Id = 'krita' },
    @{ Pattern = '^freecad'; Id = 'freecad' },
    @{ Pattern = '^gnucash'; Id = 'gnucash' },
    @{ Pattern = '^gnuplot'; Id = 'gnuplot' },
    @{ Pattern = '^octave'; Id = 'octave.install' },
    @{ Pattern = '^qbittorrent'; Id = 'qbittorrent' },
    @{ Pattern = '^autohotkey'; Id = 'autohotkey.install' },
    @{ Pattern = '^balenaetcher'; Id = 'etcher' },
    @{ Pattern = '^gsmartcontrol'; Id = 'gsmartcontrol' },
    @{ Pattern = '^smartmontools'; Id = 'smartmontools' },
    @{ Pattern = '^subtitle edit'; Id = 'subtitleedit' },
    @{ Pattern = '^stellarium'; Id = 'stellarium' },
    @{ Pattern = '^tesseract'; Id = 'tesseract' },
    @{ Pattern = '^crystaldiskinfo'; Id = 'crystaldiskinfo' },
    @{ Pattern = '^crystaldiskmark'; Id = 'crystaldiskmark' },
    @{ Pattern = '^windirstat'; Id = 'WinDirStat' },
    @{ Pattern = '^ghidra'; Id = 'ghidra' },
    @{ Pattern = '^nvidia cuda'; Id = 'cuda' },
    @{ Pattern = '^nvidia grafik'; Id = 'nvidia-display-driver' },
    @{ Pattern = '^visual studio build tools'; Id = 'visualstudio2026buildtools' },
    @{ Pattern = '^erlang'; Id = 'erlang' },
    @{ Pattern = '^elixir'; Id = 'elixir' },
    @{ Pattern = '^ollama'; Id = 'ollama' },
    @{ Pattern = '^pandoc'; Id = 'pandoc' },
    @{ Pattern = '^audiobookconverter'; Id = 'audiobookconverter' },
    @{ Pattern = '^gnu midnight commander'; Id = 'mc' },
    @{ Pattern = '^rizin'; Id = 'rizin' },
    @{ Pattern = '^rustup'; Id = 'rustup.install' },
    @{ Pattern = '^github cli'; Id = 'gh' },
    @{ Pattern = '^docker compose'; Id = 'docker-compose' }
)

$script:ChocoAliasGroups = @(
    @('autohotkey', 'autohotkey.install', 'autohotkey.portable'),
    @('git', 'git.install'),
    @('nodejs', 'nodejs.install'),
    @('python', 'python3', 'python315'),
    @('octave', 'octave.install'),
    @('crystaldiskinfo', 'crystaldiskinfo.portable'),
    @('imagemagick', 'imagemagick.app')
)

$script:ChocoAliasPrimary = @{}
foreach ($aliasGroup in $script:ChocoAliasGroups) {
    foreach ($aliasId in $aliasGroup) {
        $script:ChocoAliasPrimary[$aliasId] = $aliasGroup[0]
    }
}

$script:SelfUpdateRules = @(
    @{ Pattern = '^adobe acrobat'; Note = 'Adobe-Updater (Continuous Track).' },
    @{ Pattern = '^ccleaner'; Note = 'CCleaner-Updater.' },
    @{ Pattern = '^discord'; Note = 'Discord aktualisiert sich beim Start.' },
    @{ Pattern = '^microsoft edge'; Note = 'Edge Update-Dienst.' },
    @{ Pattern = '^visual studio code'; Note = 'VS Code aktualisiert sich selbst (User-Setup).' },
    @{ Pattern = '^notepad'; Note = 'WinGUp-Updater im Programm.' },
    @{ Pattern = '^vlc media player'; Note = 'VLC prueft selbst auf Updates.' },
    @{ Pattern = '^nextcloud'; Note = 'Nextcloud-Client hat einen eigenen Updater.' },
    @{ Pattern = '^dropbox'; Note = 'Dropbox-Client aktualisiert sich selbst.' },
    @{ Pattern = '^zotero'; Note = 'Zotero-Updater.' },
    @{ Pattern = '^rewasd'; Note = 'reWASD-Updater.' },
    @{ Pattern = '^meta horizon'; Note = 'Meta-Quest-Link-Updater.' },
    @{ Pattern = '^virtual desktop'; Note = 'Virtual-Desktop-Updater/Steam.' },
    @{ Pattern = '^logitech|^logi '; Note = 'Logitech-Updater (G HUB/Options+).' },
    @{ Pattern = '^gigabyte|^gbt(?:\s|$)'; Note = 'GIGABYTE Control Center/GBT-Updater.' },
    @{ Pattern = '^intel'; Note = 'Intel DSA bzw. Intel Graphics Software.' },
    @{ Pattern = '^nvidia'; Note = 'NVIDIA-Treiber/-Tools; Treiber aktuell ueber choco/nvidia-display-driver.' },
    @{ Pattern = '^docker desktop'; Note = 'Docker Desktop aktualisiert sich selbst.' },
    @{ Pattern = '^obsidian'; Note = 'Obsidian aktualisiert sich selbst.' },
    @{ Pattern = '^microsoft visual studio(?! code)'; Note = 'Visual Studio Installer verwaltet Updates.' },
    @{ Pattern = '^microsoft visual studio installer'; Note = 'Visual Studio Installer aktualisiert sich selbst.' },
    @{ Pattern = '^visual studio (?:community|professional|enterprise)'; Note = 'Visual Studio; Visual Studio Installer verwaltet Updates.' },
    @{ Pattern = '^windows software development kit|^windows sdk addon'; Note = 'Windows SDK; Komponente der Visual-Studio-/Build-Tools-Installation, nicht einzeln aktualisieren.' },
    @{ Pattern = 'epson'; Note = 'Epson-Updater.' },
    @{ Pattern = 'steuer'; Note = 'Steuerprogramm; Hersteller-/Online-Updater, lizenzgebunden.' },
    @{ Pattern = 'paragon'; Note = 'Paragon-Updater/Hersteller.' },
    @{ Pattern = '^synology'; Note = 'Synology-Tool; Update manuell/Hersteller.' },
    @{ Pattern = '^trackir|^naturalpoint'; Note = 'NaturalPoint-Treiber; manuell.' },
    @{ Pattern = '^purevpn'; Note = 'PureVPN-Updater.' },
    @{ Pattern = '^freeyourmusic'; Note = 'FreeYourMusic (Electron) prueft selbst.' },
    @{ Pattern = '^sidequest'; Note = 'SideQuest-Updater.' },
    @{ Pattern = '^ausweisapp'; Note = 'AusweisApp prueft selbst; winget-Paket vorhanden.' },
    @{ Pattern = '^librewolf'; Note = 'LibreWolf hat einen eigenen Updater.' },
    @{ Pattern = '^gnu privacy guard|^gpg4win'; Note = 'GnuPG ist Teil des Gpg4win-Bundles; Bundle aktualisieren, nicht die Komponente einzeln.' },
    @{ Pattern = '^dvdfab|^unifab'; Note = 'Hersteller-Updater/Lizenzsoftware.' },
    @{ Pattern = '^corsair'; Note = 'Hersteller-/Geraetesoftware.' }
)

$script:CautionRules = @(
    @{ Pattern = '^libreoffice'; Note = 'Feature-Upgrade; Help Pack mit aktualisieren.' },
    @{ Pattern = '^wireshark'; Note = 'Npcap-Abhaengigkeit beachten.' },
    @{ Pattern = '^remove empty directories'; Note = 'winget-Paket ist als Beta gekennzeichnet (RED.Beta).' },
    @{ Pattern = '^usbpcap'; Note = 'USBPcap installiert einen Netzwerk-/Capture-Treiber; Update mit Vorbehalt pruefen.' }
)

# ---------------------------------------------------------------------------
# Quelle: Registry-Uninstall
# ---------------------------------------------------------------------------
function Get-RegistryInventory {
    $paths = @(
        @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'; Hive = 'HKLM'; Arch = 'x64'; Source = 'Registry (x64)' },
        @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'; Hive = 'HKLM'; Arch = 'x86'; Source = 'Registry (x86)' },
        @{ Path = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'; Hive = 'HKCU'; Arch = 'Benutzer'; Source = 'Registry (Benutzer)' }
    )

    $allEntries = New-Object System.Collections.Generic.List[object]
    foreach ($registryPath in $paths) {
        try {
            foreach ($item in @(Get-ItemProperty -Path $registryPath.Path -ErrorAction SilentlyContinue)) {
                $name = Get-PropertyText -InputObject $item -Name 'DisplayName'
                if ([string]::IsNullOrWhiteSpace($name)) {
                    continue
                }
                $installLocation = Get-PropertyText -InputObject $item -Name 'InstallLocation'
                if (-not [string]::IsNullOrWhiteSpace($installLocation)) {
                    $installLocation = $installLocation.Trim().Trim('"').TrimEnd('\')
                }
                $displayIcon = Get-PropertyText -InputObject $item -Name 'DisplayIcon'
                $uninstallString = Get-PropertyText -InputObject $item -Name 'UninstallString'
                $quietUninstallString = Get-PropertyText -InputObject $item -Name 'QuietUninstallString'
                $allEntries.Add([pscustomobject]@{
                        Name = $name
                        Version = Get-PropertyText -InputObject $item -Name 'DisplayVersion'
                        Publisher = Get-PropertyText -InputObject $item -Name 'Publisher'
                        InstallLocation = $installLocation
                        UninstallString = $uninstallString
                        QuietUninstallString = $quietUninstallString
                        SystemComponent = Get-PropertyText -InputObject $item -Name 'SystemComponent'
                        ReleaseType = Get-PropertyText -InputObject $item -Name 'ReleaseType'
                        ParentKeyName = Get-PropertyText -InputObject $item -Name 'ParentKeyName'
                        Arch = $registryPath.Arch
                        Hive = $registryPath.Hive
                        Source = $registryPath.Source
                        DisplayIcon = $displayIcon
                    })
            }
        }
        catch {
            Write-Verbose "Registry-Pfad $($registryPath.Path) nicht lesbar: $($_.Exception.Message)"
        }
    }

    $programs = @($allEntries | Where-Object {
            $_.SystemComponent -ne '1' -and
            [string]::IsNullOrWhiteSpace($_.ParentKeyName) -and
            $_.ReleaseType -notmatch 'Update|Hotfix' -and
            $_.Name -notmatch '^(KB\d+|Update for |Security Update for |Hotfix for )'
        })

    $pathReferences = New-Object System.Collections.Generic.List[string]
    $seenReferences = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $allEntries) {
        $candidatePaths = New-Object System.Collections.Generic.List[string]
        if (-not [string]::IsNullOrWhiteSpace($entry.InstallLocation)) {
            $candidatePaths.Add($entry.InstallLocation)
        }
        foreach ($command in @($entry.DisplayIcon, $entry.UninstallString, $entry.QuietUninstallString)) {
            $exePath = Get-InstallLocationFromCommand $command
            if (-not [string]::IsNullOrWhiteSpace($exePath)) {
                $candidatePaths.Add($exePath)
                $parent = Split-Path -Parent $exePath
                if (-not [string]::IsNullOrWhiteSpace($parent)) {
                    $candidatePaths.Add($parent)
                }
            }
        }
        foreach ($candidate in $candidatePaths) {
            $normalized = ConvertTo-NormalizedFilesystemPath $candidate
            if (-not [string]::IsNullOrWhiteSpace($normalized) -and $seenReferences.Add($normalized)) {
                $pathReferences.Add($normalized)
            }
        }
    }

    return [pscustomobject]@{
        Programs = $programs
        PathReferences = $pathReferences.ToArray()
        TotalEntries = $allEntries.Count
        Status = 'ok'
        Note = ''
    }
}

# ---------------------------------------------------------------------------
# Quelle: Appx / MSIX
# ---------------------------------------------------------------------------
function Get-AppxInventory {
    param([bool]$Elevated)

    $note = ''
    $packages = @()
    if ($Elevated) {
        try {
            $packages = @(Get-AppxPackage -AllUsers -ErrorAction Stop)
        }
        catch {
            $note = "Get-AppxPackage -AllUsers fehlgeschlagen ($($_.Exception.Message)); nur aktueller Benutzer."
            Write-Verbose $note
            $packages = @(Get-AppxPackage -ErrorAction SilentlyContinue)
        }
    }
    else {
        $packages = @(Get-AppxPackage -ErrorAction SilentlyContinue)
    }

    $filtered = @($packages | Where-Object {
            -not $_.IsFramework -and
            -not [string]::IsNullOrWhiteSpace($_.InstallLocation) -and
            $_.InstallLocation -like '*\WindowsApps\*'
        })

    $deduped = New-Object System.Collections.Generic.List[object]
    $groups = @($filtered | Group-Object -Property PackageFamilyName)
    foreach ($group in $groups) {
        $best = $null
        foreach ($package in @($group.Group)) {
            if ($null -eq $best) {
                $best = $package
                continue
            }
            $bestVersion = $null
            $candidateVersion = $null
            try {
                $bestVersion = [version]$best.Version
                $candidateVersion = [version]$package.Version
            }
            catch {
                $null = $_
            }
            if ($null -ne $candidateVersion -and $null -ne $bestVersion -and $candidateVersion -gt $bestVersion) {
                $best = $package
            }
        }
        if ($null -ne $best) {
            $deduped.Add($best)
        }
    }

    $result = New-Object System.Collections.Generic.List[object]
    foreach ($package in $deduped) {
        $result.Add([pscustomobject]@{
                Name = [string]$package.Name
                PackageFullName = [string]$package.PackageFullName
                PackageFamilyName = [string]$package.PackageFamilyName
                Version = [string]$package.Version
                Publisher = [string]$package.Publisher
                InstallLocation = [string]$package.InstallLocation
                SignatureKind = [string]$package.SignatureKind
            })
    }

    return [pscustomobject]@{
        Packages = $result.ToArray()
        Status = 'ok'
        Note = $note
    }
}

# ---------------------------------------------------------------------------
# Quellen: Chocolatey, winget, npm, Store-CLI
# ---------------------------------------------------------------------------
function Get-ChocoInventory {
    $choco = Get-ExecutablePath -Name 'choco.exe' -FallbackPaths @('C:\ProgramData\chocolatey\bin\choco.exe')
    if ([string]::IsNullOrWhiteSpace($choco)) {
        return [pscustomobject]@{ Available = $false; Packages = @(); Outdated = @{}; Status = 'fehlt'; Note = 'choco nicht gefunden.' }
    }

    $note = ''
    $status = 'ok'
    $listScan = Invoke-CapturedProcess -FilePath $choco -ArgumentList @('list', '--local-only', '--limit-output') -TimeoutSeconds 120
    $outdatedScan = Invoke-CapturedProcess -FilePath $choco -ArgumentList @('outdated', '--limit-output') -TimeoutSeconds 180
    if ($listScan.TimedOut -or -not [string]::IsNullOrWhiteSpace($listScan.ErrorMessage)) {
        $status = 'teilweise'
        $note += "choco list: Zeitueberschreitung oder Fehler ($($listScan.ErrorMessage)). "
    }
    if ($outdatedScan.TimedOut -or -not [string]::IsNullOrWhiteSpace($outdatedScan.ErrorMessage)) {
        $status = 'teilweise'
        $note += "choco outdated: Zeitueberschreitung oder Fehler ($($outdatedScan.ErrorMessage)). "
    }

    $packages = New-Object System.Collections.Generic.List[object]
    foreach ($line in @($listScan.Output -split "`r?`n")) {
        if ([string]::IsNullOrWhiteSpace($line)) {
            continue
        }
        $parts = $line -split '\|', 2
        if ($parts.Count -ne 2 -or [string]::IsNullOrWhiteSpace($parts[0])) {
            continue
        }
        $id = $parts[0].Trim()
        $version = $parts[1].Trim()
        $title = ''
        try {
            $libDirectory = Join-Path 'C:\ProgramData\chocolatey\lib' $id
            if (-not (Test-Path -LiteralPath $libDirectory -PathType Container)) {
                $libDirectory = ''
            }
            if (-not [string]::IsNullOrWhiteSpace($libDirectory)) {
                $nuspec = Get-ChildItem -LiteralPath $libDirectory -Filter '*.nuspec' -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($null -ne $nuspec) {
                    $nuspecText = Get-Content -LiteralPath $nuspec.FullName -Raw -ErrorAction SilentlyContinue
                    $titleMatch = [regex]::Match($nuspecText, '<title>([^<]+)</title>')
                    if ($titleMatch.Success) {
                        $title = $titleMatch.Groups[1].Value.Trim()
                    }
                    if ([string]::IsNullOrWhiteSpace($title)) {
                        $idMatch = [regex]::Match($nuspecText, '<id>([^<]+)</id>')
                        if ($idMatch.Success) {
                            $title = $idMatch.Groups[1].Value.Trim()
                        }
                    }
                }
            }
        }
        catch {
            $null = $_
        }
        $packages.Add([pscustomobject]@{ Id = $id; Version = $version; Title = $title })
    }

    $outdated = @{}
    foreach ($line in @($outdatedScan.Output -split "`r?`n")) {
        if ([string]::IsNullOrWhiteSpace($line)) {
            continue
        }
        $parts = $line -split '\|'
        if ($parts.Count -lt 3) {
            continue
        }
        $id = $parts[0].Trim()
        if ([string]::IsNullOrWhiteSpace($id) -or $id -match '^(?i:ID)$') {
            continue
        }
        $pinned = $false
        if ($parts.Count -ge 4) {
            $pinned = ($parts[3].Trim() -eq 'true')
        }
        $outdated[$id] = [pscustomobject]@{
            Current = $parts[1].Trim()
            Available = $parts[2].Trim()
            Pinned = $pinned
        }
    }

    return [pscustomobject]@{
        Available = $true
        Packages = $packages.ToArray()
        Outdated = $outdated
        Status = $status
        Note = $note.Trim()
    }
}

function ConvertFrom-WingetTable {
    param([AllowEmptyString()][string]$Text)

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return @()
    }
    $clean = ConvertFrom-AnsiEscape -Text $Text
    $lines = @($clean -split "`r?`n")
    $headerIndex = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*Name\s+.*\bID\b') {
            $headerIndex = $i
            break
        }
    }
    if ($headerIndex -lt 0) {
        return @()
    }

    $header = $lines[$headerIndex]
    $idMatch = [regex]::Match($header, '\bID\b')
    $versionMatch = [regex]::Match($header, '\bVersion\b')
    $availableMatch = [regex]::Match($header, '(?:Verf(?:\u00FC|ue)?gbar|Verf\.|Available)')
    $sourceMatch = [regex]::Match($header, '(?:Quelle|Source)')
    $idPos = $idMatch.Index
    $versionPos = if ($versionMatch.Success) { $versionMatch.Index } else { -1 }
    $availablePos = if ($availableMatch.Success) { $availableMatch.Index } else { -1 }
    $sourcePos = if ($sourceMatch.Success) { $sourceMatch.Index } else { -1 }

    $rows = New-Object System.Collections.Generic.List[object]
    for ($i = $headerIndex + 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*$' -or $line -match '^-{3,}\s*$' -or $line -match '^\s*Name\s+') {
            continue
        }
        if ($line -match '(?i)^\s*(?:Es wurden|Es sind|Keine installierten|Keine Pakete|No installed|No package|Die folgenden|\d+\s+(?:Paket|package|upgrade))') {
            continue
        }
        if ($line.Length -le $idPos) {
            continue
        }
        $idEnd = $line.Length
        if ($versionPos -gt $idPos) {
            $idEnd = $versionPos
        }
        elseif ($availablePos -gt $idPos) {
            $idEnd = $availablePos
        }
        elseif ($sourcePos -gt $idPos) {
            $idEnd = $sourcePos
        }
        $id = Get-TextSlice -Line $line -Start $idPos -End $idEnd
        if ([string]::IsNullOrWhiteSpace($id) -or $id -match '\s' -or $id -match '^-+$') {
            continue
        }
        $name = if ($idPos -gt 0) { $line.Substring(0, [Math]::Min($idPos, $line.Length)).Trim() } else { '' }

        $version = ''
        if ($versionPos -ge 0) {
            $versionEnd = $line.Length
            if ($availablePos -gt $versionPos) {
                $versionEnd = $availablePos
            }
            elseif ($sourcePos -gt $versionPos) {
                $versionEnd = $sourcePos
            }
            $version = Get-TextSlice -Line $line -Start $versionPos -End $versionEnd
        }
        $available = ''
        if ($availablePos -ge 0) {
            $availableEnd = $line.Length
            if ($sourcePos -gt $availablePos) {
                $availableEnd = $sourcePos
            }
            $available = Get-TextSlice -Line $line -Start $availablePos -End $availableEnd
        }
        $source = ''
        if ($sourcePos -ge 0) {
            $source = Get-TextSlice -Line $line -Start $sourcePos -End -1
        }
        $rows.Add([pscustomobject]@{
                Name = ($name -replace [string][char]0x2026, '').Trim()
                Id = $id
                Version = $version
                Available = $available
                Source = $source
            })
    }
    return $rows.ToArray()
}

function ConvertFrom-WingetPinList {
    param([AllowEmptyString()][string]$Text)

    $pins = @{}
    if ([string]::IsNullOrWhiteSpace($Text)) {
        return $pins
    }
    $clean = ConvertFrom-AnsiEscape -Text $Text
    $lines = @($clean -split "`r?`n")
    $headerIndex = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*Name\s+.*\bID\b') {
            $headerIndex = $i
            break
        }
    }
    if ($headerIndex -lt 0) {
        return $pins
    }
    $header = $lines[$headerIndex]
    $idMatch = [regex]::Match($header, '\bID\b')
    $versionMatch = [regex]::Match($header, '\bVersion\b')
    $pinMatch = [regex]::Match($header, '(?i)(Pinning|Pinned|Pin|Sperre|Blockiert)')
    $idPos = $idMatch.Index
    $nextPos = -1
    if ($versionMatch.Success -and $versionMatch.Index -gt $idPos) {
        $nextPos = $versionMatch.Index
    }
    elseif ($pinMatch.Success -and $pinMatch.Index -gt $idPos) {
        $nextPos = $pinMatch.Index
    }
    for ($i = $headerIndex + 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*$' -or $line -match '^-{3,}\s*$' -or $line -match '^\s*Name\s+') {
            continue
        }
        if ($line.Length -le $idPos) {
            continue
        }
        $idEnd = if ($nextPos -gt $idPos) { $nextPos } else { $line.Length }
        $id = Get-TextSlice -Line $line -Start $idPos -End $idEnd
        if ([string]::IsNullOrWhiteSpace($id) -or $id -match '\s') {
            continue
        }
        $pinText = 'Pin aktiv'
        if ($pinMatch.Success -and $pinMatch.Index -gt $idPos) {
            $pinValue = Get-TextSlice -Line $line -Start $pinMatch.Index -End -1
            if (-not [string]::IsNullOrWhiteSpace($pinValue)) {
                $pinText = $pinValue
            }
        }
        $pins[$id] = $pinText
    }
    return $pins
}

function Merge-WingetRow {
    param(
        [object[]]$ListRows = @(),
        [object[]]$UpgradeRows = @()
    )

    $byId = @{}
    foreach ($row in @($ListRows) + @($UpgradeRows)) {
        if ($null -eq $row -or [string]::IsNullOrWhiteSpace($row.Id)) {
            continue
        }
        if ($byId.ContainsKey($row.Id)) {
            $existing = $byId[$row.Id]
            if ([string]::IsNullOrWhiteSpace($existing.Name) -and -not [string]::IsNullOrWhiteSpace($row.Name)) {
                $existing.Name = $row.Name
            }
            if (([string]::IsNullOrWhiteSpace($existing.Version) -or $existing.Version -eq 'Unknown') -and
                (-not [string]::IsNullOrWhiteSpace($row.Version) -and $row.Version -ne 'Unknown')) {
                $existing.Version = $row.Version
            }
            if ([string]::IsNullOrWhiteSpace($existing.Available) -and -not [string]::IsNullOrWhiteSpace($row.Available)) {
                $existing.Available = $row.Available
            }
            if ([string]::IsNullOrWhiteSpace($existing.Source) -and -not [string]::IsNullOrWhiteSpace($row.Source)) {
                $existing.Source = $row.Source
            }
        }
        else {
            $byId[$row.Id] = [pscustomobject]@{
                Name = $row.Name
                Id = $row.Id
                Version = $row.Version
                Available = $row.Available
                Source = $row.Source
            }
        }
    }
    return @($byId.Values)
}

function Get-WingetInventory {
    $winget = Get-ExecutablePath -Name 'winget.exe' -FallbackPaths @((Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'))
    if ([string]::IsNullOrWhiteSpace($winget)) {
        return [pscustomobject]@{ Available = $false; Rows = @(); Pins = @{}; Status = 'fehlt'; Note = 'winget nicht gefunden.' }
    }

    $note = ''
    $status = 'ok'
    $listScan = Invoke-CapturedProcess -FilePath $winget -ArgumentList @('list', '--accept-source-agreements', '--disable-interactivity') -TimeoutSeconds 180
    $upgradeScan = Invoke-CapturedProcess -FilePath $winget -ArgumentList @('upgrade', '--include-unknown', '--accept-source-agreements', '--disable-interactivity') -TimeoutSeconds 180
    $pinScan = Invoke-CapturedProcess -FilePath $winget -ArgumentList @('pin', 'list', '--disable-interactivity') -TimeoutSeconds 60

    foreach ($scan in @(
            @{ Label = 'winget list'; Result = $listScan },
            @{ Label = 'winget upgrade'; Result = $upgradeScan },
            @{ Label = 'winget pin list'; Result = $pinScan })) {
        $result = $scan.Result
        if ($result.TimedOut) {
            $status = 'teilweise'
            $note += "$($scan.Label): Zeitueberschreitung. "
        }
        elseif (-not [string]::IsNullOrWhiteSpace($result.ErrorMessage)) {
            $status = 'teilweise'
            $note += "$($scan.Label): $($result.ErrorMessage). "
        }
    }

    $listRows = @(ConvertFrom-WingetTable -Text $listScan.Output)
    $upgradeRows = @(ConvertFrom-WingetTable -Text $upgradeScan.Output)
    if ($listRows.Count -eq 0 -and -not $listScan.TimedOut -and [string]::IsNullOrWhiteSpace($listScan.ErrorMessage)) {
        $status = 'teilweise'
        $note += 'winget list: keine Tabelle erkannt. '
    }
    $rows = @(Merge-WingetRow -ListRows $listRows -UpgradeRows $upgradeRows)
    $pins = ConvertFrom-WingetPinList -Text $pinScan.Output

    return [pscustomobject]@{
        Available = $true
        Rows = $rows
        Pins = $pins
        Status = $status
        Note = $note.Trim()
    }
}

function Get-NpmRuntime {
    $npmCommand = Get-Command -Name 'npm.cmd' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $npmCommand) {
        $directory = Split-Path -Parent $npmCommand.Source
        $nodePath = Join-Path $directory 'node.exe'
        $cliPath = Join-Path $directory 'node_modules\npm\bin\npm-cli.js'
        if ((Test-Path -LiteralPath $nodePath -PathType Leaf) -and (Test-Path -LiteralPath $cliPath -PathType Leaf)) {
            return [pscustomobject]@{ Node = $nodePath; Cli = $cliPath; Display = $npmCommand.Source }
        }
    }
    $nodeCommand = Get-Command -Name 'node.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $nodeCommand) {
        $directory = Split-Path -Parent $nodeCommand.Source
        $cliPath = Join-Path $directory 'node_modules\npm\bin\npm-cli.js'
        if (Test-Path -LiteralPath $cliPath -PathType Leaf) {
            return [pscustomobject]@{ Node = $nodeCommand.Source; Cli = $cliPath; Display = 'node.exe' }
        }
    }
    return $null
}

function Get-NpmInventory {
    $runtime = Get-NpmRuntime
    if ($null -eq $runtime) {
        return [pscustomobject]@{ Available = $false; Packages = @(); Root = ''; Status = 'fehlt'; Note = 'npm nicht gefunden.' }
    }

    $note = ''
    $status = 'ok'
    $listScan = Invoke-CapturedProcess -FilePath $runtime.Node -ArgumentList @($runtime.Cli, 'ls', '-g', '--depth=0', '--json') -TimeoutSeconds 120
    $outdatedScan = Invoke-CapturedProcess -FilePath $runtime.Node -ArgumentList @($runtime.Cli, 'outdated', '-g', '--json') -TimeoutSeconds 180
    $rootScan = Invoke-CapturedProcess -FilePath $runtime.Node -ArgumentList @($runtime.Cli, 'root', '-g') -TimeoutSeconds 60

    $root = ''
    if (-not $rootScan.TimedOut -and [string]::IsNullOrWhiteSpace($rootScan.ErrorMessage)) {
        $root = ($rootScan.Output -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
        if ($null -eq $root) {
            $root = ''
        }
        $root = $root.Trim()
    }

    $installed = @{}
    if ($listScan.TimedOut -or -not [string]::IsNullOrWhiteSpace($listScan.ErrorMessage)) {
        $status = 'teilweise'
        $note += "npm ls: Zeitueberschreitung oder Fehler ($($listScan.ErrorMessage)). "
    }
    else {
        try {
            $json = $listScan.Output | ConvertFrom-Json
            if ($null -ne $json -and $null -ne $json.PSObject.Properties['dependencies'] -and $null -ne $json.dependencies) {
                foreach ($property in $json.dependencies.PSObject.Properties) {
                    $installed[$property.Name] = [string]$property.Value.version
                }
            }
        }
        catch {
            $status = 'teilweise'
            $note += "npm ls: JSON nicht lesbar ($($_.Exception.Message)). "
        }
    }

    $outdated = @{}
    if ($outdatedScan.TimedOut -or -not [string]::IsNullOrWhiteSpace($outdatedScan.ErrorMessage)) {
        $status = 'teilweise'
        $note += "npm outdated: Zeitueberschreitung oder Fehler ($($outdatedScan.ErrorMessage)). "
    }
    elseif (-not [string]::IsNullOrWhiteSpace($outdatedScan.Output)) {
        try {
            $json = $outdatedScan.Output | ConvertFrom-Json
            if ($null -ne $json) {
                foreach ($property in $json.PSObject.Properties) {
                    $latest = ''
                    if ($null -ne $property.Value.PSObject.Properties['latest']) {
                        $latest = [string]$property.Value.latest
                    }
                    $current = ''
                    if ($null -ne $property.Value.PSObject.Properties['current']) {
                        $current = [string]$property.Value.current
                    }
                    $outdated[$property.Name] = [pscustomobject]@{ Current = $current; Latest = $latest }
                }
            }
        }
        catch {
            $status = 'teilweise'
            $note += "npm outdated: JSON nicht lesbar ($($_.Exception.Message)). "
        }
    }

    $packages = New-Object System.Collections.Generic.List[object]
    foreach ($packageName in @($installed.Keys | Sort-Object)) {
        $version = $installed[$packageName]
        $latest = ''
        if ($outdated.ContainsKey($packageName)) {
            $latest = $outdated[$packageName].Latest
        }
        $location = ''
        if (-not [string]::IsNullOrWhiteSpace($root)) {
            $location = Join-Path $root ($packageName -replace '/', '\')
        }
        $packages.Add([pscustomobject]@{
                Name = $packageName
                Version = $version
                Latest = $latest
                Location = $location
            })
    }

    return [pscustomobject]@{
        Available = $true
        Packages = $packages.ToArray()
        Root = $root
        Status = $status
        Note = $note.Trim()
    }
}

function Get-StoreExternalInventory {
    $store = Get-ExecutablePath -Name 'store.exe' -FallbackPaths @((Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\store.exe'))
    if ([string]::IsNullOrWhiteSpace($store)) {
        return [pscustomobject]@{ Available = $false; Names = @(); Status = 'fehlt'; Note = 'Store-CLI (store.exe) nicht gefunden.' }
    }

    $note = ''
    $status = 'ok'
    $scan = $null
    $statusControlCExit = -1073741510
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $scan = Invoke-CapturedProcess -FilePath $store -ArgumentList @('updates') -TimeoutSeconds 90
        if ($scan.TimedOut -or -not [string]::IsNullOrWhiteSpace($scan.ErrorMessage) -or $scan.ExitCode -ne $statusControlCExit -or $attempt -eq 3) {
            break
        }
        Start-Sleep -Seconds 10
    }

    if ($scan.TimedOut) {
        $status = 'teilweise'
        $note = 'Store-CLI: Zeitueberschreitung.'
    }
    elseif (-not [string]::IsNullOrWhiteSpace($scan.ErrorMessage)) {
        $status = 'teilweise'
        $note = "Store-CLI: $($scan.ErrorMessage)."
    }
    elseif ($scan.ExitCode -ne 0) {
        $status = 'teilweise'
        $note = "Store-CLI: Exit-Code $($scan.ExitCode)."
    }

    $text = ConvertFrom-AnsiEscape -Text $scan.Output
    $text = $text -replace "`r", ''
    $names = New-Object System.Collections.Generic.List[string]
    $inSection = $false
    $headerPending = $false
    foreach ($line in ($text -split "`n")) {
        if ($line -match '(?i)^[ \t]*External application updates? available') {
            $inSection = $true
            $headerPending = $true
            continue
        }
        if (-not $inSection) {
            continue
        }
        if ($line -match [char]0x2514) {
            break
        }
        if ($line -notmatch [char]0x2502) {
            continue
        }
        $cells = @($line.Split([char]0x2502) | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
        if ($cells.Count -eq 0) {
            continue
        }
        if ($headerPending) {
            $headerPending = $false
            if ($cells[0] -eq 'Name') {
                continue
            }
        }
        if (-not $names.Contains($cells[0])) {
            $names.Add($cells[0])
        }
    }

    return [pscustomobject]@{
        Available = $true
        Names = $names.ToArray()
        Status = $status
        Note = $note
    }
}

# ---------------------------------------------------------------------------
# Zuordnung: Chocolatey und winget
# ---------------------------------------------------------------------------
function Get-ChocoAliasKey {
    param([string]$Id)

    if ($script:ChocoAliasPrimary.ContainsKey($Id)) {
        return $script:ChocoAliasPrimary[$Id]
    }
    return $Id
}

function Find-ChocoPackage {
    param([string]$Name)

    $normalized = ConvertTo-NormalizedName $Name
    if ([string]::IsNullOrWhiteSpace($normalized)) {
        return $null
    }

    # Conda wird ueber den eigenen Wartungsschritt 12 aktualisiert.
    if ($normalized -match '^(?:anaconda|miniconda)') {
        return $null
    }

    foreach ($override in $script:ChocoOverrides) {
        if ($normalized -match $override.Pattern) {
            $match = @($script:ChocoPackages | Where-Object { $_.Id -eq $override.Id } | Select-Object -First 1)
            if ($match.Count -gt 0) {
                return $match[0]
            }
        }
    }

    $genericTokens = @(
        'microsoft', 'windows', 'visual', 'studio', 'installer', 'install', 'uninstall',
        'remove', 'only', 'version', 'edition', 'runtime', 'desktop', 'redistributable',
        'client', 'tools', 'tool', 'build', 'update', 'updater', 'service', 'driver',
        'program', 'portable', 'free', 'open', 'source', 'software', 'system', 'server',
        'nvidia', 'intel', 'amd', 'realtek', 'package', 'app', 'apps'
    )
    $nameTokens = @(Get-NameToken $Name | Where-Object { $genericTokens -notcontains $_ })
    $best = $null
    $bestScore = 0
    foreach ($package in $script:ChocoPackages) {
        if ($package.Id -match '^(KB\d+|chocolatey|chocolatey-.*)') {
            continue
        }
        $candidates = @($package.Title, $package.Id.Replace('.', ' '), $package.Id)
        foreach ($candidate in $candidates) {
            if ([string]::IsNullOrWhiteSpace($candidate)) {
                continue
            }
            $candidateNormalized = ConvertTo-NormalizedName $candidate
            if ($candidateNormalized.Length -lt 3) {
                continue
            }

            $score = 0
            if ($normalized -eq $candidateNormalized) {
                $score = 10
            }
            elseif (($normalized.StartsWith($candidateNormalized) -or $candidateNormalized.StartsWith($normalized)) -and
                [Math]::Min($normalized.Length, $candidateNormalized.Length) -ge 4) {
                $score = 7
            }
            else {
                $candidateTokens = @(Get-NameToken $candidate | Where-Object { $genericTokens -notcontains $_ })
                $shared = @($nameTokens | Where-Object { $candidateTokens -contains $_ })
                if ($shared.Count -ge 2) {
                    $score = $shared.Count * 2
                    if ($shared -contains ($candidateTokens | Select-Object -First 1)) {
                        $score++
                    }
                }
            }

            if ($score -gt $bestScore) {
                $bestScore = $score
                $best = $package
            }
        }
    }

    if ($bestScore -ge 4) {
        return $best
    }
    return $null
}

function Test-ChocoPackageName {
    param([string]$Text)

    $normalized = ConvertTo-NormalizedName $Text
    if ($normalized.Length -lt 3) {
        return $false
    }
    foreach ($package in $script:ChocoPackages) {
        $idNormalized = ConvertTo-NormalizedName ($package.Id -replace '\.', ' ')
        $titleNormalized = ConvertTo-NormalizedName $package.Title
        if ($normalized -eq $idNormalized -or $normalized -eq $titleNormalized) {
            return $true
        }
    }
    return $false
}

function Find-WingetPackage {
    param([string]$Name)

    $normalized = ConvertTo-NormalizedName $Name
    if ([string]::IsNullOrWhiteSpace($normalized)) {
        return $null
    }

    $best = $null
    $bestScore = 0
    $prefer64 = $Name -match '64-bit|\bx64\b'
    foreach ($row in $script:WingetRows) {
        if ([string]::IsNullOrWhiteSpace($row.Id) -or $row.Id -match '^(ARP|MSIX)\\' -or $row.Id -match '\\Steam App \d+$') {
            continue
        }
        $rowName = ConvertTo-NormalizedName $row.Name
        if ([string]::IsNullOrWhiteSpace($rowName)) {
            continue
        }
        $score = 0
        if ($rowName -eq $normalized) {
            $score = 10
        }
        elseif ($rowName.Length -ge 4 -and ($normalized.StartsWith($rowName) -or $rowName.StartsWith($normalized))) {
            $score = 6
        }
        else {
            $idTail = ($row.Id -split '\.')[-1]
            $idTailNormalized = ConvertTo-NormalizedName $idTail
            if ($idTailNormalized.Length -ge 4 -and $normalized -match ('^' + [regex]::Escape($idTailNormalized) + '(\s|$)')) {
                $score = 4
            }
        }

        $rowHas64 = $row.Name -match '64-bit|\bx64\b'
        if ($prefer64 -eq $rowHas64) {
            $score++
        }

        $better = $score -gt $bestScore
        if (-not $better -and $score -eq $bestScore -and $null -ne $best) {
            if (-not [string]::IsNullOrWhiteSpace($row.Available) -and [string]::IsNullOrWhiteSpace($best.Available)) {
                $better = $true
            }
        }
        if ($better) {
            $bestScore = $score
            $best = $row
        }
    }

    if ($bestScore -ge 4) {
        # Bausteine wie Sprach- oder Hilfspakete nicht auf das Hauptpaket abbilden.
        $componentWords = @('language', 'lang', 'help', 'addon', 'add', 'extension')
        if ($normalized -match '\b(?:language|lang|help)\s*packs?\b|\badd-?on\b|\bextensions?\b') {
            $bestRowName = ConvertTo-NormalizedName $best.Name
            $nameWord = ''
            foreach ($word in $componentWords) {
                if ($normalized -match ('\b' + [regex]::Escape($word) + '\b')) {
                    $nameWord = $word
                    break
                }
            }
            if (-not [string]::IsNullOrWhiteSpace($nameWord) -and $bestRowName -notmatch ('\b' + [regex]::Escape($nameWord) + '\b')) {
                return $null
            }
        }
        return $best
    }
    return $null
}

# ---------------------------------------------------------------------------
# Portable Verzeichnisse
# ---------------------------------------------------------------------------
function Get-ExecutableFilesBounded {
    param(
        [Parameter(Mandatory = $true)][string]$RootPath,
        [int]$MaxDepth = 6,
        [string[]]$PruneNames = @()
    )

    $prune = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($name in $PruneNames) {
        [void]$prune.Add($name)
    }
    $files = New-Object System.Collections.Generic.List[object]
    $queue = New-Object 'System.Collections.Generic.Queue[object]'
    $queue.Enqueue([pscustomobject]@{ Path = $RootPath; Depth = 0 })
    while ($queue.Count -gt 0) {
        $current = $queue.Dequeue()
        try {
            foreach ($file in @(Get-ChildItem -LiteralPath $current.Path -File -Filter '*.exe' -ErrorAction SilentlyContinue)) {
                $files.Add([pscustomobject]@{
                        Path = $file.FullName
                        Name = $file.Name
                        Depth = $current.Depth
                        Length = $file.Length
                    })
            }
        }
        catch {
            $null = $_
        }
        if ($current.Depth -ge $MaxDepth) {
            continue
        }
        try {
            foreach ($directory in @(Get-ChildItem -LiteralPath $current.Path -Directory -ErrorAction SilentlyContinue)) {
                if ($null -ne $directory.Attributes -and ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                    continue
                }
                if ($prune.Contains($directory.Name) -or $directory.Name -match '^UE_\d') {
                    continue
                }
                $queue.Enqueue([pscustomobject]@{ Path = $directory.FullName; Depth = $current.Depth + 1 })
            }
        }
        catch {
            $null = $_
        }
    }
    return $files.ToArray()
}

function Select-PrimaryExecutable {
    param(
        [Parameter(Mandatory = $true)]$Unit,
        [Parameter(Mandatory = $true)][string]$HelperPattern
    )

    $labelNorm = ConvertTo-NormalizedName $Unit.LabelName
    $labelTokens = @(Get-NameToken $Unit.LabelName | Where-Object { $_ -notin @('portable', 'app', 'apps', 'bin', 'x64', 'x86', 'win', 'windows', 'console', 'desktop', 'launcher', 'program', 'programs', 'multi', 'konsole', 'emulator') })
    $candidates = New-Object System.Collections.Generic.List[object]
    foreach ($file in $Unit.Files) {
        if ($file.Name -match $HelperPattern) {
            continue
        }
        $base = [IO.Path]::GetFileNameWithoutExtension($file.Name)
        $exeNorm = ConvertTo-NormalizedName $base
        $exeTokens = @(Get-NameToken $base)
        $score = 0
        if ($file.Depth -eq 0) {
            $score += 5
        }
        elseif ($file.Depth -eq 1) {
            $score += 3
        }
        elseif ($file.Depth -eq 2) {
            $score += 1
        }
        if ($exeNorm.Length -ge 4 -and $labelNorm.Length -ge 4) {
            if ($exeNorm -eq $labelNorm) {
                $score += 12
            }
            elseif ($labelNorm -like "*$exeNorm*") {
                $score += 8
            }
            elseif ($exeNorm -like "*$labelNorm*") {
                $score += 8
            }
            else {
                $shared = @($labelTokens | Where-Object { $exeTokens -contains $_ })
                $score += 2 * $shared.Count
            }
        }
        if ($file.Length -ge 1048576) {
            $score += 4
        }
        elseif ($file.Length -ge 307200) {
            $score += 3
        }
        elseif ($file.Length -ge 102400) {
            $score += 2
        }
        elseif ($file.Length -ge 40960) {
            $score += 1
        }
        $candidates.Add([pscustomobject]@{ File = $file; Score = $score })
    }
    if ($candidates.Count -eq 0) {
        return $null
    }

    $sortProperties = @(
        @{ Expression = 'Score'; Descending = $true },
        @{ Expression = { $_.File.Depth }; Ascending = $true },
        @{ Expression = { $_.File.Length }; Descending = $true }
    )
    $ordered = @($candidates | Sort-Object -Property $sortProperties | Select-Object -First 16)

    $best = $null
    $bestScore = [int]::MinValue
    foreach ($candidate in $ordered) {
        $total = $candidate.Score
        try {
            $versionInfo = [Diagnostics.FileVersionInfo]::GetVersionInfo($candidate.File.Path)
            if (-not [string]::IsNullOrWhiteSpace($versionInfo.ProductName)) {
                $total += 2
            }
            if (-not [string]::IsNullOrWhiteSpace($versionInfo.FileDescription)) {
                $total += 1
            }
            if (-not [string]::IsNullOrWhiteSpace($versionInfo.CompanyName)) {
                $total += 1
            }
        }
        catch {
            $null = $_
        }
        if ($total -gt $bestScore) {
            $bestScore = $total
            $best = $candidate.File
        }
    }
    return $best
}

function Get-PortableDisplayName {
    param($Unit, $VersionInfo)

    $folderName = if (-not [string]::IsNullOrWhiteSpace($Unit.SingleExe)) {
        [IO.Path]::GetFileNameWithoutExtension($Unit.SingleExe)
    }
    else {
        Split-Path -Leaf $Unit.UnitPath
    }
    $label = $folderName
    if ([string]::IsNullOrWhiteSpace($Unit.SingleExe) -and $Unit.UnitPath -ne $Unit.Root.Path) {
        $topPath = Join-Path $Unit.Root.Path $Unit.TopName
        if ($Unit.UnitPath -eq $topPath) {
            $label = $folderName
        }
        else {
            $leaf = Split-Path -Leaf $Unit.UnitPath
            if ($leaf -match '^(?i:bin|app|apps|x64|x86|v?\d[\w.-]*)$') {
                $label = $Unit.TopName
            }
            else {
                $label = $leaf
            }
        }
    }

    $generic = '^(?:microsoft|windows|application|program|app|setup|installer|uninstall|update|updater|portable|launcher|crash|helper|service|electron|node\.js|python|java|openjdk|runtime)$'
    $product = ''
    if ($null -ne $VersionInfo) {
        $product = ([string]$VersionInfo.ProductName).Trim()
    }
    $labelNormalized = ConvertTo-NormalizedName $label
    $productNormalized = ConvertTo-NormalizedName $product
    if ($label -match '^(?i:steamcmd)$' -and $productNormalized -eq 'steam') {
        return $label
    }
    if (@($Unit.Files).Count -gt 30 -and $productNormalized.Length -gt $labelNormalized.Length) {
        return $label
    }
    if (-not [string]::IsNullOrWhiteSpace($product) -and $productNormalized -eq $labelNormalized) {
        return $label
    }
    if (-not [string]::IsNullOrWhiteSpace($product) -and $product -notmatch $generic -and $product -notmatch '(?i)^microsoft(\u00AE)? windows(\u00AE)?') {
        return $product
    }
    $description = ''
    if ($null -ne $VersionInfo) {
        $description = ([string]$VersionInfo.FileDescription).Trim()
    }
    if (-not [string]::IsNullOrWhiteSpace($description) -and $description -notmatch $generic) {
        return $description
    }
    return $label
}

function Get-PortableVersion {
    param($Primary, $VersionInfo)

    if ($null -eq $Primary) {
        return $script:Dash
    }
    if ($null -eq $VersionInfo) {
        try {
            $VersionInfo = [Diagnostics.FileVersionInfo]::GetVersionInfo($Primary.Path)
        }
        catch {
            return $script:Dash
        }
    }
    $values = @()
    if ($null -ne $VersionInfo) {
        $values += ([string]$VersionInfo.ProductVersion).Trim()
        $values += ([string]$VersionInfo.FileVersion).Trim()
    }
    foreach ($value in $values) {
        if ([string]::IsNullOrWhiteSpace($value)) {
            continue
        }
        $match = [regex]::Match($value, '\d+(?:\.\d+)+')
        if ($match.Success) {
            return $match.Value
        }
        if ($value -match '^[0-9A-Za-z][0-9A-Za-z._-]{0,24}$') {
            return $value
        }
    }
    return $script:Dash
}

function Get-PortableProgramInventory {
    param(
        [string[]]$RegistryPathReferences = @()
    )

    $roots = @(
        @{ Path = 'C:\SDRSharp'; Category = 'Portabel'; ExcludeTop = @(); ChocoCrossCheck = $false },
        @{ Path = 'C:\tools'; Category = 'Portabel'; ExcludeTop = @(); ChocoCrossCheck = $true },
        @{ Path = 'C:\Program Files\Zubehoer'; Category = 'Portabel'; ExcludeTop = @(); ChocoCrossCheck = $false },
        @{ Path = 'C:\Program Files (x86)\Zubehoer'; Category = 'Portabel'; ExcludeTop = @(); ChocoCrossCheck = $false },
        @{ Path = 'D:\SteamLibrary'; Category = 'Portabel'; ExcludeTop = @('steamapps'); ChocoCrossCheck = $false },
        @{ Path = 'D:\Virtual Machines\Emulation'; Category = 'Emulator'; ExcludeTop = @('bios', 'roms', 'eXoDOS', 'storage'); ChocoCrossCheck = $false },
        @{ Path = 'E:\U3_Programme'; Category = 'Portabel'; ExcludeTop = @(); ChocoCrossCheck = $false }
    )
    $pruneNames = @(
        'plugins', 'plugins64', 'plug-ins', 'locales', 'localization', 'languages', 'language', 'lang',
        'themes', 'skins', 'cache', 'caches', 'logs', 'log', 'jre', 'node_modules', 'samples',
        'help', 'doc', 'docs', 'licenses', 'translations', 'content', 'source', 'intermediate',
        'saved', 'deriveddatacache', '__pycache__', '.git'
    )
    $helperPattern = '(?i)(^|[^a-z])(unins\d*|uninstall(?:er)?|uninst|setup|install(?:er)?|update|updater|gup|elevate|elevator|crash|crashsender|crashreporter|crashhelper|reporter|report|helper|service|daemon|telemetry|vc[_-]?redist|vcredist|dxsetup|dotnetfx|dpinst|makelang|gdbus|gspawn|plugin-container|nmhproxy|minidump|werfault|auxsetup|spuninst|qtwebengineprocess|jabswitch|java|javaw|javac|deno|ffmpeg|ffprobe|ffplay|yt-dlp|lua\d*|zip|unzip|7za|zadig|httpget)([^a-z]|$)'

    $units = New-Object System.Collections.Generic.List[object]
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root.Path -PathType Container)) {
            continue
        }
        $topDirectories = @(Get-ChildItem -LiteralPath $root.Path -Directory -ErrorAction SilentlyContinue | Sort-Object Name)
        foreach ($topDirectory in $topDirectories) {
            if ($null -ne $topDirectory.Attributes -and ($topDirectory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                continue
            }
            if ($root.ExcludeTop -contains $topDirectory.Name) {
                continue
            }
            if ($pruneNames -contains $topDirectory.Name) {
                continue
            }
            if ($root.ChocoCrossCheck -and (Test-ChocoPackageName -Text $topDirectory.Name)) {
                continue
            }
            if (Test-AnyPathRelation -Path $topDirectory.FullName -References $RegistryPathReferences) {
                continue
            }

            $files = @(Get-ExecutableFilesBounded -RootPath $topDirectory.FullName -MaxDepth 6 -PruneNames $pruneNames)
            if ($files.Count -eq 0) {
                continue
            }
            $mainDirect = @($files | Where-Object { $_.Depth -eq 0 -and $_.Name -notmatch $helperPattern })
            if ($mainDirect.Count -gt 0) {
                $units.Add([pscustomobject]@{
                        Root = $root
                        TopName = $topDirectory.Name
                        UnitPath = $topDirectory.FullName
                        LabelName = $topDirectory.Name
                        Files = $files
                        SingleExe = ''
                    })
                continue
            }

            $subCandidates = New-Object System.Collections.Generic.List[object]
            foreach ($subDirectory in @(Get-ChildItem -LiteralPath $topDirectory.FullName -Directory -ErrorAction SilentlyContinue | Sort-Object Name)) {
                if ($null -ne $subDirectory.Attributes -and ($subDirectory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                    continue
                }
                if ($pruneNames -contains $subDirectory.Name -or $subDirectory.Name -match '^UE_\d') {
                    continue
                }
                $prefix = $subDirectory.FullName.TrimEnd('\') + '\'
                $subFiles = @($files | Where-Object { $_.Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) })
                if ($subFiles.Count -eq 0) {
                    continue
                }
                $hasMain = @($subFiles | Where-Object { $_.Name -notmatch $helperPattern }).Count -gt 0
                if ($hasMain) {
                    $subCandidates.Add([pscustomobject]@{ SubDirectory = $subDirectory; Files = $subFiles })
                }
            }

            if ($subCandidates.Count -eq 0) {
                continue
            }
            if ($subCandidates.Count -eq 1) {
                $units.Add([pscustomobject]@{
                        Root = $root
                        TopName = $topDirectory.Name
                        UnitPath = $topDirectory.FullName
                        LabelName = $topDirectory.Name
                        Files = $subCandidates[0].Files
                        SingleExe = ''
                    })
            }
            else {
                foreach ($candidate in $subCandidates) {
                    $units.Add([pscustomobject]@{
                            Root = $root
                            TopName = $topDirectory.Name
                            UnitPath = $candidate.SubDirectory.FullName
                            LabelName = ($topDirectory.Name + ' ' + $candidate.SubDirectory.Name)
                            Files = $candidate.Files
                            SingleExe = ''
                        })
                }
            }
        }

        foreach ($fileInfo in @(Get-ChildItem -LiteralPath $root.Path -File -Filter '*.exe' -ErrorAction SilentlyContinue | Sort-Object Name)) {
            if ($fileInfo.Name -match $helperPattern) {
                continue
            }
            if (Test-AnyPathRelation -Path $fileInfo.FullName -References $RegistryPathReferences) {
                continue
            }
            $fileEntry = [pscustomobject]@{
                Path = $fileInfo.FullName
                Name = $fileInfo.Name
                Depth = 0
                Length = $fileInfo.Length
            }
            $units.Add([pscustomobject]@{
                    Root = $root
                    TopName = $fileInfo.BaseName
                    UnitPath = $root.Path
                    LabelName = $fileInfo.BaseName
                    Files = @($fileEntry)
                    SingleExe = $fileInfo.FullName
                })
        }
    }

    $entries = New-Object System.Collections.Generic.List[object]
    foreach ($unit in $units) {
        $primary = Select-PrimaryExecutable -Unit $unit -HelperPattern $helperPattern
        if ($null -eq $primary) {
            continue
        }
        $versionInfo = $null
        try {
            $versionInfo = [Diagnostics.FileVersionInfo]::GetVersionInfo($primary.Path)
        }
        catch {
            $null = $_
        }
        $name = Get-PortableDisplayName -Unit $unit -VersionInfo $versionInfo
        $version = Get-PortableVersion -Primary $primary -VersionInfo $versionInfo
        $publisher = 'Portabel'
        if ($null -ne $versionInfo -and -not [string]::IsNullOrWhiteSpace($versionInfo.CompanyName)) {
            $publisher = $versionInfo.CompanyName.Trim()
        }
        $relative = $primary.Path
        if (-not [string]::IsNullOrWhiteSpace($unit.UnitPath) -and $relative.StartsWith($unit.UnitPath, [StringComparison]::OrdinalIgnoreCase)) {
            $relative = $relative.Substring($unit.UnitPath.Length).TrimStart('\')
        }
        $hint = "Portabel: $relative"
        if ($version -ne $script:Dash) {
            $hint += " (Version $version)"
        }
        $entries.Add((ConvertTo-InventoryEntry -Name $name -Version $version -Publisher $publisher -Source 'Portabel' -Category $unit.Root.Category -InstallLocation $unit.UnitPath -Portable $true -Emulator ($unit.Root.Category -eq 'Emulator') -Hint $hint))
    }
    return $entries.ToArray()
}

# ---------------------------------------------------------------------------
# Eintrags- und Bewertungslogik
# ---------------------------------------------------------------------------
function ConvertTo-InventoryEntry {
    param(
        [string]$Name = '',
        [string]$Version = '',
        [string]$Publisher = '',
        [string]$Source = '',
        [string]$Category = '',
        [string]$InstallLocation = '',
        [string]$Chocolatey = '',
        [string]$WingetId = '',
        [string]$WingetSource = '',
        [string]$WingetAvailable = '',
        [string]$NpmPackage = '',
        [string]$NpmLatest = '',
        [string]$ChocoAvailable = '',
        [bool]$StoreExternal = $false,
        [bool]$Portable = $false,
        [bool]$Emulator = $false,
        [bool]$AppxStoreSigned = $false,
        [bool]$AppxShellExtension = $false,
        [bool]$AppxWslPlatform = $false,
        [bool]$AppxManufacturer = $false,
        [string]$AppxName = '',
        [string]$Hint = ''
    )

    return [pscustomobject]@{
        Name = $Name
        Version = $Version
        Hersteller = $Publisher
        Quelle = $Source
        Kategorie = $Category
        Installationsort = $InstallLocation
        Laufwerk = ''
        Chocolatey = $Chocolatey
        WingetId = $WingetId
        WingetQuelle = $WingetSource
        WingetVerfuegbar = $WingetAvailable
        npmPaket = $NpmPackage
        UpdateWeg = ''
        VerfuegbareVersion = ''
        MajorUpgrade = ''
        PinStatus = ''
        Rubrik = ''
        AbgedecktDurch = ''
        Vorschlag = ''
        Hinweis = ''
        Entscheidung = ''
        _NpmLatest = $NpmLatest
        _ChocoAvailable = $ChocoAvailable
        _StoreExternal = $StoreExternal
        _Portable = $Portable
        _Emulator = $Emulator
        _AppxStoreSigned = $AppxStoreSigned
        _AppxShellExtension = $AppxShellExtension
        _AppxWslPlatform = $AppxWslPlatform
        _AppxManufacturer = $AppxManufacturer
        _AppxName = $AppxName
        _Hint = $Hint
    }
}

function Get-ProgramCategory {
    param(
        [string]$Name,
        [string]$InstallLocation,
        [bool]$Store,
        [bool]$ChocoOnly,
        [string[]]$SteamGameNames = @()
    )

    if ($Store) {
        return 'Store-App'
    }
    if ($ChocoOnly) {
        return 'CLI-Tool (Chocolatey)'
    }
    $normalized = ConvertTo-NormalizedName $Name
    $steamMatch = $false
    foreach ($steamName in @($SteamGameNames)) {
        if ([string]::IsNullOrWhiteSpace($steamName)) {
            continue
        }
        if ($normalized -eq $steamName -or $normalized.StartsWith($steamName) -or $steamName.StartsWith($normalized)) {
            $steamMatch = $true
            break
        }
    }
    if ($Name -match '^Steam(?:VR)?$' -or $InstallLocation -match '\\steamapps\\common\\' -or $Name -match '^Steam App ' -or $steamMatch) {
        return 'Spiel (Steam)'
    }
    if ($Name -match '^(Microsoft Visual C\+\+|Microsoft \.NET|Microsoft ASP\.NET|Microsoft Windows Desktop Runtime|Microsoft Windows Application Compatibility|Microsoft Server Speech|Microsoft Web Deploy|Microsoft GameInput|OpenAL|NVIDIA PhysX|oneAPI|Microsoft-System-CLR|vs_CoreEditorFonts|Windows-Treiberpaket)') {
        return 'Laufzeit'
    }
    if ($Name -match 'Treiber|Driver|DriverPackage|Audio Driver|Ethernet Controller|Wireless LAN|Chipset|Serial IO|HID Event|Management Engine|CUDA Toolkit|NVIDIA Grafiktreiber|Realtek|NaturalPoint USB|libusb|Npcap|PawnIO|cyberJack') {
        return 'Treiber'
    }
    return 'Programm'
}

function Add-CoverageItem {
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][System.Collections.Generic.List[object]]$List,
        [Parameter(Mandatory = $true)][string]$Key,
        [string]$Detail = ''
    )

    foreach ($item in $List) {
        if ($item.Key -eq $Key) {
            return
        }
    }
    $label = if ($script:Context.StepLabels.ContainsKey($Key)) { $script:Context.StepLabels[$Key] } else { $Key }
    $List.Add([pscustomobject]@{ Key = $Key; Label = $label; Detail = $Detail })
}

function Get-InventoryAssessment {
    param([Parameter(Mandatory = $true)]$Entry)

    $dash = $script:Dash
    $name = [string]$Entry.Name
    $normalized = ConvertTo-NormalizedName $name
    $category = [string]$Entry.Kategorie
    $notes = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($Entry._Hint)) {
        $notes.Add(([string]$Entry._Hint).Trim())
    }

    $covered = New-Object System.Collections.Generic.List[object]

    # Bloatware-Ziele (Schritt 5)
    if (-not [string]::IsNullOrWhiteSpace($Entry._AppxName)) {
        foreach ($definition in @($script:Context.Bloatware)) {
            if ($definition.Type -ne 'Appx') {
                continue
            }
            foreach ($pattern in @($definition.Match)) {
                if ($Entry._AppxName -like $pattern) {
                    Add-CoverageItem -List $covered -Key 'Bloatware' -Detail "Bloatware-Ziel '$($definition.Name)'; Schritt 5 deinstalliert/deaktiviert es."
                    break
                }
            }
        }
    }
    else {
        foreach ($definition in @($script:Context.Bloatware)) {
            if ($definition.Type -ne 'Registry') {
                continue
            }
            foreach ($pattern in @($definition.Match)) {
                if ($name -match $pattern) {
                    Add-CoverageItem -List $covered -Key 'Bloatware' -Detail "Bloatware-Ziel '$($definition.Name)'; Schritt 5 deinstalliert/deaktiviert es."
                    break
                }
            }
        }
    }

    # ArtCraft-Apps (Schritt 9)
    if (-not [string]::IsNullOrWhiteSpace($script:ArtCraftPattern) -and $name -match $script:ArtCraftPattern) {
        Add-CoverageItem -List $covered -Key 'ArtCraft' -Detail 'ArtCraft-App; Schritt 9 aktualisiert sie.'
    }

    # Spiele/Launcher (Schritt 10)
    if ($category -eq 'Spiel (Steam)' -or $name -match '^(?:Steam|SteamVR|Ubisoft Connect|Epic Games Launcher|Epic Online Services|Knossos\.NET|Knossos|Meta Horizon Link|Meta Horizon|Rai Pal)(?:\s|$)') {
        Add-CoverageItem -List $covered -Key 'Games' -Detail 'Spiel/Launcher; Schritt 10 aktualisiert ihn.'
    }

    # VirtualBox (Schritt 11)
    if ($name -match '^Oracle VirtualBox(?:\s|$)') {
        Add-CoverageItem -List $covered -Key 'VirtualBox' -Detail 'VirtualBox; Schritt 11 aktualisiert ueber winget.'
    }

    # MiKTeX und LyX (Schritt 7)
    if ($name -match '^MiKTeX(?:\s|$)' -or $name -match '^LyX(?:\s|$)') {
        Add-CoverageItem -List $covered -Key 'MikTex' -Detail 'MiKTeX/LyX; Schritt 7 aktualisiert es.'
    }

    # Java (Schritt 8)
    if ($name -match '^(?:Java\s+8(?:\s|$)|Java\(TM\))') {
        Add-CoverageItem -List $covered -Key 'Java' -Detail 'Oracle JRE 8; Schritt 8 aktualisiert es.'
    }

    # Conda (Schritt 12)
    if ($name -match '^(?:Anaconda|Miniconda)') {
        Add-CoverageItem -List $covered -Key 'Conda' -Detail 'Conda; Schritt 12 aktualisiert Conda und Environments.'
    }

    # CLI-Tools (Schritt 13)
    if ($name -match $script:CliCoveragePattern -or (-not [string]::IsNullOrWhiteSpace($Entry.npmPaket) -and $Entry.npmPaket -match $script:CliCoveragePattern)) {
        Add-CoverageItem -List $covered -Key 'CliTools' -Detail 'CLI-Tool; Schritt 13 aktualisiert es ueber seinen eigenen Update-Befehl.'
    }

    # WSL-Distribution (Schritt 16)
    if ($name -match '^Ubuntu(?:\s|$)' -or $Entry._AppxName -match '^CanonicalGroupLimited\.Ubuntu') {
        Add-CoverageItem -List $covered -Key 'Wsl' -Detail 'Ubuntu-Distribution; Schritt 16 aktualisiert ueber WSL.'
    }

    # Spybot (Schritt 20)
    if ($name -match '^Spybot(?:\s|$)') {
        Add-CoverageItem -List $covered -Key 'Spybot' -Detail 'Spybot; Schritt 20 aktualisiert es.'
    }

    # Microsoft Store (Schritt 22)
    if ($Entry._AppxStoreSigned -or $category -eq 'Store-App' -or $Entry.WingetQuelle -eq 'msstore') {
        Add-CoverageItem -List $covered -Key 'Store' -Detail 'Store-signiertes Paket; Schritt 22 Microsoft Store Updates.'
    }
    elseif ($script:StoreExternalWhitelist -contains $normalized) {
        if ($Entry._StoreExternal) {
            Add-CoverageItem -List $covered -Key 'Store' -Detail 'Store-fremde Anwendung mit Update; ueber die optionale Store-fremde-Apps-Option in Schritt 22 (winget-Whitelist).'
        }
        else {
            Add-CoverageItem -List $covered -Key 'Store' -Detail 'Store-fremde Anwendung in der Schritt-22-Whitelist (optionale TUI-Option storeExt); Store-CLI meldet derzeit kein Update.'
        }
    }

    # Chocolatey (Schritt 4)
    if (-not [string]::IsNullOrWhiteSpace($Entry.Chocolatey)) {
        Add-CoverageItem -List $covered -Key 'Choco' -Detail "Chocolatey-Paket '$($Entry.Chocolatey)'; Schritt 4 aktualisiert alle Pakete."
    }

    $available = ''
    if (-not [string]::IsNullOrWhiteSpace($Entry.WingetVerfuegbar) -and $Entry.WingetVerfuegbar -ne $dash) {
        $available = $Entry.WingetVerfuegbar
    }
    elseif (-not [string]::IsNullOrWhiteSpace($Entry._NpmLatest)) {
        $available = $Entry._NpmLatest
    }
    elseif (-not [string]::IsNullOrWhiteSpace($Entry._ChocoAvailable)) {
        $available = $Entry._ChocoAvailable
    }
    $Entry.VerfuegbareVersion = if ([string]::IsNullOrWhiteSpace($available)) { $dash } else { $available }

    $majorValue = $dash
    if (-not [string]::IsNullOrWhiteSpace($available) -and -not [string]::IsNullOrWhiteSpace($Entry.Version) -and $Entry.Version -ne $dash) {
        if (Test-IsMajorUpgrade -Installed $Entry.Version -Available $available) {
            $majorValue = 'Ja'
        }
        else {
            $majorValue = 'Nein'
        }
    }
    $Entry.MajorUpgrade = $majorValue

    $pinText = $dash
    if (-not [string]::IsNullOrWhiteSpace($Entry.WingetId) -and $script:WingetPins.ContainsKey($Entry.WingetId)) {
        $pinText = 'winget: ' + [string]$script:WingetPins[$Entry.WingetId]
    }
    if (-not [string]::IsNullOrWhiteSpace($Entry.Chocolatey) -and $script:ChocoOutdated.ContainsKey($Entry.Chocolatey)) {
        if ($script:ChocoOutdated[$Entry.Chocolatey].Pinned) {
            if ($pinText -eq $dash) { $pinText = 'Chocolatey-Pin' } else { $pinText = $pinText + '; Chocolatey-Pin' }
        }
    }
    $Entry.PinStatus = $pinText

    # Bereits abgedeckt
    if ($covered.Count -gt 0) {
        $Entry.Rubrik = 'bereits abgedeckt'
        $Entry.AbgedecktDurch = (@($covered | ForEach-Object { $_.Label }) -join '; ')
        $wegByKey = @{
            Bloatware = 'Deinstallation'; ArtCraft = 'ArtCraft'; Games = 'Spiele-Launcher'; VirtualBox = 'winget';
            MikTex = 'MiKTeX/LyX'; Java = 'Java-Update'; Conda = 'Conda'; CliTools = 'CLI-Tool';
            Wsl = 'WSL'; Spybot = 'Spybot'; Store = 'Microsoft Store'; Choco = 'Chocolatey'
        }
        $primaryKey = $covered[0].Key
        $Entry.UpdateWeg = $wegByKey[$primaryKey]
        $Entry.Vorschlag = 'Keine Erweiterung noetig (bereits abgedeckt).'
        foreach ($item in $covered) {
            if (-not [string]::IsNullOrWhiteSpace($item.Detail)) {
                $notes.Add($item.Detail)
            }
        }
        $Entry.Hinweis = (@($notes | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique) -join ' ')
        return
    }

    $isPortable = [bool]$Entry._Portable -or [bool]$Entry._Emulator
    $isWinget = (-not [string]::IsNullOrWhiteSpace($Entry.WingetId)) -and ($Entry.WingetQuelle -eq 'winget')
    $isNpm = -not [string]::IsNullOrWhiteSpace($Entry.npmPaket)

    $selfRule = $null
    foreach ($rule in $script:SelfUpdateRules) {
        if ($normalized -match $rule.Pattern) {
            $selfRule = $rule
            break
        }
    }

    if ($category -eq 'Treiber' -or $category -eq 'Laufzeit') {
        $Entry.Rubrik = 'nicht ins Skript'
        $Entry.UpdateWeg = 'Windows Update/Hersteller'
        $Entry.Vorschlag = 'Nicht ins Skript; Laufzeit/Treiber ueber Windows Update, Chocolatey oder Hersteller pflegen.'
        $notes.Add('Laufzeit/Treiber; Updates ueber Hersteller, Windows Update oder Chocolatey.')
    }
    elseif ($Entry._AppxShellExtension) {
        $Entry.Rubrik = 'nicht ins Skript'
        $Entry.UpdateWeg = 'Mit Hauptanwendung'
        $Entry.Vorschlag = 'Nicht ins Skript; mit der Hauptanwendung aktualisieren.'
        $notes.Add('MSIX-Erweiterung (Shell/Integration); wird mit der Hauptanwendung gepflegt.')
    }
    elseif ($Entry._AppxWslPlatform) {
        $Entry.Rubrik = 'nur mit Whitelist/Freigabe'
        $Entry.UpdateWeg = 'wsl --update'
        $Entry.Vorschlag = 'wsl --update pruefen und in den WSL-Schritt aufnehmen.'
        $notes.Add('WSL-Plattform; Update ueber Store/Windows Update oder wsl --update.')
    }
    elseif ($Entry._AppxManufacturer) {
        $Entry.Rubrik = 'nicht ins Skript'
        $Entry.UpdateWeg = 'Selbstupdate/Hersteller'
        $Entry.Vorschlag = 'Nicht ins Skript; Update ueber den Hersteller.'
        $notes.Add('MSIX aus Herstellerquelle (nicht Store); Update ueber den Hersteller.')
    }
    elseif ($null -ne $selfRule) {
        $Entry.Rubrik = 'nicht ins Skript'
        $Entry.UpdateWeg = 'Selbstupdate/Hersteller'
        $Entry.Vorschlag = 'Nicht ins Skript; Selbstupdate/Hersteller-Tool nutzen.'
        $notes.Add($selfRule.Note)
    }
    elseif ($Entry._StoreExternal) {
        $Entry.Rubrik = 'nur mit Whitelist/Freigabe'
        $Entry.UpdateWeg = 'Microsoft Store (extern)/winget'
        $Entry.Vorschlag = 'Store-fremde Anwendung: winget-ID pruefen und in die Schritt-22-Whitelist aufnehmen.'
        $notes.Add('Store-CLI meldet Update fuer eine Store-fremde Anwendung.')
    }
    elseif ($isPortable) {
        $Entry.Rubrik = 'nur melden'
        $Entry.UpdateWeg = 'Portabel/manuell'
        $Entry.Vorschlag = 'Nur melden; portables Programm manuell aktualisieren.'
        $notes.Add('Portables Programm; kein automatisierter Update-Weg im Skript.')
        if (-not [string]::IsNullOrWhiteSpace($Entry.WingetId)) {
            $notes.Add("winget-Paket $($Entry.WingetId) bekannt; portables Programm bleibt manuell.")
        }
    }
    elseif ($isNpm) {
        $Entry.UpdateWeg = 'npm'
        if ($majorValue -eq 'Ja') {
            $Entry.Rubrik = 'nur mit Whitelist/Freigabe'
            $Entry.Vorschlag = "Major-Upgrade per npm (npm install -g $($Entry.npmPaket)@latest) nur mit Freigabe."
            $notes.Add("npm-Major-Upgrade $($Entry.Version) -> $available; vorher pruefen.")
        }
        else {
            $Entry.Rubrik = 'sinnvoll automatisierbar'
            $Entry.Vorschlag = "Globales npm-Paket in ein npm-Update aufnehmen (npm install -g $($Entry.npmPaket)@latest)."
        }
    }
    elseif ($isWinget) {
        $Entry.UpdateWeg = 'winget'
        $caution = $null
        foreach ($rule in $script:CautionRules) {
            if ($normalized -match $rule.Pattern) {
                $caution = $rule
                break
            }
        }
        $pinActive = $script:WingetPins.ContainsKey($Entry.WingetId)
        if ($pinActive -or $majorValue -eq 'Ja' -or $null -ne $caution) {
            $Entry.Rubrik = 'nur mit Whitelist/Freigabe'
            $Entry.Vorschlag = "In winget-Whitelist mit Vorbehalt aufnehmen (winget upgrade --id $($Entry.WingetId) --exact --silent)."
            if ($pinActive) {
                $notes.Add("winget-Pin aktiv ($($script:WingetPins[$Entry.WingetId])); nur mit Freigabe.")
            }
            if ($majorValue -eq 'Ja') {
                $notes.Add("Major-Upgrade $($Entry.Version) -> $available; vorher pruefen und Programm beenden.")
            }
            if ($null -ne $caution) {
                $notes.Add($caution.Note)
            }
        }
        else {
            $Entry.Rubrik = 'sinnvoll automatisierbar'
            $Entry.Vorschlag = "In winget-Whitelist aufnehmen (winget upgrade --id $($Entry.WingetId) --exact --silent)."
        }
        $notes.Add('winget-Paket erkannt; Update still moeglich, vorher Programm beenden.')
        if (-not [string]::IsNullOrWhiteSpace($available) -and $majorValue -eq 'Nein') {
            $notes.Add("winget meldet Version $available.")
        }
    }
    else {
        $Entry.Rubrik = 'nur melden'
        $Entry.UpdateWeg = 'Manuell'
        $Entry.Vorschlag = 'Nur melden; manuell aktualisieren.'
        $notes.Add('Weder winget- noch npm- noch Chocolatey-Paket eindeutig erkannt.')
    }

    $Entry.Hinweis = (@($notes | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique) -join ' ')
}

function Format-InventoryField {
    param([AllowEmptyString()][string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $script:Dash
    }
    return $Value
}

# ---------------------------------------------------------------------------
# Quellen einlesen
# ---------------------------------------------------------------------------
Write-InventoryProgress ("Start am {0} (Erhoehung: {1})." -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $(if ($isElevated) { 'ja' } else { 'nein' }))

$sourceStatuses = New-Object System.Collections.Generic.List[object]

Write-InventoryProgress 'Lese Registry-Uninstall-Eintraege...'
$registryInventory = Get-RegistryInventory
$sourceStatuses.Add([pscustomobject]@{ Name = 'Registry (Uninstall)'; Status = $registryInventory.Status; Count = $registryInventory.Programs.Count; Note = $registryInventory.Note })

Write-InventoryProgress 'Lese Appx-/MSIX-Pakete...'
$appxInventory = Get-AppxInventory -Elevated $isElevated
$sourceStatuses.Add([pscustomobject]@{ Name = 'Appx/MSIX'; Status = $appxInventory.Status; Count = $appxInventory.Packages.Count; Note = $appxInventory.Note })

Write-InventoryProgress 'Lese Chocolatey...'
$chocoInventory = Get-ChocoInventory
$script:ChocoPackages = @($chocoInventory.Packages)
$script:ChocoOutdated = $chocoInventory.Outdated
$sourceStatuses.Add([pscustomobject]@{ Name = 'Chocolatey'; Status = $chocoInventory.Status; Count = $script:ChocoPackages.Count; Note = $chocoInventory.Note })

Write-InventoryProgress 'Lese winget (Liste, Updates, Pins)...'
$wingetInventory = Get-WingetInventory
$script:WingetRows = @($wingetInventory.Rows)
$script:WingetPins = $wingetInventory.Pins
$sourceStatuses.Add([pscustomobject]@{ Name = 'winget'; Status = $wingetInventory.Status; Count = $script:WingetRows.Count; Note = $wingetInventory.Note })

Write-InventoryProgress 'Lese npm (global)...'
$npmInventory = Get-NpmInventory
$script:NpmPackages = @($npmInventory.Packages)
$sourceStatuses.Add([pscustomobject]@{ Name = 'npm (global)'; Status = $npmInventory.Status; Count = $script:NpmPackages.Count; Note = $npmInventory.Note })

Write-InventoryProgress 'Lese Store-CLI (Store-fremde Anwendungen)...'
$storeInventory = Get-StoreExternalInventory
$script:StoreExternalNames = @($storeInventory.Names)
$sourceStatuses.Add([pscustomobject]@{ Name = 'Store-CLI'; Status = $storeInventory.Status; Count = $script:StoreExternalNames.Count; Note = $storeInventory.Note })

# ---------------------------------------------------------------------------
# Eintraege aufbauen
# ---------------------------------------------------------------------------
Write-InventoryProgress 'Baue Inventar...'
$allEntries = New-Object System.Collections.Generic.List[object]

$steamGameNames = @(
    $script:WingetRows |
        Where-Object { $_.Id -match '\\Steam App \d+$' -and -not [string]::IsNullOrWhiteSpace($_.Name) } |
        ForEach-Object { ConvertTo-NormalizedName $_.Name } |
        Select-Object -Unique
)

$usedChoco = New-Object 'System.Collections.Generic.HashSet[string]'
$usedChocoGroups = New-Object 'System.Collections.Generic.HashSet[string]'

foreach ($program in @($registryInventory.Programs)) {
    $installLocation = [string]$program.InstallLocation
    if (-not [string]::IsNullOrWhiteSpace($installLocation)) {
        $installLocation = $installLocation.Trim().Trim('"').TrimEnd('\')
    }
    if ([string]::IsNullOrWhiteSpace($installLocation)) {
        $installLocation = Get-InstallLocationFromCommand $program.DisplayIcon
    }
    if ([string]::IsNullOrWhiteSpace($installLocation)) {
        $installLocation = Get-InstallLocationFromCommand $program.UninstallString
    }

    $chocoPackage = Find-ChocoPackage -Name $program.Name
    $chocoId = ''
    if ($null -ne $chocoPackage) {
        $chocoId = [string]$chocoPackage.Id
        [void]$usedChoco.Add($chocoId)
        [void]$usedChocoGroups.Add((Get-ChocoAliasKey -Id $chocoId))
    }

    $wingetRow = Find-WingetPackage -Name $program.Name
    $wingetId = ''
    $wingetSource = ''
    $wingetAvailable = ''
    if ($null -ne $wingetRow) {
        $wingetId = [string]$wingetRow.Id
        $wingetSource = [string]$wingetRow.Source
        $wingetAvailable = [string]$wingetRow.Available
    }

    $category = Get-ProgramCategory -Name $program.Name -InstallLocation $installLocation -Store $false -ChocoOnly $false -SteamGameNames $steamGameNames
    $chocoAvailable = ''
    if (-not [string]::IsNullOrWhiteSpace($chocoId) -and $script:ChocoOutdated.ContainsKey($chocoId)) {
        $chocoAvailable = [string]$script:ChocoOutdated[$chocoId].Available
    }

    $allEntries.Add((ConvertTo-InventoryEntry -Name $program.Name -Version $program.Version -Publisher $program.Publisher -Source $program.Source -Category $category -InstallLocation $installLocation -Chocolatey $chocoId -WingetId $wingetId -WingetSource $wingetSource -WingetAvailable $wingetAvailable -ChocoAvailable $chocoAvailable))
}

foreach ($package in @($appxInventory.Packages)) {
    $isStoreSigned = $package.SignatureKind -eq 'Store'
    $isShellExtension = $package.Name -match 'ShellExtension|^NotepadPlusPlus$'
    $isWslPlatform = $package.Name -eq 'MicrosoftCorporationII.WindowsSubsystemForLinux'
    $isManufacturer = -not $isStoreSigned -and -not $isShellExtension -and -not $isWslPlatform

    $wingetRow = @($script:WingetRows | Where-Object { $_.Id -eq ('MSIX\' + $package.PackageFullName) } | Select-Object -First 1)
    $wingetId = ''
    $wingetAvailable = ''
    if ($wingetRow.Count -gt 0) {
        $wingetId = [string]$wingetRow[0].Id
        $wingetAvailable = [string]$wingetRow[0].Available
    }
    $displayName = $package.Name
    if ($wingetRow.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace($wingetRow[0].Name)) {
        $displayName = [string]$wingetRow[0].Name
    }
    $category = if ($isStoreSigned) { 'Store-App' } elseif ($isShellExtension) { 'MSIX-Erweiterung' } elseif ($isWslPlatform) { 'MSIX-Plattform' } else { 'MSIX (Hersteller)' }
    $source = if ($isStoreSigned) { 'MSIX (Store)' } else { 'MSIX (Hersteller)' }
    $wingetSource = if ($isStoreSigned) { 'msstore' } else { '' }

    $allEntries.Add((ConvertTo-InventoryEntry -Name $displayName -Version $package.Version -Publisher $package.Publisher -Source $source -Category $category -InstallLocation $package.InstallLocation -WingetId $wingetId -WingetSource $wingetSource -WingetAvailable $wingetAvailable -AppxStoreSigned $isStoreSigned -AppxShellExtension $isShellExtension -AppxWslPlatform $isWslPlatform -AppxManufacturer $isManufacturer -AppxName $package.Name))
}

# Chocolatey-Pakete ohne Registry-Eintrag
foreach ($package in $script:ChocoPackages) {
    if ($usedChoco.Contains($package.Id)) {
        continue
    }
    if ($package.Id -match '^(chocolatey|chocolatey-.*|KB\d+)') {
        continue
    }
    $aliasKey = Get-ChocoAliasKey -Id $package.Id
    if ($usedChocoGroups.Contains($aliasKey)) {
        continue
    }
    if ($script:ChocoAliasPrimary.ContainsKey($package.Id) -and $script:ChocoAliasPrimary[$package.Id] -ne $package.Id) {
        continue
    }
    [void]$usedChocoGroups.Add($aliasKey)

    $displayName = if ([string]::IsNullOrWhiteSpace($package.Title)) { $package.Id } else { $package.Title }
    $installLocation = Join-Path 'C:\ProgramData\chocolatey\lib' $package.Id
    $chocoAvailable = ''
    if ($script:ChocoOutdated.ContainsKey($package.Id)) {
        $chocoAvailable = [string]$script:ChocoOutdated[$package.Id].Available
    }
    $allEntries.Add((ConvertTo-InventoryEntry -Name $displayName -Version $package.Version -Publisher 'Chocolatey' -Source 'Chocolatey' -Category 'CLI-Tool (Chocolatey)' -InstallLocation $installLocation -Chocolatey $package.Id -ChocoAvailable $chocoAvailable))
}

# npm-Pakete (global)
foreach ($package in $script:NpmPackages) {
    $allEntries.Add((ConvertTo-InventoryEntry -Name $package.Name -Version $package.Version -Publisher 'npm' -Source 'npm (global)' -Category 'CLI-Tool (npm)' -InstallLocation $package.Location -NpmPackage $package.Name -NpmLatest $package.Latest))
}

# Store-fremde Anwendungen: vorhandene Eintraege markieren, sonst ergaenzen
foreach ($externalName in $script:StoreExternalNames) {
    $externalNormalized = ConvertTo-NormalizedName $externalName
    $externalMatches = @($allEntries | Where-Object { (ConvertTo-NormalizedName $_.Name) -eq $externalNormalized })
    if ($externalMatches.Count -gt 0) {
        foreach ($entry in $externalMatches) {
            $entry._StoreExternal = $true
        }
    }
    else {
        $allEntries.Add((ConvertTo-InventoryEntry -Name $externalName -Source 'Store-CLI' -Category 'Programm' -StoreExternal $true -Hint 'Store-CLI meldet Update fuer Store-fremde Anwendung.'))
    }
}

# Portable Verzeichnisse
Write-InventoryProgress 'Scanne portable Verzeichnisse...'
$portableEntries = @(Get-PortableProgramInventory -RegistryPathReferences $registryInventory.PathReferences)
foreach ($entry in $portableEntries) {
    $allEntries.Add($entry)
}
$sourceStatuses.Add([pscustomobject]@{ Name = 'Portabel'; Status = 'ok'; Count = $portableEntries.Count; Note = 'Verzeichnisse: C:\SDRSharp, C:\tools, C:\Program Files\Zubehoer, C:\Program Files (x86)\Zubehoer, D:\SteamLibrary, D:\Virtual Machines\Emulation, E:\U3_Programme.' })

# ---------------------------------------------------------------------------
# Bewertung und Export
# ---------------------------------------------------------------------------
Write-InventoryProgress 'Bewerte Eintraege...'
foreach ($entry in $allEntries) {
    $entry.Laufwerk = Get-DriveLabel -Path ([string]$entry.Installationsort)
    Get-InventoryAssessment -Entry $entry
    $entry.Version = Format-InventoryField -Value ([string]$entry.Version)
    $entry.Hersteller = Format-InventoryField -Value ([string]$entry.Hersteller)
    $entry.Installationsort = Format-InventoryField -Value ([string]$entry.Installationsort)
    $entry.Chocolatey = Format-InventoryField -Value ([string]$entry.Chocolatey)
    $entry.WingetId = Format-InventoryField -Value ([string]$entry.WingetId)
    $entry.WingetQuelle = Format-InventoryField -Value ([string]$entry.WingetQuelle)
    $entry.WingetVerfuegbar = Format-InventoryField -Value ([string]$entry.WingetVerfuegbar)
    $entry.npmPaket = Format-InventoryField -Value ([string]$entry.npmPaket)
    $entry.PinStatus = Format-InventoryField -Value ([string]$entry.PinStatus)
    $entry.AbgedecktDurch = Format-InventoryField -Value ([string]$entry.AbgedecktDurch)
    $entry.Hinweis = Format-InventoryField -Value ([string]$entry.Hinweis)
}

$columns = @(
    'Name', 'Version', 'Hersteller', 'Quelle', 'Kategorie', 'Installationsort', 'Laufwerk',
    'Chocolatey', 'WingetId', 'WingetQuelle', 'WingetVerfuegbar', 'npmPaket', 'UpdateWeg',
    'VerfuegbareVersion', 'MajorUpgrade', 'PinStatus', 'Rubrik', 'AbgedecktDurch',
    'Vorschlag', 'Hinweis', 'Entscheidung'
)

$rubricOrder = @{
    'sinnvoll automatisierbar' = 0
    'nur mit Whitelist/Freigabe' = 1
    'nur melden' = 2
    'nicht ins Skript' = 3
    'bereits abgedeckt' = 4
}

$sortProperties = @(
    @{ Expression = { $rubricOrder[[string]$_.Rubrik] } },
    @{ Expression = { [string]$_.Kategorie } },
    @{ Expression = { [string]$_.Name } }
)
$sortedEntries = @($allEntries | Sort-Object -Property $sortProperties)

$csvConvertParameters = @{}
if ($PSVersionTable.PSVersion.Major -lt 6) {
    $csvConvertParameters['NoTypeInformation'] = $true
}
$csvLines = @($sortedEntries | Select-Object -Property $columns | ConvertTo-Csv @csvConvertParameters)
[IO.File]::WriteAllLines($csvPath, [string[]]$csvLines, (New-Object System.Text.UTF8Encoding($true)))

$meta = [ordered]@{
    DateStamp = $DateStamp
    Timestamp = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    Computer = $env:COMPUTERNAME
    User = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    PowerShell = ($PSVersionTable.PSVersion.ToString())
    Engine = [string]$PSVersionTable.PSEdition
    Elevated = $isElevated
    ElevationNote = $elevationNote
    ModuleVersion = $script:Context.ModuleVersion
    ModuleLoaded = $script:Context.ModuleLoaded
    ContextNote = $script:Context.Note
    TotalEntries = $sortedEntries.Count
    Sources = @($sourceStatuses | ForEach-Object {
            [ordered]@{ Name = $_.Name; Status = $_.Status; Count = $_.Count; Note = $_.Note }
        })
    Rubrics = [ordered]@{}
}
$rubricCounts = @{}
foreach ($entry in $sortedEntries) {
    $rubric = [string]$entry.Rubrik
    if ($rubricCounts.ContainsKey($rubric)) { $rubricCounts[$rubric]++ } else { $rubricCounts[$rubric] = 1 }
}
foreach ($rubric in @('sinnvoll automatisierbar', 'nur mit Whitelist/Freigabe', 'nur melden', 'nicht ins Skript', 'bereits abgedeckt')) {
    $meta.Rubrics[$rubric] = if ($rubricCounts.ContainsKey($rubric)) { $rubricCounts[$rubric] } else { 0 }
}

$metaJson = $meta | ConvertTo-Json -Depth 6
[IO.File]::WriteAllText($metaPath, $metaJson, (New-Object System.Text.UTF8Encoding($true)))

Write-InventoryProgress ("Fertig: {0} Eintraege, CSV {1}, Metadaten {2}" -f $sortedEntries.Count, $csvPath, $metaPath)
Write-Output $csvPath

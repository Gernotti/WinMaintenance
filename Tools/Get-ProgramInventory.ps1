#Requires -Version 5.1
<#
.SYNOPSIS
    Erstellt ein Inventar der installierten Programme mit Update-Wegen.

.DESCRIPTION
    Liest die Deinstallationseintraege aus der Registry (HKLM x64/x86, HKCU),
    die Store-/MSIX-Pakete des aktuellen Benutzers, die Chocolatey-Pakete und
    die Sicht von winget. Daraus entsteht eine CSV mit Installationsort,
    erkanntem Paket (Chocolatey/winget/Store) und einem Vorschlag fuer eine
    automatisierte Aktualisierung, die die bestehende Installation nicht
    bricht.

    Die Zuordnung von Registry-Eintraegen zu Chocolatey- und winget-Paketen
    ist heuristisch (Namensvergleich); bekannte Faelle sind fest hinterlegt.
    Die Spalte 'Hinweis' nennt die Grundlage.

    Das Skript veraendert nichts. Es liest nur Registry, Appx-Pakete und die
    Ausgaben von 'choco list' und 'winget list'.

.PARAMETER OutputDirectory
    Zielordner fuer die CSV. Ohne Angabe 'Reports' im Projektordner.

.PARAMETER DateStamp
    Datumsteil des Dateinamens (Standard: heutiges Datum).

.EXAMPLE
    .\Tools\Get-ProgramInventory.ps1

.EXAMPLE
    .\Tools\Get-ProgramInventory.ps1 -OutputDirectory C:\Temp -DateStamp 2026-11-17

.OUTPUTS
    Pfad der erzeugten CSV.
#>
[CmdletBinding()]
param(
    [string]$OutputDirectory,

    [string]$DateStamp
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path (Split-Path -Parent $PSScriptRoot) 'Reports'
}
if ([string]::IsNullOrWhiteSpace($DateStamp)) {
    $DateStamp = Get-Date -Format 'yyyy-MM-dd'
}

function ConvertTo-NormalizedName {
    param([string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) {
        return ''
    }

    $text = $Name.ToLowerInvariant()
    $text = $text -replace '\(x64\)|\(x86\)|64-bit|32-bit|64 bit|32 bit', ' '
    $text = $text -replace '™|®|©', ' '
    $text = $text -replace '[^a-z0-9]+', ' '
    return ($text.Trim() -replace '\s+', ' ')
}

function Get-NameToken {
    param([string]$Name)

    return @((ConvertTo-NormalizedName $Name) -split ' ' |
            Where-Object { $_.Length -ge 4 } |
            Select-Object -Unique)
}

function Get-InstallLocationFromCommand {
    param([string]$Command)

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

function Get-ProgramCategory {
    param(
        [string]$Name,
        [string]$InstallLocation,
        [bool]$Store,
        [bool]$ChocoOnly,
        [string[]]$SteamGameName = @()
    )

    if ($Store) {
        return 'Store-App'
    }
    if ($ChocoOnly) {
        return 'CLI-Tool (Chocolatey)'
    }
    $normalized = ConvertTo-NormalizedName $Name
    $steamMatch = $false
    foreach ($steamName in $SteamGameName) {
        if ([string]::IsNullOrWhiteSpace($steamName)) { continue }
        if ($normalized -eq $steamName -or $normalized.StartsWith($steamName) -or $steamName.StartsWith($normalized)) {
            $steamMatch = $true
            break
        }
    }
    if ($InstallLocation -match '\\steamapps\\common\\' -or $Name -match '^Steam App ' -or $steamMatch) {
        return 'Spiel (Steam)'
    }
    if ($Name -match '^(Microsoft Visual C\+\+|Microsoft \.NET|Microsoft ASP\.NET|Microsoft Windows Desktop Runtime|Microsoft Windows Application Compatibility|Microsoft Server Speech|Microsoft Web Deploy|Microsoft GameInput|OpenAL|NVIDIA PhysX|oneAPI|Microsoft-System-CLR|vs_CoreEditorFonts|Windows-Treiberpaket)') {
        return 'Laufzeit'
    }
    if ($Name -match 'Treiber|Driver|DriverPackage|Audio Driver|Ethernet Controller|Wireless LAN|Chipset|Serial IO|HID Event|Management Engine|CUDA Toolkit|NVIDIA Grafiktreiber|Realtek|NaturalPoint USB|libusb|Npcap|PawnIO') {
        return 'Treiber'
    }
    return 'Programm'
}

function Get-UpdateRecommendation {
    param(
        [string]$Name,
        [string]$Version,
        [string]$ChocoId,
        [string]$WingetId,
        [string]$WingetSource,
        [string]$WingetAvailable,
        [bool]$Store,
        [string]$Category
    )

    $result = [ordered]@{
        UpdateWeg = ''
        Vorschlag = ''
        SkriptErweiterung = ''
        Hinweis = ''
    }

    if ($Category -eq 'Spiel (Steam)') {
        $result.UpdateWeg = 'Steam'
        $result.Vorschlag = 'Steam-Client (Schritt 11)'
        $result.SkriptErweiterung = 'Bereits abgedeckt'
        $result.Hinweis = 'Steam aktualisiert alle Spiele der Bibliotheken.'
        return [pscustomobject]$result
    }

    if ($Store) {
        $result.UpdateWeg = 'Microsoft Store'
        $result.Vorschlag = 'Store-Updates (Schritt 20)'
        $result.SkriptErweiterung = 'Bereits abgedeckt'
        $result.Hinweis = 'MSIX-/Store-Paket; Update ueber den Store.'
        return [pscustomobject]$result
    }

    if (-not [string]::IsNullOrWhiteSpace($ChocoId)) {
        $result.UpdateWeg = 'Chocolatey'
        $result.Vorschlag = "choco upgrade $ChocoId -y"
        $result.SkriptErweiterung = 'Bereits abgedeckt'
        $result.Hinweis = "Chocolatey-Paket '$ChocoId'; Schritt 6 aktualisiert alle Pakete."
        return [pscustomobject]$result
    }

    $coveredRules = @(
        @{ Pattern = '^artcraft|^cadcraft|^craft anything|^effectcraft|^figcraft|^filmcraft|^pdfcraft|^solidcraft|^soundcraft'; Step = 'Schritt 10 (ArtCraft-Apps)' },
        @{ Pattern = '^steam$|^steamvr'; Step = 'Schritt 11 (Spiele/Steam)' },
        @{ Pattern = '^ubisoft connect|^epic games launcher|^epic online services|^rai pal'; Step = 'Schritt 11 (Spiele)' },
        @{ Pattern = '^oracle virtualbox'; Step = 'Schritt 12 (VirtualBox)' },
        @{ Pattern = '^miktex'; Step = 'Schritt 8 (MiKTeX)' },
        @{ Pattern = '^java 8'; Step = 'Schritt 9 (Java)' },
        @{ Pattern = '^bleachbit|^opencode|^jdownloader|^llmfit'; Step = 'Schritt 13 (CLI-Tools)' },
        @{ Pattern = '^anaconda'; Step = 'Schritt 14 (Conda)' },
        @{ Pattern = '^spybot'; Step = 'Schritt 19 (Spybot)' }
    )

    $normalized = ConvertTo-NormalizedName $Name
    foreach ($rule in $coveredRules) {
        if ($normalized -match $rule.Pattern) {
            $result.UpdateWeg = 'Bereits im Skript'
            $result.Vorschlag = $rule.Step
            $result.SkriptErweiterung = 'Bereits abgedeckt'
            $result.Hinweis = "Wird von $($rule.Step) aktualisiert."
            return [pscustomobject]$result
        }
    }

    $selfUpdateRules = @(
        @{ Pattern = 'adobe acrobat'; Note = 'Adobe-Updater (Continuous Track).' },
        @{ Pattern = 'ccleaner'; Note = 'CCleaner Updater.' },
        @{ Pattern = 'discord'; Note = 'Discord aktualisiert sich beim Start.' },
        @{ Pattern = 'microsoft edge'; Note = 'Edge Update-Dienst.' },
        @{ Pattern = 'visual studio code'; Note = 'VS Code aktualisiert sich selbst (User-Setup).' },
        @{ Pattern = '^notepad'; Note = 'WinGUp-Updater im Programm.' },
        @{ Pattern = 'vlc media player'; Note = 'VLC prueft selbst auf Updates.' },
        @{ Pattern = 'nextcloud'; Note = 'Nextcloud-Client hat einen eigenen Updater.' },
        @{ Pattern = 'dropbox'; Note = 'Dropbox-Client aktualisiert sich selbst.' },
        @{ Pattern = 'zotero'; Note = 'Zotero-Updater.' },
        @{ Pattern = 'rewasd'; Note = 'reWASD-Updater.' },
        @{ Pattern = 'meta horizon'; Note = 'Meta-Quest-Link-Updater.' },
        @{ Pattern = 'virtual desktop'; Note = 'Virtual-Desktop-Updater/Steam.' },
        @{ Pattern = 'logitech|logi (options|plugin|download|g hub|gaming)'; Note = 'Logitech-Updater (G HUB/Options+).' },
        @{ Pattern = 'gigabyte|^gbt'; Note = 'GIGABYTE Control Center/GBT-Updater.' },
        @{ Pattern = 'intel.*(driver|graphics|computing improvement)'; Note = 'Intel DSA bzw. Intel Graphics Software.' },
        @{ Pattern = 'nvidia (grafikk|display|physx|frameview|nsight)'; Note = 'NVIDIA-Treiber/-Tools; Treiber aktuell ueber choco/nvidia-display-driver.' },
        @{ Pattern = 'docker desktop'; Note = 'Docker Desktop aktualisiert sich selbst.' },
        @{ Pattern = 'obsidian'; Note = 'Obsidian aktualisiert sich selbst.' },
        @{ Pattern = 'microsoft visual studio(?! code)'; Note = 'Visual Studio Installer verwaltet Updates.' },
        @{ Pattern = 'microsoft visual studio installer'; Note = 'Visual Studio Installer aktualisiert sich selbst.' },
        @{ Pattern = 'epson software updater|epson'; Note = 'Epson-Updater.' },
        @{ Pattern = 'steuer'; Note = 'Steuerprogramm; Hersteller-/Online-Updater, lizenzgebunden.' },
        @{ Pattern = 'paragon'; Note = 'Paragon-Updater/Hersteller.' },
        @{ Pattern = 'synology'; Note = 'Synology-Tool; Update manuell/Hersteller.' },
        @{ Pattern = 'trackir|naturalpoint'; Note = 'NaturalPoint-Treiber; manuell.' },
        @{ Pattern = 'purevpn'; Note = 'PureVPN-Updater.' },
        @{ Pattern = 'freeyourmusic'; Note = 'FreeYourMusic (Electron) prueft selbst.' },
        @{ Pattern = 'sidequest'; Note = 'SideQuest-Updater.' },
        @{ Pattern = 'ausweisapp'; Note = 'AusweisApp prueft selbst; winget-Paket vorhanden.' },
        @{ Pattern = 'librewolf'; Note = 'LibreWolf hat einen eigenen Updater.' },
        @{ Pattern = '^gnu privacy guard|^gpg4win'; Note = 'GnuPG ist Teil des Gpg4win-Bundles; Bundle aktualisieren, nicht die Komponente einzeln.' }
    )

    $normalized = ConvertTo-NormalizedName $Name
    foreach ($rule in $selfUpdateRules) {
        if ($normalized -match $rule.Pattern) {
            $result.UpdateWeg = 'Selbstupdate/Hersteller'
            $result.Vorschlag = 'Kein Eingriff noetig'
            $result.SkriptErweiterung = 'Nein'
            $result.Hinweis = $rule.Note
            return [pscustomobject]$result
        }
    }

    if ($Category -eq 'Laufzeit' -or $Category -eq 'Treiber') {
        $result.UpdateWeg = 'Manuell/Hersteller'
        $result.Vorschlag = 'Kein automatisierter Vorschlag'
        $result.SkriptErweiterung = 'Nein'
        $result.Hinweis = 'Laufzeit/Treiber; Updates ueber Hersteller, Windows Update oder Chocolatey.'
        return [pscustomobject]$result
    }

    if (-not [string]::IsNullOrWhiteSpace($WingetId) -and $WingetSource -eq 'winget') {
        $result.UpdateWeg = 'winget'
        $result.Vorschlag = "winget upgrade --id $WingetId -e --accept-package-agreements --accept-source-agreements"
        $result.SkriptErweiterung = 'Ja'
        $result.Hinweis = 'winget-Paket erkannt; Update still moeglich, vorher Programm beenden.'

        $wingetCaution = @(
            @{ Pattern = '^libreoffice'; Note = 'Feature-Upgrade; Help Pack mit aktualisieren.' },
            @{ Pattern = '^wireshark'; Note = 'Npcap-Abhaengigkeit beachten.' },
            @{ Pattern = '^remove empty directories'; Note = 'winget-Paket ist als Beta gekennzeichnet (RED.Beta).' }
        )
        $caution = $wingetCaution | Where-Object { $normalized -match $_.Pattern } | Select-Object -First 1
        if ($null -ne $caution) {
            $result.SkriptErweiterung = 'Vielleicht'
            $result.Hinweis = $caution.Note
        }

        if (-not [string]::IsNullOrWhiteSpace($WingetAvailable)) {
            $currentVersion = $Version -replace '^[vV]', ''
            $currentMatch = [regex]::Match($currentVersion, '^(\d+)')
            $availableMatch = [regex]::Match($WingetAvailable, '^(\d+)')
            if ($currentMatch.Success -and $availableMatch.Success -and $currentMatch.Groups[1].Value -ne $availableMatch.Groups[1].Value) {
                $result.SkriptErweiterung = 'Vielleicht'
                $result.Hinweis = "Major-Upgrade $Version -> $WingetAvailable; vorher pruefen und Programm beenden."
            }
            elseif ($null -eq $caution) {
                $result.Hinweis = "winget meldet Version $WingetAvailable."
            }
        }
        return [pscustomobject]$result
    }

    if (-not [string]::IsNullOrWhiteSpace($WingetId) -and $WingetSource -eq 'msstore') {
        $result.UpdateWeg = 'Microsoft Store'
        $result.Vorschlag = 'Store-Updates (Schritt 20)'
        $result.SkriptErweiterung = 'Bereits abgedeckt'
        $result.Hinweis = 'winget-Quelle msstore.'
        return [pscustomobject]$result
    }

    $result.UpdateWeg = 'Manuell'
    $result.Vorschlag = 'Kein automatisiertes Update erkannt'
    $result.SkriptErweiterung = 'Nein'
    $result.Hinweis = 'Weder Chocolatey- noch winget-Paket eindeutig erkannt.'
    return [pscustomobject]$result
}

# ------------------------------------------------------------
# Registry-Inventar
# ------------------------------------------------------------
$registryPaths = @(
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'; Hive = 'HKLM'; Arch = 'x64' },
    @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'; Hive = 'HKLM'; Arch = 'x86' },
    @{ Path = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'; Hive = 'HKCU'; Arch = 'Benutzer' }
)

$registryPrograms = @(
    foreach ($registryPath in $registryPaths) {
        Get-ItemProperty -Path $registryPath.Path -ErrorAction SilentlyContinue |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_.DisplayName) } |
            ForEach-Object {
                [pscustomobject]@{
                    Name = [string]$_.DisplayName
                    Version = [string]$_.DisplayVersion
                    Publisher = [string]$_.Publisher
                    InstallLocation = [string]$_.InstallLocation
                    UninstallString = [string]$_.UninstallString
                    QuietUninstallString = [string]$_.QuietUninstallString
                    SystemComponent = $_.SystemComponent
                    ReleaseType = [string]$_.ReleaseType
                    ParentKeyName = [string]$_.ParentKeyName
                    Arch = $registryPath.Arch
                    Hive = $registryPath.Hive
                    DisplayIcon = [string]$_.DisplayIcon
                }
            }
    }
)

$programs = @(
    $registryPrograms | Where-Object {
        $_.SystemComponent -ne 1 -and
        [string]::IsNullOrWhiteSpace($_.ParentKeyName) -and
        $_.ReleaseType -notmatch 'Update|Hotfix' -and
        $_.Name -notmatch '^(KB\d+|Update for |Security Update for |Hotfix for )'
    }
)

# ------------------------------------------------------------
# Store-/MSIX-Pakete (nur benutzerrelevante, keine Frameworks/System-Apps)
# ------------------------------------------------------------
$appxPackages = @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object {
        -not $_.IsFramework -and
        $_.InstallLocation -and
        $_.InstallLocation -like '*\WindowsApps\*' -and
        $_.SignatureKind -in @('Store', 'Developer')
    })

# ------------------------------------------------------------
# Chocolatey
# ------------------------------------------------------------
$chocoPackages = @(
    & choco list --local-only --limit-output 2>$null | ForEach-Object {
        $parts = $_ -split '\|', 2
        if ($parts.Count -eq 2) {
            [pscustomobject]@{ Id = $parts[0]; Version = $parts[1]; Title = '' }
        }
    }
)
foreach ($package in $chocoPackages) {
    $nuspec = Get-ChildItem -LiteralPath (Join-Path 'C:\ProgramData\chocolatey\lib' $package.Id) -Filter '*.nuspec' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $nuspec) {
        $text = Get-Content -LiteralPath $nuspec.FullName -Raw -ErrorAction SilentlyContinue
        $package.Title = [regex]::Match($text, '<title>([^<]+)</title>').Groups[1].Value
        if ([string]::IsNullOrWhiteSpace($package.Title)) {
            $package.Title = [regex]::Match($text, '<id>([^<]+)</id>').Groups[1].Value
        }
    }
}

$chocoOverrides = @(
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
    @{ Pattern = '^nvidia grafikk'; Id = 'nvidia-display-driver' },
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

$chocoAliasGroups = @(
    @('autohotkey', 'autohotkey.install', 'autohotkey.portable'),
    @('git', 'git.install'),
    @('nodejs', 'nodejs.install'),
    @('python', 'python3', 'python315'),
    @('octave', 'octave.install'),
    @('crystaldiskinfo', 'crystaldiskinfo.portable'),
    @('imagemagick', 'imagemagick.app')
)
$chocoAliasPrimary = @{}
foreach ($aliasGroup in $chocoAliasGroups) {
    foreach ($aliasId in $aliasGroup) {
        $chocoAliasPrimary[$aliasId] = $aliasGroup[0]
    }
}
function Get-ChocoAliasKey {
    param([string]$Id)
    if ($chocoAliasPrimary.ContainsKey($Id)) {
        return $chocoAliasPrimary[$Id]
    }
    return $Id
}

function Find-ChocoPackage {
    param([string]$Name)

    $normalized = ConvertTo-NormalizedName $Name
    foreach ($override in $chocoOverrides) {
        if ($normalized -match $override.Pattern) {
            $match = $chocoPackages | Where-Object { $_.Id -eq $override.Id } | Select-Object -First 1
            if ($null -ne $match) {
                return $match
            }
        }
    }

    $nameTokens = @(Get-NameToken $Name)
    $best = $null
    $bestScore = 0
    foreach ($package in $chocoPackages) {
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
            elseif ($normalized.StartsWith($candidateNormalized) -or $candidateNormalized.StartsWith($normalized)) {
                $score = 7
            }
            else {
                $candidateTokens = @(Get-NameToken $candidate)
                $shared = @($nameTokens | Where-Object { $candidateTokens -contains $_ })
                if ($shared.Count -gt 0) {
                    $score = $shared.Count + 1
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

    if ($bestScore -ge 3) {
        return $best
    }
    return $null
}

# ------------------------------------------------------------
# winget-Sicht
# ------------------------------------------------------------
$wingetRows = @()
$previousEncoding = [Console]::OutputEncoding
try {
    [Console]::OutputEncoding = [Text.Encoding]::UTF8
    $wingetLines = @(& winget list --accept-source-agreements 2>$null)
}
finally {
    [Console]::OutputEncoding = $previousEncoding
}

$headerLine = $wingetLines | Where-Object { $_ -match '^\s*Name\s+.*\bID\b' } | Select-Object -First 1
if ($null -ne $headerLine) {
    $idPosition = $headerLine.IndexOf('ID')
    $versionPosition = $headerLine.IndexOf('Version')
    $availablePosition = $headerLine.IndexOf('Verf')
    if ($availablePosition -lt 0) { $availablePosition = $headerLine.IndexOf('Available') }
    $sourcePosition = $headerLine.IndexOf('Quelle')
    if ($sourcePosition -lt 0) { $sourcePosition = $headerLine.IndexOf('Source') }

    foreach ($line in $wingetLines) {
        if ($line -match '^\s*$' -or $line -match '^-{5,}' -or $line -match '^\s*Name\s+') {
            continue
        }
        if ($line.Length -le $idPosition) {
            continue
        }

        $name = $line.Substring(0, $idPosition).Trim()
        $idEnd = [Math]::Min($versionPosition, $line.Length)
        $id = $line.Substring($idPosition, $idEnd - $idPosition).Trim()
        $versionEnd = [Math]::Min($availablePosition, $line.Length)
        $version = if ($versionEnd -gt $versionPosition) { $line.Substring($versionPosition, $versionEnd - $versionPosition).Trim() } else { '' }
        $available = ''
        if ($availablePosition -gt 0 -and $availablePosition -lt $line.Length) {
            $availableEnd = [Math]::Min($sourcePosition, $line.Length)
            if ($availableEnd -gt $availablePosition) {
                $available = $line.Substring($availablePosition, $availableEnd - $availablePosition).Trim()
            }
        }
        $source = ''
        if ($sourcePosition -gt 0 -and $sourcePosition -lt $line.Length) {
            $source = $line.Substring($sourcePosition).Trim()
        }

        $wingetRows += [pscustomobject]@{
            Name = $name -replace [char]0x2026, ''
            Id = $id
            Version = $version
            Available = $available
            Source = $source
        }
    }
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
    foreach ($row in $wingetRows) {
        if ([string]::IsNullOrWhiteSpace($row.Id) -or $row.Id -match '^(ARP|MSIX)\\') {
            continue
        }
        $rowName = ConvertTo-NormalizedName $row.Name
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

        # Bei mehreren Eintraegen desselben Programms die 64-Bit-Variante
        # bevorzugen, wenn der Registry-Name 64-bit/x64 nennt (und umgekehrt).
        $rowHas64 = $row.Name -match '64-bit|\bx64\b'
        if ($prefer64 -eq $rowHas64) {
            $score++
        }

        $better = $score -gt $bestScore
        if (-not $better -and $score -eq $bestScore -and $null -ne $best) {
            # Gleicher Name: den Eintrag mit bekannter Zielversion vorziehen.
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
        return $best
    }
    return $null
}

# Steam-Spiele aus der winget-Sicht (auch ohne InstallLocation im Registry-Eintrag)
$steamGameNames = @(
    $wingetRows |
        Where-Object { $_.Id -match '\\Steam App \d+$' -and -not [string]::IsNullOrWhiteSpace($_.Name) } |
        ForEach-Object { ConvertTo-NormalizedName $_.Name } |
        Select-Object -Unique
)

# ------------------------------------------------------------
# Zusammenfuehren
# ------------------------------------------------------------
$inventory = New-Object System.Collections.Generic.List[object]
$usedChoco = New-Object System.Collections.Generic.HashSet[string]
$usedChocoGroups = New-Object System.Collections.Generic.HashSet[string]

foreach ($program in $programs) {
    $installLocation = $program.InstallLocation
    if (-not [string]::IsNullOrWhiteSpace($installLocation)) {
        $installLocation = $installLocation.Trim().Trim('"').TrimEnd('\')
    }
    if ([string]::IsNullOrWhiteSpace($installLocation)) {
        $installLocation = Get-InstallLocationFromCommand $program.DisplayIcon
    }
    if ([string]::IsNullOrWhiteSpace($installLocation)) {
        $installLocation = Get-InstallLocationFromCommand $program.UninstallString
    }

    $choco = Find-ChocoPackage -Name $program.Name
    $chocoId = ''
    if ($null -ne $choco) {
        $chocoId = $choco.Id
        [void]$usedChoco.Add($choco.Id)
        [void]$usedChocoGroups.Add((Get-ChocoAliasKey -Id $choco.Id))
    }

    $winget = Find-WingetPackage -Name $program.Name
    $wingetId = ''
    $wingetSource = ''
    $wingetAvailable = ''
    if ($null -ne $winget) {
        $wingetId = $winget.Id
        $wingetSource = $winget.Source
        $wingetAvailable = $winget.Available
    }

    $category = Get-ProgramCategory -Name $program.Name -InstallLocation $installLocation -Store $false -ChocoOnly $false -SteamGameName $steamGameNames
    $recommendation = Get-UpdateRecommendation -Name $program.Name -Version $program.Version -ChocoId $chocoId `
        -WingetId $wingetId -WingetSource $wingetSource -WingetAvailable $wingetAvailable -Store $false -Category $category

    $drive = '—'
    if (-not [string]::IsNullOrWhiteSpace($installLocation)) {
        try {
            $root = [IO.Path]::GetPathRoot($installLocation)
            if (-not [string]::IsNullOrWhiteSpace($root)) {
                $drive = $root.TrimEnd('\')
            }
        }
        catch {
            $drive = '—'
        }
    }

    $inventory.Add([pscustomobject][ordered]@{
            Name = $program.Name
            Version = $program.Version
            Hersteller = $program.Publisher
            Quelle = if ($program.Hive -eq 'HKCU') { 'Registry (Benutzer)' } else { "Registry ($($program.Arch))" }
            Kategorie = $category
            Installationsort = if ([string]::IsNullOrWhiteSpace($installLocation)) { '—' } else { $installLocation }
            Laufwerk = $drive
            Chocolatey = if ([string]::IsNullOrWhiteSpace($chocoId)) { '—' } else { $chocoId }
            WingetId = if ([string]::IsNullOrWhiteSpace($wingetId)) { '—' } else { $wingetId }
            WingetQuelle = if ([string]::IsNullOrWhiteSpace($wingetSource)) { '—' } else { $wingetSource }
            WingetVerfuegbar = if ([string]::IsNullOrWhiteSpace($wingetAvailable)) { '—' } else { $wingetAvailable }
            UpdateWeg = $recommendation.UpdateWeg
            Vorschlag = $recommendation.Vorschlag
            SkriptErweiterung = $recommendation.SkriptErweiterung
            Hinweis = $recommendation.Hinweis
        })
}

# Store-/MSIX-Pakete
foreach ($appx in $appxPackages) {
    $wingetRow = $wingetRows | Where-Object { $_.Id -eq ('MSIX\' + $appx.PackageFullName) } | Select-Object -First 1
    $displayName = if ($null -ne $wingetRow -and -not [string]::IsNullOrWhiteSpace($wingetRow.Name)) { $wingetRow.Name } else { $appx.Name }
    $isStoreSigned = $appx.SignatureKind -eq 'Store'
    $isShellExtension = $appx.Name -match 'ShellExtension|^NotepadPlusPlus$'

    if ($isStoreSigned) {
        $recommendation = Get-UpdateRecommendation -Name $displayName -Version $appx.Version.ToString() -ChocoId '' `
            -WingetId '' -WingetSource 'msstore' -WingetAvailable '' -Store $true -Category 'Store-App'
        $sourceText = 'MSIX (Store)'
        $categoryText = 'Store-App'
    }
    elseif ($isShellExtension) {
        $recommendation = [pscustomobject]@{
            UpdateWeg = 'Erweiterung'
            Vorschlag = 'Mit der Hauptanwendung aktualisieren'
            SkriptErweiterung = 'Nein'
            Hinweis = 'MSIX-Erweiterung (Shell/Integration); wird mit der Hauptanwendung gepflegt.'
        }
        $sourceText = 'MSIX (Hersteller)'
        $categoryText = 'MSIX-Erweiterung'
    }
    elseif ($appx.Name -eq 'MicrosoftCorporationII.WindowsSubsystemForLinux') {
        $recommendation = [pscustomobject]@{
            UpdateWeg = 'Windows/Store'
            Vorschlag = 'wsl --update (optional)'
            SkriptErweiterung = 'Vielleicht'
            Hinweis = 'WSL-Plattform; Update ueber Store/Windows Update oder wsl --update.'
        }
        $sourceText = 'MSIX (Hersteller)'
        $categoryText = 'MSIX-Plattform'
    }
    else {
        $recommendation = [pscustomobject]@{
            UpdateWeg = 'Selbstupdate/Hersteller'
            Vorschlag = 'Kein Eingriff noetig'
            SkriptErweiterung = 'Nein'
            Hinweis = 'MSIX aus Herstellerquelle (nicht Store); Update ueber den Hersteller.'
        }
        $sourceText = 'MSIX (Hersteller)'
        $categoryText = 'MSIX (Hersteller)'
    }

    $inventory.Add([pscustomobject][ordered]@{
            Name = $displayName
            Version = $appx.Version.ToString()
            Hersteller = $appx.Publisher
            Quelle = $sourceText
            Kategorie = $categoryText
            Installationsort = $appx.InstallLocation
            Laufwerk = 'C:'
            Chocolatey = '—'
            WingetId = if ($null -ne $wingetRow) { $wingetRow.Id } else { '—' }
            WingetQuelle = if ($isStoreSigned) { 'msstore' } else { '—' }
            WingetVerfuegbar = if ($null -ne $wingetRow -and -not [string]::IsNullOrWhiteSpace($wingetRow.Available)) { $wingetRow.Available } else { '—' }
            UpdateWeg = $recommendation.UpdateWeg
            Vorschlag = $recommendation.Vorschlag
            SkriptErweiterung = $recommendation.SkriptErweiterung
            Hinweis = $recommendation.Hinweis
        })
}

# Chocolatey-Pakete ohne Registry-Eintrag
foreach ($package in $chocoPackages) {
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
    if ($chocoAliasPrimary.ContainsKey($package.Id) -and $chocoAliasPrimary[$package.Id] -ne $package.Id) {
        continue
    }
    [void]$usedChocoGroups.Add($aliasKey)

    $displayName = if ([string]::IsNullOrWhiteSpace($package.Title)) { $package.Id } else { $package.Title }
    $installLocation = Join-Path 'C:\ProgramData\chocolatey\lib' $package.Id
    $recommendation = Get-UpdateRecommendation -Name $displayName -Version $package.Version -ChocoId $package.Id `
        -WingetId '' -WingetSource '' -WingetAvailable '' -Store $false -Category 'CLI-Tool (Chocolatey)'

    $inventory.Add([pscustomobject][ordered]@{
            Name = $displayName
            Version = $package.Version
            Hersteller = 'Chocolatey'
            Quelle = 'Chocolatey'
            Kategorie = 'CLI-Tool (Chocolatey)'
            Installationsort = $installLocation
            Laufwerk = 'C:'
            Chocolatey = $package.Id
            WingetId = '—'
            WingetQuelle = '—'
            WingetVerfuegbar = '—'
            UpdateWeg = $recommendation.UpdateWeg
            Vorschlag = $recommendation.Vorschlag
            SkriptErweiterung = $recommendation.SkriptErweiterung
            Hinweis = $recommendation.Hinweis
        })
}

# ------------------------------------------------------------
# Ausgabe
# ------------------------------------------------------------
if (-not (Test-Path -LiteralPath $OutputDirectory)) {
    New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
}
$outputPath = Join-Path $OutputDirectory ("Programm-Inventar-{0}.csv" -f $DateStamp)
$exportParameters = @{
    LiteralPath = $outputPath
    Encoding = 'UTF8'
}
if ($PSVersionTable.PSVersion.Major -lt 6) {
    # Windows PowerShell 5.1 schreibt sonst eine Typzeile in die CSV.
    $exportParameters['NoTypeInformation'] = $true
}
$inventory |
    Sort-Object @{ Expression = 'Kategorie'; Descending = $false }, Name |
    Export-Csv @exportParameters

$outputPath

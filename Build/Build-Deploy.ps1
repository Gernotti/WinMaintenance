#Requires -Version 5.1
<#
.SYNOPSIS
    Erzeugt das Deploy-Bundle fuer WinMaintenance.

.DESCRIPTION
    Packt den Modulordner und die TUI in eine ZIP, bettet sie als Base64 in
    Scripts/WinMaintenance.ps1 ein und schreibt Deploy/WinMaintenance.ps1.
    Beim Start extrahiert das Bundle Modul und TUI nach Deploy/.module.

    Erzeugt zusaetzlich Deploy/SHA256SUMS.txt und die ZIP
    Deploy/WinMaintenance-<version>.zip mit Bundle, README und Lizenzen.
    ZIPs aelterer Versionen werden dabei aus Deploy entfernt.

.PARAMETER Check
    Prueft nur, ob das vorhandene Bundle zum Quellstand passt (Drift-Check),
    ohne Dateien zu schreiben. Exit-Code 1 bei Abweichung.

.EXAMPLE
    Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
    .\Build\Build-Deploy.ps1

.EXAMPLE
    .\Build\Build-Deploy.ps1 -Check
#>
[CmdletBinding()]
param(
    [switch]$Check
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$moduleRoot = Join-Path $repoRoot 'WinMaintenance'
$tuiRoot = Join-Path $repoRoot 'TUI'
$scriptPath = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'
$manifestPath = Join-Path $moduleRoot 'WinMaintenance.psd1'
$deployRoot = Join-Path $repoRoot 'Deploy'
$deployScript = Join-Path $deployRoot 'WinMaintenance.ps1'
$deployReadme = Join-Path $deployRoot 'README.md'
$licenseMit = Join-Path $repoRoot 'LICENSE-MIT'
$licenseApache = Join-Path $repoRoot 'LICENSE-APACHE'
$deployLicenseMit = Join-Path $deployRoot 'LICENSE-MIT'
$deployLicenseApache = Join-Path $deployRoot 'LICENSE-APACHE'
$shaPath = Join-Path $deployRoot 'SHA256SUMS.txt'

function Initialize-DesktopModulePath {
    # Wird das Skript per Start-Process aus PowerShell 7 gestartet, erbt
    # Windows PowerShell 5.1 den PSModulePath von PowerShell 7 und findet
    # inkompatible Core-Module vor den eigenen Modulen (z. B. fehlt dann
    # Import-PowerShellDataFile). Auf die Vorgaben von Machine und Benutzer
    # zuruecksetzen.
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        $modulePaths = @(
            [Environment]::GetEnvironmentVariable('PSModulePath', 'Machine')
            [Environment]::GetEnvironmentVariable('PSModulePath', 'User')
            Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WindowsPowerShell\Modules'
        ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
        if ($modulePaths.Count -gt 0) {
            $env:PSModulePath = ($modulePaths -join ';')
        }
    }
}

Initialize-DesktopModulePath

$version = [string](Import-PowerShellDataFile -LiteralPath $manifestPath).ModuleVersion
# Anzeigeversion des Single-File-Builds; die ModuleVersion bleibt numerisch,
# weil sie als Extraktionsschluessel dient.
$versionLabel = $version + 'sf'

function Test-DeployExcludedPath {
    <#
    .SYNOPSIS
        Prueft, ob ein Pfad nicht ins Deploy-Bundle gehoert.
    .DESCRIPTION
        Die gemeinsame DPAPI-Secrets-Datei, ihr Staging-Ordner und
        Altbestaende unter .secrets werden weder gehasht noch eingebettet
        oder in die ZIP aufgenommen.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    $segments = @($Path -split '[\\/]' | Where-Object { -not [string]::IsNullOrEmpty($_) })
    foreach ($segment in $segments) {
        if ($segment -like 'WinMaintenance.secrets*' -or $segment -ieq '.secrets') {
            return $true
        }
    }
    return $false
}

function Get-DeploySourceHash {
    <#
    .SYNOPSIS
        Berechnet einen stabilen SHA256 ueber alle Quelldateien.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Paths
    )

    # Zeilenenden und BOM gehen nicht in den Hash ein: Git checkt die Quellen
    # per .gitattributes mit CRLF aus, lokal koennen sie mit LF liegen. Ohne
    # Normalisierung meldet der Drift-Check im Release-Workflow einen
    # Unterschied, obwohl der Inhalt gleich ist (Vorfall v0.36.8).
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        foreach ($path in ($Paths | Sort-Object)) {
            $text = [IO.File]::ReadAllText($path)
            $text = $text -replace "`r`n", "`n"
            $bytes = (New-Object Text.UTF8Encoding $false).GetBytes($text)
            $null = $sha.TransformBlock($bytes, 0, $bytes.Length, $null, 0)
        }
        $null = $sha.TransformFinalBlock([byte[]]@(), 0, 0)
        return ([BitConverter]::ToString($sha.Hash)).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
}

function Get-DeployPayloadHash {
    <#
    .SYNOPSIS
        Berechnet einen stabilen SHA256 ueber die Eintraege einer ZIP-Datei.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string]$ZipPath
    )

    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $sha = [Security.Cryptography.SHA256]::Create()
    $zip = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        $names = @($zip.Entries |
                Where-Object { -not $_.FullName.EndsWith('/') } |
                ForEach-Object { $_.FullName })
        [Array]::Sort($names, [StringComparer]::Ordinal)

        foreach ($name in $names) {
            $entry = $zip.GetEntry($name)
            $nameBytes = (New-Object Text.UTF8Encoding $false).GetBytes($name.Replace('\', '/'))
            $null = $sha.TransformBlock($nameBytes, 0, $nameBytes.Length, $null, 0)

            $stream = $entry.Open()
            try {
                $buffer = New-Object byte[] 81920
                while (($read = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                    $null = $sha.TransformBlock($buffer, 0, $read, $null, 0)
                }
            }
            finally {
                $stream.Dispose()
            }
        }

        $null = $sha.TransformFinalBlock([byte[]]@(), 0, 0)
        return ([BitConverter]::ToString($sha.Hash)).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $zip.Dispose()
        $sha.Dispose()
    }
}

function Get-DeployStreamHash {
    <#
    .SYNOPSIS
        Berechnet den SHA256 eines Streams als Kleinbuchstaben-Hex.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [IO.Stream]$Stream
    )
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($Stream))).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $sha.Dispose()
    }
}

function New-DeployBundleContent {
    <#
    .SYNOPSIS
        Erzeugt den Text des Deploy-Bundles.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Erzeugt nur einen String, keinen Systemzustand.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Base64,

        [Parameter(Mandatory = $true)]
        [string]$Version,

        [Parameter(Mandatory = $true)]
        [string]$VersionLabel,

        [Parameter(Mandatory = $true)]
        [string]$SourceHash,

        # SHA-256 ueber den eingebetteten Modul-/TUI-Payload. Der Drift-Check
        # entpackt das Bundle und vergleicht diesen Wert.
        [Parameter(Mandatory = $true)]
        [string]$PayloadHash,

        [Parameter(Mandatory = $true)]
        [string]$SourceText,

        # Param-Block des Skripts. Er muss im Bundle vor der Extraktion
        # stehen; innerhalb des try-Blocks waere 'param' nicht erlaubt.
        [Parameter(Mandatory = $true)]
        [string]$ParamBlock,

        # Kommentarbasierte Hilfe des Skripts. Sie muss im Bundle die erste
        # Anweisung sein, damit Get-Help und -Help sie finden.
        [Parameter(Mandatory = $true)]
        [string]$HelpBlock
    )

    $chunks = @()
    for ($i = 0; $i -lt $Base64.Length; $i += 120) {
        $chunks += $Base64.Substring($i, [Math]::Min(120, $Base64.Length - $i))
    }
    $base64Literal = $chunks -join "`r`n"

    # Bundle-Metadaten gehoeren in den Hilfe-Block (Hinweise). Stehen sie
    # zwischen '#>' und '#Requires', ordnet Get-Help sie den Beispielen zu.
    $metadata = @(
        '    WinMaintenance Deploy-Bundle',
        "    Version: $VersionLabel (Single-File)",
        '    Quelle: https://github.com/Gernotti/WinMaintenance',
        "    Erzeugt: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
        "    Quell-Hash: $SourceHash",
        "    Payload-Hash: $PayloadHash",
        '    Start: powershell -ExecutionPolicy Bypass -File .\WinMaintenance.ps1'
    ) -join "`r`n"
    $helpText = $HelpBlock.TrimEnd()
    $helpEnd = $helpText.LastIndexOf('#>')
    if ($helpEnd -lt 0) {
        throw "Hilfe-Block ohne '#>' kann nicht in das Bundle uebernommen werden."
    }
    $helpText = $helpText.Insert($helpEnd, "`r`n$metadata`r`n")

    $header = @"
$helpText

#Requires -Version 5.1

$ParamBlock

"@

    $extract = @"
# --- Deploy-Bundle: eingebettetes Modul extrahieren ---
`$preflightTotalStartTicks = [DateTime]::UtcNow.Ticks
`$deployPreludeStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
`$deployVersion = '$Version'
`$deploySourceHash = '$SourceHash'
`$deployModuleRoot = Join-Path `$PSScriptRoot '.module'
`$deployManifest = Join-Path `$deployModuleRoot 'WinMaintenance.psd1'
`$deployHashFile = Join-Path `$deployModuleRoot 'bundle-source-hash.txt'
`$deployNeedsExtract = -not (Test-Path -LiteralPath `$deployManifest)
if (-not `$deployNeedsExtract) {
    try {
        `$deployInstalledVersion = [string](Import-PowerShellDataFile -LiteralPath `$deployManifest).ModuleVersion
        if (`$deployInstalledVersion -ne `$deployVersion) { `$deployNeedsExtract = `$true }
        elseif (-not (Test-Path -LiteralPath `$deployHashFile)) { `$deployNeedsExtract = `$true }
        elseif (((Get-Content -LiteralPath `$deployHashFile -Raw -ErrorAction Stop) -as [string]).Trim() -ne `$deploySourceHash) { `$deployNeedsExtract = `$true }
    }
    catch {
        `$deployNeedsExtract = `$true
    }
}
if (`$deployNeedsExtract) {
    `$deployBase64 = @'
$base64Literal
'@ -replace "`r?`n", ''
    # Temporaere Extraktionsdatei im eigenen Arbeitsverzeichnis neben dem
    # Hauptskript ablegen; nur wenn das nicht moeglich ist, im systemeigenen
    # Temp-Verzeichnis. Ein frisch angelegtes leeres Verzeichnis wird nach
    # der Extraktion sofort wieder entfernt, damit das Hauptskript es spaeter
    # mit seinen Laufzeitdateien anlegen kann.
    `$deployTempRoot = Join-Path `$PSScriptRoot 'temp_WinMaintenance'
    `$deployTempBase = `$env:TEMP
    `$deployTempCreated = `$false
    try {
        if (-not (Test-Path -LiteralPath `$deployTempRoot -PathType Container)) {
            New-Item -ItemType Directory -Path `$deployTempRoot -Force -ErrorAction Stop | Out-Null
            `$deployTempCreated = `$true
        }
        `$deployTempBase = `$deployTempRoot
    }
    catch {
        `$deployTempBase = `$env:TEMP
    }
    `$deployZip = Join-Path `$deployTempBase ('WinMaintenance_Deploy_' + [guid]::NewGuid().ToString('N') + '.zip')
    try {
        [IO.File]::WriteAllBytes(`$deployZip, [Convert]::FromBase64String(`$deployBase64))
        # Alten Modulordner vor dem Entpacken entfernen:
        # ZipFile.ExtractToDirectory ueberschreibt nicht und wuerde sonst
        # Dateien einer frueheren Fassung liegen lassen (z. B. umbenannte
        # Helfer), die das Modul danach mitlaedt.
        if (Test-Path -LiteralPath `$deployModuleRoot) {
            try {
                Remove-Item -LiteralPath `$deployModuleRoot -Recurse -Force -ErrorAction Stop
            }
            catch {
                throw "Modulordner '`$deployModuleRoot' konnte nicht erneuert werden: `$(`$_.Exception.Message)"
            }
        }
        New-Item -ItemType Directory -Path `$deployModuleRoot -Force | Out-Null
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        [IO.Compression.ZipFile]::ExtractToDirectory(`$deployZip, `$deployModuleRoot)
        Set-Content -LiteralPath `$deployHashFile -Value `$deploySourceHash -Encoding Ascii
    }
    finally {
        Remove-Item -LiteralPath `$deployZip -Force -ErrorAction SilentlyContinue
        if (`$deployTempCreated -and (Test-Path -LiteralPath `$deployTempRoot)) {
            Remove-Item -LiteralPath `$deployTempRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

`$deploySessionFile = `$null
try {
    if (Test-Path -LiteralPath `$deployModuleRoot) {
        `$deploySessionFile = Join-Path `$deployModuleRoot ('bundle-session-' + [guid]::NewGuid().ToString('N') + '.lock')
        [IO.File]::WriteAllText(`$deploySessionFile, [string]`$PID, (New-Object Text.UTF8Encoding(`$false)))
    }
}
catch {
    `$deploySessionFile = `$null
}
`$deployPreludeStopwatch.Stop()
`$deployPreludeMilliseconds = `$deployPreludeStopwatch.Elapsed.TotalMilliseconds

"@

    $cleanup = @"
}
finally {
    # Eigene Bundle-Sitzung abmelden und das extrahierte Modul nur entfernen,
    # wenn keine andere aktive Bundle-Sitzung den Ordner noch nutzt. Ein
    # paralleler Start (z. B. Konfigurationsmodus bei aktiver Wartung) darf
    # das Modul eines laufenden Deploy-Laufs nicht entfernen. Nur der
    # Bundle-Smoke-Test laesst es fuer die Pruefung liegen.
    `$deployKeepModule = `$false
    try {
        if (-not [string]::IsNullOrWhiteSpace(`$deploySessionFile) -and (Test-Path -LiteralPath `$deploySessionFile)) {
            Remove-Item -LiteralPath `$deploySessionFile -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath `$deployModuleRoot) {
            foreach (`$sessionFile in @(Get-ChildItem -LiteralPath `$deployModuleRoot -Filter 'bundle-session-*.lock' -File -ErrorAction SilentlyContinue)) {
                `$sessionPid = 0
                `$sessionText = ''
                try { `$sessionText = (Get-Content -LiteralPath `$sessionFile.FullName -Raw -ErrorAction Stop).Trim() } catch { `$sessionText = '' }
                if ([int]::TryParse(`$sessionText, [ref]`$sessionPid) -and `$sessionPid -gt 0 -and `$sessionPid -ne `$PID -and (Get-Process -Id `$sessionPid -ErrorAction SilentlyContinue)) {
                    `$deployKeepModule = `$true
                }
                else {
                    Remove-Item -LiteralPath `$sessionFile.FullName -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
    catch {
        `$deployKeepModule = `$true
    }
    if (`$env:WINMAINTENANCE_TEST_BUNDLE_SMOKE -ne '1' -and -not `$deployKeepModule -and (Test-Path -LiteralPath `$deployModuleRoot)) {
        Remove-Item -LiteralPath `$deployModuleRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

"@

    $body = "try {`r`n" + "if (`$env:WINMAINTENANCE_TEST_BUNDLE_CLEANUP -eq '1') { exit 0 }`r`n" + $SourceText + "`r`n" + $cleanup
    return $header + $extract + $body
}

# Quell-Hash ueber Skript, Modul und TUI (ohne Secrets-Datei und Staging).
$sourceFiles = @(Get-ChildItem -LiteralPath $moduleRoot -Recurse -File |
        Where-Object { -not (Test-DeployExcludedPath -Path $_.FullName) } |
        ForEach-Object { $_.FullName })
$sourceFiles += @(Get-ChildItem -LiteralPath $tuiRoot -Recurse -File |
        Where-Object { -not (Test-DeployExcludedPath -Path $_.FullName) } |
        ForEach-Object { $_.FullName })
$sourceFiles += $scriptPath
$sourceHash = Get-DeploySourceHash -Paths $sourceFiles

if ($Check) {
    if (-not (Test-Path -LiteralPath $deployScript)) {
        throw 'Drift: Deploy/WinMaintenance.ps1 fehlt. Build ausfuehren.'
    }
    $existing = [IO.File]::ReadAllText($deployScript)
    $match = [regex]::Match($existing, 'Quell-Hash:\s*([0-9a-f]{64})')
    if (-not $match.Success) {
        throw 'Drift: Deploy/WinMaintenance.ps1 hat keinen Quell-Hash. Build ausfuehren.'
    }
    if ($match.Groups[1].Value -ne $sourceHash) {
        throw "Drift: Deploy/WinMaintenance.ps1 ist nicht aktuell (Quelle $sourceHash, Bundle $($match.Groups[1].Value)). Build ausfuehren."
    }

    # Payload-Hash: eingebettetes Modul entpacken und Inhalt vergleichen.
    $payloadMatch = [regex]::Match($existing, 'Payload-Hash:\s*([0-9a-f]{64})')
    if (-not $payloadMatch.Success) {
        throw 'Drift: Deploy/WinMaintenance.ps1 hat keinen Payload-Hash. Build ausfuehren.'
    }
    $payloadHash = $payloadMatch.Groups[1].Value
    $base64Match = [regex]::Match($existing, "(?s)\`$deployBase64 = @'\r?\n(?<b64>.*?)\r?\n'@ -replace")
    if (-not $base64Match.Success) {
        throw 'Drift: eingebettetes Modul im Bundle nicht gefunden.'
    }

    $checkZip = Join-Path $env:TEMP ('wmint_check_' + [guid]::NewGuid().ToString('N') + '.zip')
    try {
        $base64Text = $base64Match.Groups['b64'].Value -replace "`r?`n", ''
        try {
            [IO.File]::WriteAllBytes($checkZip, [Convert]::FromBase64String($base64Text))
        }
        catch {
            throw "Drift: eingebettetes Modul nicht lesbar: $($_.Exception.Message)"
        }
        $actualPayloadHash = Get-DeployPayloadHash -ZipPath $checkZip
        if ($actualPayloadHash -ne $payloadHash) {
            throw "Drift: eingebettetes Modul weicht vom Payload-Hash ab (erwartet $payloadHash, erhalten $actualPayloadHash)."
        }

        # Inhalt direkt mit den aktuellen Quelldateien vergleichen, statt die
        # erwartete ZIP neu zu erzeugen. Das prueft jede Datei bytegenau,
        # meldet fehlende oder zusaetzliche Eintraege und spart Kopieren und
        # Komprimieren des rund 1 MiB grossen Modulordners.
        $expectedEntries = @{}
        foreach ($file in @(Get-ChildItem -LiteralPath $moduleRoot -Recurse -File |
                    Where-Object { -not (Test-DeployExcludedPath -Path $_.FullName) })) {
            $relativePath = $file.FullName.Substring($moduleRoot.Length).TrimStart('\', '/').Replace('\', '/')
            $expectedEntries[$relativePath] = $file.FullName
        }
        foreach ($file in @(Get-ChildItem -LiteralPath $tuiRoot -Recurse -File |
                    Where-Object { -not (Test-DeployExcludedPath -Path $_.FullName) })) {
            $relativePath = 'TUI/' + $file.FullName.Substring($tuiRoot.Length).TrimStart('\', '/').Replace('\', '/')
            $expectedEntries[$relativePath] = $file.FullName
        }

        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        $payloadArchive = [IO.Compression.ZipFile]::OpenRead($checkZip)
        try {
            $seenEntries = @{}
            foreach ($entry in @($payloadArchive.Entries | Where-Object { -not $_.FullName.EndsWith('/') })) {
                $entryName = $entry.FullName.Replace('\', '/')
                if (-not $expectedEntries.ContainsKey($entryName)) {
                    throw "Drift: eingebettete Datei '$entryName' gehoert nicht zum Quellstand. Build ausfuehren."
                }
                if ($seenEntries.ContainsKey($entryName)) {
                    throw "Drift: eingebettete Datei '$entryName' ist doppelt vorhanden. Build ausfuehren."
                }
                $seenEntries[$entryName] = $true
                $fileStream = [IO.File]::OpenRead($expectedEntries[$entryName])
                try {
                    $expectedFileHash = Get-DeployStreamHash -Stream $fileStream
                }
                finally {
                    $fileStream.Dispose()
                }
                $entryStream = $entry.Open()
                try {
                    $entryHash = Get-DeployStreamHash -Stream $entryStream
                }
                finally {
                    $entryStream.Dispose()
                }
                if ($entryHash -ne $expectedFileHash) {
                    throw "Drift: eingebettete Datei '$entryName' weicht vom Quellstand ab. Build ausfuehren."
                }
            }
            foreach ($entryName in @($expectedEntries.Keys | Sort-Object)) {
                if (-not $seenEntries.ContainsKey($entryName)) {
                    throw "Drift: Quelldatei '$entryName' fehlt im eingebetteten Modul. Build ausfuehren."
                }
            }
        }
        finally {
            $payloadArchive.Dispose()
        }
    }
    finally {
        Remove-Item -LiteralPath $checkZip -Force -ErrorAction SilentlyContinue
    }

    # SHA256SUMS.txt muss das Bundle nennen.
    if (Test-Path -LiteralPath $shaPath) {
        $bundleHash = (Get-FileHash -LiteralPath $deployScript -Algorithm SHA256).Hash.ToLowerInvariant()
        $shaText = [IO.File]::ReadAllText($shaPath).ToLowerInvariant()
        if ($shaText -notmatch [regex]::Escape($bundleHash)) {
            throw 'Drift: Deploy/SHA256SUMS.txt passt nicht zum Bundle.'
        }
    }

    # Die ausgelieferte ZIP muss dasselbe Bundle enthalten.
    $deployZip = Join-Path $deployRoot ("WinMaintenance-{0}.zip" -f $version)
    if (Test-Path -LiteralPath $deployZip) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        $zipArchive = [IO.Compression.ZipFile]::OpenRead($deployZip)
        try {
            $secretEntries = @($zipArchive.Entries | Where-Object { Test-DeployExcludedPath -Path $_.FullName })
            if ($secretEntries.Count -gt 0) {
                throw ('Drift: ZIP enthaelt Secrets-Dateien: ' + (($secretEntries | ForEach-Object { $_.FullName }) -join ', '))
            }
            $entry = $zipArchive.Entries | Where-Object { $_.FullName -eq 'WinMaintenance.ps1' } | Select-Object -First 1
            if ($null -eq $entry) {
                throw 'Drift: ZIP enthaelt kein WinMaintenance.ps1.'
            }
            $reader = New-Object IO.StreamReader($entry.Open())
            try {
                $zipBundle = $reader.ReadToEnd()
            }
            finally {
                $reader.Dispose()
            }
            if ($zipBundle -ne $existing) {
                throw 'Drift: ZIP enthaelt ein anderes Bundle als Deploy/WinMaintenance.ps1.'
            }
        }
        finally {
            $zipArchive.Dispose()
        }
    }

    Write-Host "Deploy-Bundle ist aktuell (Quell-Hash $sourceHash, Payload-Hash $payloadHash)." -ForegroundColor Green
    exit 0
}

# Modul und TUI fuer die Einbettung sammeln.
$staging = Join-Path $env:TEMP ('wmint_deploy_' + [guid]::NewGuid().ToString('N'))
$zipPath = Join-Path $env:TEMP ('wmint_deploy_' + [guid]::NewGuid().ToString('N') + '.zip')
try {
    New-Item -ItemType Directory -Path $staging -Force | Out-Null
    Copy-Item -Path (Join-Path $moduleRoot '*') -Destination $staging -Recurse -Force
    Copy-Item -LiteralPath $tuiRoot -Destination (Join-Path $staging 'TUI') -Recurse -Force

    # Secrets-Datei, Staging-Ordner und Altbestaende duerfen nicht in den
    # eingebetteten Modul-Payload gelangen, falls sie im Modulordner liegen.
    $excludedStagingItems = @(Get-ChildItem -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue |
            Where-Object { Test-DeployExcludedPath -Path $_.FullName } |
            Sort-Object { $_.FullName.Length } -Descending)
    foreach ($excludedItem in $excludedStagingItems) {
        if (Test-Path -LiteralPath $excludedItem.FullName) {
            Remove-Item -LiteralPath $excludedItem.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    Compress-Archive -Path (Join-Path $staging '*') -DestinationPath $zipPath -CompressionLevel Optimal -Force

    # Der Payload wird auf beliebigen Systemen entpackt. Nicht-ASCII-Namen
    # koennen je nach ZIP-Werkzeug in einer falschen Kodierung (Private Use
    # Area) landen; die Modul-/TUI-Dateinamen bleiben deshalb ASCII.
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $payloadArchive = [IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        $nonAsciiEntries = @($payloadArchive.Entries | Where-Object { $_.FullName -match '[^\x00-\x7F]' })
    }
    finally {
        $payloadArchive.Dispose()
    }
    if ($nonAsciiEntries.Count -gt 0) {
        throw ("Deploy-Payload enthaelt Nicht-ASCII-Dateinamen: " + ($nonAsciiEntries.FullName -join ', '))
    }

    # Payload-Hash direkt ueber die ZIP-Eintraege: unabhaengig von
    # Expand-Archive/.NET-Version und Dateisystem-Reihenfolge.
    $payloadHash = Get-DeployPayloadHash -ZipPath $zipPath
    $base64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($zipPath))
}
finally {
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
}

# Quellskript lesen und Pfade auf .module umbiegen.
$sourceText = [IO.File]::ReadAllText($scriptPath)
$sourceText = $sourceText.Replace("Join-Path `$PSScriptRoot '..\WinMaintenance\WinMaintenance.psd1'", "Join-Path `$PSScriptRoot '.module\WinMaintenance.psd1'")
$sourceText = $sourceText.Replace("Join-Path `$PSScriptRoot '..\TUI\TUI.Abort.ps1'", "Join-Path `$PSScriptRoot '.module\TUI\TUI.Abort.ps1'")
$sourceText = $sourceText.Replace("Join-Path `$PSScriptRoot '..\TUI\TUI.ps1'", "Join-Path `$PSScriptRoot '.module\TUI\TUI.ps1'")

if ($sourceText.Contains("Join-Path `$PSScriptRoot '..\WinMaintenance") -or $sourceText.Contains("Join-Path `$PSScriptRoot '..\TUI")) {
    throw 'Pfadersetzung unvollstaendig: relativer Modul- oder TUI-Pfad im Bundle gefunden.'
}

# Die kommentarbasierte Hilfe muss im Bundle die erste Anweisung sein;
# sonst findet Get-Help sie nicht. Sie wird deshalb aus dem Rumpf entfernt
# und in den Bundle-Kopf gesetzt.
$helpMatch = [regex]::Match($sourceText, '(?s)^<#.*?#>')
if (-not $helpMatch.Success) {
    throw 'Kommentarbasierte Hilfe des Skripts nicht gefunden. Build-Deploy pruefen.'
}
$helpBlock = $helpMatch.Value
$sourceText = $sourceText.Remove($helpMatch.Index, $helpMatch.Length)

# Der Param-Block muss im Bundle vor der Extraktion stehen. Innerhalb des
# try-Blocks waere 'param' ein Syntaxfehler, deshalb wird er hier
# herausgeloest und in den Bundle-Kopf gesetzt.
$paramMatch = [regex]::Match($sourceText, '(?ms)^\[CmdletBinding\([^\)]*\)\][ \t]*\r?\n^param[ \t]*\([ \t]*\r?\n.*?^\)[ \t]*\r?\n')
if (-not $paramMatch.Success) {
    throw 'Param-Block des Skripts nicht gefunden. Build-Deploy pruefen.'
}
$paramBlock = $paramMatch.Value
$sourceText = $sourceText.Remove($paramMatch.Index, $paramMatch.Length)
$sourceText = $sourceText.Replace("#Requires -Version 5.1`r`n", '')
$sourceText = $sourceText.Replace("#Requires -Version 5.1`n", '')

$bundle = New-DeployBundleContent -Base64 $base64 -Version $version -VersionLabel $versionLabel -SourceHash $sourceHash -PayloadHash $payloadHash -SourceText $sourceText -ParamBlock $paramBlock -HelpBlock $helpBlock

# Deploy-Verzeichnis und Pflichtdateien.
if (-not (Test-Path -LiteralPath $deployRoot)) {
    New-Item -ItemType Directory -Path $deployRoot -Force | Out-Null
}
[IO.File]::WriteAllText($deployScript, ([regex]::Replace($bundle, "`r`n|`n|`r", "`r`n")), (New-Object Text.UTF8Encoding $true))

Copy-Item -LiteralPath $licenseMit -Destination $deployLicenseMit -Force
Copy-Item -LiteralPath $licenseApache -Destination $deployLicenseApache -Force

if (-not (Test-Path -LiteralPath $deployReadme)) {
    throw "Deploy/README.md fehlt. Bitte zuerst anlegen."
}

# SHA256SUMS.
$hash = (Get-FileHash -LiteralPath $deployScript -Algorithm SHA256).Hash
"$hash  WinMaintenance.ps1" | Set-Content -LiteralPath $shaPath -Encoding ASCII

# ZIP mit Bundle, README, Lizenzen und Hashes.
$deployZip = Join-Path $deployRoot ("WinMaintenance-{0}.zip" -f $version)
Compress-Archive -Path @($deployScript, $deployReadme, $deployLicenseMit, $deployLicenseApache, $shaPath) -DestinationPath $deployZip -Force

# Nur die ZIP der aktuellen Version bleibt im Deploy-Ordner. Die GitHub-
# Releases behalten ihre Assets; alte ZIPs wuerden sonst bei jedem Release
# erneut mit hochgeladen (Vorfall v0.45.1: 0.45.0-ZIP am neuen Release).
Get-ChildItem -LiteralPath $deployRoot -File -Filter 'WinMaintenance-*.zip' |
    Where-Object { $_.FullName -ne $deployZip } |
    Remove-Item -Force -ErrorAction SilentlyContinue

Write-Host ("Deploy-Bundle erzeugt: {0}" -f $deployScript) -ForegroundColor Green
Write-Host ("Version: {0} (ModuleVersion {1}); Quell-Hash: {2}" -f $versionLabel, $version, $sourceHash) -ForegroundColor Green
Write-Host ("ZIP: {0}" -f $deployZip) -ForegroundColor Green

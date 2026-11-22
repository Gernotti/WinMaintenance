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

$version = [string](Import-PowerShellDataFile -LiteralPath $manifestPath).ModuleVersion
# Anzeigeversion des Single-File-Builds; die ModuleVersion bleibt numerisch,
# weil sie als Extraktionsschluessel dient.
$versionLabel = $version + 'sf'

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
    `$deployZip = Join-Path `$env:TEMP ('WinMaintenance_Deploy_' + [guid]::NewGuid().ToString('N') + '.zip')
    try {
        [IO.File]::WriteAllBytes(`$deployZip, [Convert]::FromBase64String(`$deployBase64))
        New-Item -ItemType Directory -Path `$deployModuleRoot -Force | Out-Null
        Expand-Archive -LiteralPath `$deployZip -DestinationPath `$deployModuleRoot -Force
        Set-Content -LiteralPath `$deployHashFile -Value `$deploySourceHash -Encoding Ascii
    }
    finally {
        Remove-Item -LiteralPath `$deployZip -Force -ErrorAction SilentlyContinue
    }
}

"@

    $cleanup = @"
}
finally {
    # Das extrahierte Modul wird nach dem Lauf entfernt. Nur der
    # Bundle-Smoke-Test laesst es fuer die Pruefung liegen.
    if (`$env:WINMAINTENANCE_TEST_BUNDLE_SMOKE -ne '1' -and (Test-Path -LiteralPath `$deployModuleRoot)) {
        Remove-Item -LiteralPath `$deployModuleRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

"@

    $body = "try {`r`n" + "if (`$env:WINMAINTENANCE_TEST_BUNDLE_CLEANUP -eq '1') { exit 0 }`r`n" + $SourceText + "`r`n" + $cleanup
    return $header + $extract + $body
}

# Quell-Hash ueber Skript, Modul und TUI.
$sourceFiles = @(Get-ChildItem -LiteralPath $moduleRoot -Recurse -File | ForEach-Object { $_.FullName })
$sourceFiles += @(Get-ChildItem -LiteralPath $tuiRoot -Recurse -File | ForEach-Object { $_.FullName })
$sourceFiles += $scriptPath
$sourceHash = Get-DeploySourceHash -Paths $sourceFiles

# Modul und TUI fuer die Einbettung sammeln.
$staging = Join-Path $env:TEMP ('wmint_deploy_' + [guid]::NewGuid().ToString('N'))
$zipPath = Join-Path $env:TEMP ('wmint_deploy_' + [guid]::NewGuid().ToString('N') + '.zip')
try {
    New-Item -ItemType Directory -Path $staging -Force | Out-Null
    Copy-Item -Path (Join-Path $moduleRoot '*') -Destination $staging -Recurse -Force
    Copy-Item -LiteralPath $tuiRoot -Destination (Join-Path $staging 'TUI') -Recurse -Force
    Compress-Archive -Path (Join-Path $staging '*') -DestinationPath $zipPath -CompressionLevel Optimal -Force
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

$bundle = New-DeployBundleContent -Base64 $base64 -Version $version -VersionLabel $versionLabel -SourceHash $sourceHash -SourceText $sourceText -ParamBlock $paramBlock -HelpBlock $helpBlock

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
    Write-Host "Deploy-Bundle ist aktuell (Quell-Hash $sourceHash)." -ForegroundColor Green
    exit 0
}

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

Write-Host ("Deploy-Bundle erzeugt: {0}" -f $deployScript) -ForegroundColor Green
Write-Host ("Version: {0} (ModuleVersion {1}); Quell-Hash: {2}" -f $versionLabel, $version, $sourceHash) -ForegroundColor Green
Write-Host ("ZIP: {0}" -f $deployZip) -ForegroundColor Green

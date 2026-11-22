#Requires -Version 5.1
<#
.SYNOPSIS
    Haelt Werkzeug-Caches aus dem Repository heraus.

.DESCRIPTION
    Windows PowerShell legt seinen ModuleAnalysisCache standardmaessig unter
    %LOCALAPPDATA%\Microsoft\Windows\PowerShell ab (PowerShell 7 unter
    %LOCALAPPDATA%\Microsoft\PowerShell). Fehlt LOCALAPPDATA oder ist der Wert
    relativ, entsteht der Pfad im Arbeitsverzeichnis. Die Funktionen dieses
    Skripts setzen einen absoluten LOCALAPPDATA-Pfad fuer den laufenden Prozess
    und seine Kindprozesse und entfernen Reste im Repository.

    Das Skript wird von den Werkzeugen unter Tools\ dot-sourced.
#>

function Resolve-ToolLocalAppData {
    <#
    .SYNOPSIS
        Liefert einen absoluten LOCALAPPDATA-Pfad.

    .DESCRIPTION
        Bevorzugt einen absoluten LOCALAPPDATA-Wert, danach den bekannten
        Benutzerordner, dann das Benutzerprofil und zuletzt den Temp-Ordner.
        Relative Werte werden nicht uebernommen, weil sie den Cache sonst im
        Arbeitsverzeichnis landen lassen.
    #>
    [CmdletBinding()]
    param(
        [string]$Value = $env:LOCALAPPDATA,

        [string]$Fallback = [Environment]::GetFolderPath('LocalApplicationData'),

        [string]$UserProfile = $env:USERPROFILE,

        [string]$TempPath = [IO.Path]::GetTempPath()
    )

    foreach ($candidate in @($Value, $Fallback)) {
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and [IO.Path]::IsPathRooted($candidate)) {
            return [IO.Path]::GetFullPath($candidate)
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($UserProfile) -and [IO.Path]::IsPathRooted($UserProfile)) {
        return [IO.Path]::GetFullPath((Join-Path $UserProfile 'AppData\Local'))
    }

    return [IO.Path]::GetFullPath((Join-Path $TempPath 'WinMaintenance\localappdata'))
}

function Remove-ToolCacheLeftover {
    <#
    .SYNOPSIS
        Entfernt einen Cache-Rest im Repository.

    .DESCRIPTION
        Loescht ausschliesslich
        Microsoft\Windows\PowerShell\ModuleAnalysisCache unterhalb des
        angegebenen Repository-Ordners und danach leere Elternordner. Andere
        Inhalte bleiben unangetastet.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [string]$RepositoryRoot
    )

    $root = [IO.Path]::GetFullPath($RepositoryRoot).TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
    $cache = [IO.Path]::GetFullPath((Join-Path $root 'Microsoft\Windows\PowerShell\ModuleAnalysisCache'))
    $rootPrefix = $root + [IO.Path]::DirectorySeparatorChar

    if (-not $cache.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) { return }
    if (-not (Test-Path -LiteralPath $cache -PathType Leaf)) { return }

    if ($PSCmdlet.ShouldProcess($cache, 'Cache-Rest entfernen')) {
        Remove-Item -LiteralPath $cache -Force -ErrorAction SilentlyContinue

        foreach ($directory in @(
                (Join-Path $root 'Microsoft\Windows\PowerShell')
                (Join-Path $root 'Microsoft\Windows')
                (Join-Path $root 'Microsoft')
            )) {
            if (-not (Test-Path -LiteralPath $directory -PathType Container)) { continue }
            if (@(Get-ChildItem -LiteralPath $directory -Force -ErrorAction SilentlyContinue).Count -gt 0) { continue }
            Remove-Item -LiteralPath $directory -Force -ErrorAction SilentlyContinue
        }
    }
}

function Initialize-ToolEnvironment {
    <#
    .SYNOPSIS
        Normalisiert die Cache-Umgebung fuer einen Werkzeuglauf.

    .DESCRIPTION
        Setzt LOCALAPPDATA auf einen absoluten Pfad, bindet den
        ModuleAnalysisCache fuer Kindprozesse an den Benutzerordner, wenn der
        geerbte Wert unbrauchbar war, und raeumt Reste im Repository auf.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$RepositoryRoot
    )

    $original = $env:LOCALAPPDATA
    $invalid = [string]::IsNullOrWhiteSpace($original) -or -not [IO.Path]::IsPathRooted($original)
    $resolved = Resolve-ToolLocalAppData

    $env:LOCALAPPDATA = $resolved

    if ($invalid -and [string]::IsNullOrWhiteSpace($env:PSModuleAnalysisCachePath)) {
        if ($PSVersionTable.PSEdition -eq 'Desktop') {
            $cacheDirectory = Join-Path $resolved 'Microsoft\Windows\PowerShell'
        }
        else {
            $cacheDirectory = Join-Path $resolved 'Microsoft\PowerShell'
        }
        $env:PSModuleAnalysisCachePath = Join-Path $cacheDirectory 'ModuleAnalysisCache'
    }

    Remove-ToolCacheLeftover -RepositoryRoot $RepositoryRoot
}

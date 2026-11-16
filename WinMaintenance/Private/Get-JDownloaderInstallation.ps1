function Get-JDownloaderInstallation {
    <#
    .SYNOPSIS
        Ermittelt die JDownloader-2-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Sucht in den ueblichen
        Installationsordnern nach 'JDownloader.jar' und 'build.json' und liest
        Revision und Build-Datum aus 'update\versioninfo\JD\rev' bzw.
        'build.json'. Liefert $null, wenn keine Installation gefunden wird.

        'Running' ist gesetzt, wenn ein java-Prozess mit 'JDownloader.jar' in
        der Kommandozeile laeuft oder die Sperrdatei 'JDownloader.lock'
        existiert.

    .PARAMETER Path
        Optionaler Installationsordner. Ohne Angabe werden die bekannten Orte
        geprueft.

    .PARAMETER JavaPath
        Optionaler Pfad der java.exe. Ohne Angabe wird das gebuendelte Java,
        die Java-8-Registrierung und danach der PATH verwendet.

    .EXAMPLE
        Get-JDownloaderInstallation

    .OUTPUTS
        PSCustomObject mit Path, JarPath, JavaPath, Revision, BuildDate und
        Running; oder $null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Path,

        [string]$JavaPath
    )

    if ($env:WINMAINTENANCE_TEST_JDOWNLOADER -eq '1') { return $null }

    $candidates = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($Path)) {
        $candidates.Add($Path)
    }
    else {
        if ($env:ProgramFiles) {
            $candidates.Add((Join-Path $env:ProgramFiles 'JDownloader'))
            $candidates.Add((Join-Path $env:ProgramFiles 'HTML\JDownloader'))
        }
        if (${env:ProgramFiles(x86)}) {
            $candidates.Add((Join-Path ${env:ProgramFiles(x86)} 'JDownloader'))
            $candidates.Add((Join-Path ${env:ProgramFiles(x86)} 'HTML\JDownloader'))
        }
        if ($env:LOCALAPPDATA) {
            $candidates.Add((Join-Path $env:LOCALAPPDATA 'JDownloader'))
        }
    }

    $installPath = $null
    foreach ($candidate in $candidates) {
        if ([string]::IsNullOrWhiteSpace($candidate)) {
            continue
        }
        if ((Test-Path -LiteralPath (Join-Path $candidate 'JDownloader.jar')) -and
            (Test-Path -LiteralPath (Join-Path $candidate 'build.json'))) {
            $installPath = (Resolve-Path -LiteralPath $candidate).Path
            break
        }
    }

    if ($null -eq $installPath) {
        return $null
    }

    $revision = $null
    $revPath = Join-Path $installPath 'update\versioninfo\JD\rev'
    if (Test-Path -LiteralPath $revPath) {
        $revision = ([IO.File]::ReadAllText($revPath)).Trim()
    }

    $buildDate = $null
    try {
        $build = [IO.File]::ReadAllText((Join-Path $installPath 'build.json')) | ConvertFrom-Json
        $buildDate = [string]$build.buildDate
        if ([string]::IsNullOrWhiteSpace($revision) -and $build.JDownloaderRevision) {
            $revision = [string]$build.JDownloaderRevision
        }
    }
    catch {
        $buildDate = $null
    }

    $javaCandidates = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($JavaPath)) {
        $javaCandidates.Add($JavaPath)
    }
    $javaCandidates.Add((Join-Path $installPath 'java\bin\java.exe'))
    foreach ($javaKey in @('HKLM:\SOFTWARE\JavaSoft\Java Runtime Environment', 'HKLM:\SOFTWARE\WOW6432Node\JavaSoft\Java Runtime Environment')) {
        if (-not (Test-Path -LiteralPath $javaKey)) {
            continue
        }
        $javaHome = $null
        try {
            $javaHome = (Get-ItemProperty -LiteralPath $javaKey -Name 'CurrentVersion' -ErrorAction Stop).CurrentVersion
            if ($javaHome) {
                $javaHome = (Get-ItemProperty -LiteralPath (Join-Path $javaKey $javaHome) -Name 'JavaHome' -ErrorAction Stop).JavaHome
            }
        }
        catch {
            $javaHome = $null
        }
        if ($javaHome) {
            $javaCandidates.Add((Join-Path $javaHome 'bin\java.exe'))
        }
    }
    if ($env:JAVA_HOME) {
        $javaCandidates.Add((Join-Path $env:JAVA_HOME 'bin\java.exe'))
    }
    $javaCommand = Get-Command -Name 'java.exe' -ErrorAction SilentlyContinue
    if ($null -ne $javaCommand) {
        $javaCandidates.Add($javaCommand.Source)
    }

    $resolvedJava = $null
    foreach ($candidate in $javaCandidates) {
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and (Test-Path -LiteralPath $candidate)) {
            $resolvedJava = $candidate
            break
        }
    }

    $running = Test-Path -LiteralPath (Join-Path $installPath 'JDownloader.lock')
    if (-not $running) {
        try {
            $running = $null -ne (Get-CimInstance -ClassName Win32_Process -Filter "Name = 'java.exe' OR Name = 'javaw.exe'" -ErrorAction Stop |
                    Where-Object { $_.CommandLine -like '*JDownloader.jar*' } |
                    Select-Object -First 1)
        }
        catch {
            $running = $false
        }
    }

    return [pscustomobject]@{
        Path = $installPath
        JarPath = (Join-Path $installPath 'JDownloader.jar')
        JavaPath = $resolvedJava
        Revision = $revision
        BuildDate = $buildDate
        Running = $running
    }
}

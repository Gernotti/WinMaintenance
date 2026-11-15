function Invoke-ArtCraftInstallation {
    <#
    .SYNOPSIS
        Installiert vorbereitete ArtCraft-MSI-Pakete.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Pakete, deren MSI vom selben
        Herausgeber wie der ArtCraft-Launcher signiert ist, laufen gesammelt
        ueber 'artcraft-launcher.exe --install-msis <manifest>': Der Launcher
        prueft Pruefsumme und Signatur, startet Windows Installer je Paket und
        schreibt die Exit-Codes in eine Ergebnisdatei. Alle uebrigen MSI-Pakete
        (z. B. das unsignierte SolidCraft-MSI) installiert die Funktion direkt
        mit 'msiexec /qn'.

        Pakete mit Installer = 'Nsis' (ArtCraft selbst) laufen als stilles
        NSIS-Setup mit '/S /NS'; das NSIS-Setup aktualisiert die vorhandene
        Benutzerinstallation an Ort und Stelle.

        Der Aufrufer muss bereits erhoeht sein; die Funktion selbst stellt
        keine UAC-Abfrage.

    .PARAMETER Package
        Pakete mit Name, Id, FilePath, Sha256, Scope, Installer und
        UseLauncher.

    .PARAMETER LauncherPath
        Pfad zu 'artcraft-launcher.exe'. Fehlt er, werden alle MSI-Pakete
        direkt installiert.

    .PARAMETER WorkDirectory
        Ordner fuer Manifest, Ergebnisdateien und MSI-Protokolle.

    .EXAMPLE
        Invoke-ArtCraftInstallation -Package $packages -LauncherPath $launcher -WorkDirectory $work

    .OUTPUTS
        PSCustomObject[] mit Name, Id, Method, ExitCode und Detail.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [object[]]$Package,

        [string]$LauncherPath,

        [Parameter(Mandatory = $true)]
        [string]$WorkDirectory
    )

    $results = New-Object System.Collections.Generic.List[object]
    $nsis = @($Package | Where-Object { $_.PSObject.Properties['Installer'] -and $_.Installer -eq 'Nsis' })
    $useLauncher = @($Package | Where-Object {
            -not ($_.PSObject.Properties['Installer'] -and $_.Installer -eq 'Nsis') -and $_.UseLauncher
        })
    $direct = @($Package | Where-Object {
            -not ($_.PSObject.Properties['Installer'] -and $_.Installer -eq 'Nsis') -and -not $_.UseLauncher
        })

    foreach ($item in $nsis) {
        $exitCode = -1
        $detail = ''
        try {
            $process = Start-Process -FilePath $item.FilePath `
                -ArgumentList @('/S', '/NS') `
                -Wait -PassThru -WindowStyle Hidden
            $exitCode = $process.ExitCode
            if ($exitCode -ne 0) {
                $detail = "NSIS-Setup meldete Exit-Code $exitCode"
            }
        }
        catch {
            $detail = $_.Exception.Message
        }

        $results.Add([pscustomobject]@{
                Name = $item.Name
                Id = $item.Id
                Method = 'NSIS'
                ExitCode = $exitCode
                Detail = $detail
            })
    }

    if (@($useLauncher).Count -gt 0) {
        $batch = @($useLauncher)
        if ([string]::IsNullOrWhiteSpace($LauncherPath) -or -not (Test-Path -LiteralPath $LauncherPath)) {
            foreach ($item in $batch) {
                $results.Add([pscustomobject]@{
                        Name = $item.Name
                        Id = $item.Id
                        Method = 'Launcher'
                        ExitCode = -1
                        Detail = 'ArtCraft-Launcher nicht gefunden'
                    })
            }
        }
        else {
            $token = [guid]::NewGuid().ToString('N').Substring(0, 16)
            $manifestPath = Join-Path $WorkDirectory "batch-$token.json"
            $entries = @($batch | ForEach-Object {
                    [ordered]@{
                        app = $_.Id
                        msi = $_.FilePath
                        sha256 = $_.Sha256
                        destination = $null
                        scope = $_.Scope
                    }
                })
            $manifest = [ordered]@{ token = $token; msis = $entries }
            $json = $manifest | ConvertTo-Json -Depth 6
            [IO.File]::WriteAllText($manifestPath, $json, (New-Object Text.UTF8Encoding($false)))

            $codes = @{}
            $detail = ''
            try {
                $process = Start-Process -FilePath $LauncherPath `
                    -ArgumentList @('--install-msis', "`"$manifestPath`"") `
                    -Wait -PassThru -WindowStyle Hidden
                $resultsPath = [IO.Path]::ChangeExtension($manifestPath, '.results')
                if (Test-Path -LiteralPath $resultsPath) {
                    $lines = @(Get-Content -LiteralPath $resultsPath)
                    if ($lines.Count -gt 0 -and $lines[0] -eq $token) {
                        for ($i = 1; $i -lt $lines.Count; $i++) {
                            $parts = $lines[$i] -split "`t", 2
                            if ($parts.Count -eq 2) {
                                $codes[$parts[0]] = [int]$parts[1]
                            }
                        }
                    }
                    else {
                        $detail = 'Ergebnisdatei des Launchers passt nicht zur Sitzung'
                    }
                }
                else {
                    $detail = "Launcher endete mit Exit-Code $($process.ExitCode), ohne ein Ergebnis zu schreiben"
                }
            }
            catch {
                $detail = $_.Exception.Message
            }

            foreach ($item in $batch) {
                $code = -1
                if ($codes.ContainsKey($item.Id)) {
                    $code = [int]$codes[$item.Id]
                }
                $results.Add([pscustomobject]@{
                        Name = $item.Name
                        Id = $item.Id
                        Method = 'Launcher'
                        ExitCode = $code
                        Detail = $detail
                    })
            }
        }
    }

    $msiexec = Join-Path $env:SystemRoot 'System32\msiexec.exe'
    foreach ($item in $direct) {
        $installLog = Join-Path $WorkDirectory ("$($item.Id)-install.log")
        $scopeArguments = ''
        if ($item.Scope -eq 'PerUser') {
            $scopeArguments = ' ALLUSERS=2 MSIINSTALLPERUSER=1'
        }
        else {
            $scopeArguments = ' ALLUSERS=1'
        }
        $argumentLine = "/i `"$($item.FilePath)`" /qn /norestart /l*v `"$installLog`"$scopeArguments"
        $exitCode = -1
        $detail = ''
        try {
            $process = Start-Process -FilePath $msiexec -ArgumentList $argumentLine `
                -Wait -PassThru -WindowStyle Hidden
            $exitCode = $process.ExitCode
            if ($exitCode -ne 0) {
                $detail = "MSI-Protokoll: $installLog"
            }
        }
        catch {
            $detail = $_.Exception.Message
        }

        $results.Add([pscustomobject]@{
                Name = $item.Name
                Id = $item.Id
                Method = 'MSI'
                ExitCode = $exitCode
                Detail = $detail
            })
    }

    return $results.ToArray()
}

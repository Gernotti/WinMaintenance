function Remove-MaintenanceTempRoot {
    <#
    .SYNOPSIS
        Entfernt das temporaere Arbeitsverzeichnis des Wartungslaufs.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Loescht das am Laufende nicht mehr
        benoetigte Verzeichnis 'temp_WinMaintenance' rekursiv und entfernt
        die Umgebungsvariable WINMAINTENANCE_TEMP_ROOT. Es wird nur ein
        Verzeichnis mit diesem Namen geloescht; das systemeigene
        Temp-Verzeichnis selbst bleibt in jedem Fall unangetastet.

        Mehrere kurze Versuche fangen noch nachlaufende Prozesse oder
        Dateisperren ab.

    .EXAMPLE
        Remove-MaintenanceTempRoot

    .OUTPUTS
        System.Boolean ($true, wenn das Verzeichnis nicht mehr vorhanden ist).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interne Bereinigung des eigenen temporaeren Laufverzeichnisses am Laufende.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [string]$RootPath
    )

    $root = $RootPath
    if ([string]::IsNullOrWhiteSpace($root)) {
        $root = $script:MaintenanceTempRoot
    }
    if ([string]::IsNullOrWhiteSpace($root) -and -not [string]::IsNullOrWhiteSpace($env:WINMAINTENANCE_TEMP_ROOT)) {
        $root = $env:WINMAINTENANCE_TEMP_ROOT
    }

    $removed = $true
    if (-not [string]::IsNullOrWhiteSpace($root)) {
        try {
            $fullPath = [IO.Path]::GetFullPath($root).TrimEnd('\')
        }
        catch {
            $fullPath = $root
        }

        $leaf = Split-Path -Path $fullPath -Leaf
        if ($leaf -eq 'temp_WinMaintenance') {
            for ($attempt = 1; $attempt -le 3; $attempt++) {
                if (-not (Test-Path -LiteralPath $fullPath)) {
                    $removed = $true
                    break
                }
                try {
                    Remove-Item -LiteralPath $fullPath -Recurse -Force -ErrorAction Stop
                }
                catch {
                    Write-Verbose "Temporaeres Arbeitsverzeichnis nicht vollstaendig loeschbar (Versuch $attempt): $($_.Exception.Message)"
                }
                if (-not (Test-Path -LiteralPath $fullPath)) {
                    $removed = $true
                    break
                }
                $removed = $false
                Start-Sleep -Milliseconds 200
            }
            $removed = -not (Test-Path -LiteralPath $fullPath)
        }
        else {
            # Systemeigenes Temp-Verzeichnis oder fremder Pfad: nicht
            # rekursiv loeschen, nur die Variable zuruecksetzen.
            $removed = $true
        }
    }

    $script:MaintenanceTempRoot = $null
    $script:MaintenanceTempRootCreated = $false
    if ($null -ne $env:WINMAINTENANCE_TEMP_ROOT) {
        Remove-Item Env:\WINMAINTENANCE_TEMP_ROOT -ErrorAction SilentlyContinue
    }

    return $removed
}

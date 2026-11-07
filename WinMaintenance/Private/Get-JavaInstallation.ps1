function Get-JavaInstallation {
    <#
    .SYNOPSIS
        Ermittelt installierte Oracle-JRE-8-Installationen je Architektur.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liest die JavaSoft-Registrierung
        unter HKLM (64 Bit) und HKLM\WOW6432Node (32 Bit) und liefert pro
        installierter Architektur ein Objekt mit Architektur, Version,
        Build-Nummer und JavaHome.

        Es werden ausschliesslich Oracle JRE 8 (Versionszweig 1.8.0_xxx)
        betrachtet. Temurin/OpenJDK und portable JDKs sind bewusst nicht
        Bestandteil dieser Funktion.

        Ist keine passende Installation vorhanden, liefert die Funktion ein
        leeres Ergebnis.

    .EXAMPLE
        Get-JavaInstallation

    .OUTPUTS
        PSCustomObject[] mit Architecture, Version, Build, JavaHome und
        RegistryPath.
    #>
    [CmdletBinding()]
    param()

    # Test-Schalter fuer Integrationstests: liefert zwei feste
    # JRE-8-Installationen, ohne die echte Registrierung des Rechners
    # auszuwerten.
    if ($env:WINMAINTENANCE_TEST_JAVA -eq '1') {
        return @(
            [pscustomobject]@{
                Architecture = 'x64'
                Version = '1.8.0_511'
                Build = 511
                JavaHome = 'C:\WinMaintenanceTest\Java\jre1.8.0_511'
                RegistryPath = 'Test'
            },
            [pscustomobject]@{
                Architecture = 'x86'
                Version = '1.8.0_511'
                Build = 511
                JavaHome = 'C:\WinMaintenanceTest\Java\jre1.8.0_511-x86'
                RegistryPath = 'Test'
            }
        )
    }

    $roots = @(
        [pscustomobject]@{
            Path = 'HKLM:\SOFTWARE\JavaSoft\Java Runtime Environment'
            Architecture = 'x64'
        },
        [pscustomobject]@{
            Path = 'HKLM:\SOFTWARE\WOW6432Node\JavaSoft\Java Runtime Environment'
            Architecture = 'x86'
        }
    )

    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root.Path)) {
            continue
        }

        $versionInfo = $null

        # Bevorzugt die konkreten Versionsschluessel (1.8.0_511). Bei
        # mehreren Eintraegen gewinnt die hoechste Build-Nummer.
        $versionedKeys = @(
            foreach ($child in @(Get-ChildItem -Path $root.Path)) {
                if ($child.PSChildName -match '^1\.8\.0_(\d+)$') {
                    [pscustomobject]@{
                        Name = $child.PSChildName
                        Build = [int]$Matches[1]
                        Path = Join-Path $root.Path $child.PSChildName
                    }
                }
            }
        ) | Sort-Object -Property Build -Descending

        foreach ($candidate in @($versionedKeys)) {
            $item = Get-ItemProperty -Path $candidate.Path -ErrorAction SilentlyContinue
            $javaHome = $null
            if ($null -ne $item -and $item.PSObject.Properties['JavaHome']) {
                $javaHome = [string]$item.JavaHome
            }
            if ([string]::IsNullOrWhiteSpace($javaHome)) {
                continue
            }

            $versionInfo = [pscustomobject]@{
                Version = $candidate.Name
                Build = $candidate.Build
                JavaHome = $javaHome
                RegistryPath = $candidate.Path
            }
            break
        }

        # Fallback: nur der Zweig '1.8' vorhanden; Build aus dem JavaHome-
        # Pfad (jre1.8.0_511) ableiten.
        if ($null -eq $versionInfo) {
            $currentPath = Join-Path $root.Path '1.8'
            if (Test-Path -LiteralPath $currentPath) {
                $item = Get-ItemProperty -Path $currentPath -ErrorAction SilentlyContinue
                $javaHome = $null
                if ($null -ne $item -and $item.PSObject.Properties['JavaHome']) {
                    $javaHome = [string]$item.JavaHome
                }
                if (-not [string]::IsNullOrWhiteSpace($javaHome) -and
                    $javaHome -match 'jre-?1\.8\.0_(\d+)') {
                    $versionInfo = [pscustomobject]@{
                        Version = "1.8.0_$($Matches[1])"
                        Build = [int]$Matches[1]
                        JavaHome = $javaHome
                        RegistryPath = $currentPath
                    }
                }
            }
        }

        if ($null -eq $versionInfo) {
            continue
        }
        if (-not (Test-Path -LiteralPath $versionInfo.JavaHome)) {
            continue
        }

        [pscustomobject]@{
            Architecture = $root.Architecture
            Version = $versionInfo.Version
            Build = $versionInfo.Build
            JavaHome = $versionInfo.JavaHome
            RegistryPath = $versionInfo.RegistryPath
        }
    }
}

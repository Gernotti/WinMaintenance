function Get-JavaUpdateBaseline {
    <#
    .SYNOPSIS
        Liest die aktuelle Oracle-JRE-8-Baselineversion.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Ruft die Oracle-Baseline ab
        (https://javadl-esd-secure.oracle.com/update/baseline.version) und
        liest daraus die Zeile '1.8.0_<Build>' (z. B. 1.8.0_511).

        Die Datei enthaelt Baselines fuer alle Java-Versionen. Betrachtet
        wird ausschliesslich der Zweig 1.8. Ist die Datei nicht erreichbar
        oder fehlt der Zweig 1.8, wird $null zurueckgegeben; der Aufrufer
        entscheidet dann anhand der winget-Rueckmeldung.

    .PARAMETER TimeoutSeconds
        Zeitlimit fuer den HTTP-Abruf in Sekunden (Standard: 30).

    .EXAMPLE
        Get-JavaUpdateBaseline

    .OUTPUTS
        PSCustomObject mit Version, Build und Source oder $null.
    #>
    [CmdletBinding()]
    param(
        [int]$TimeoutSeconds = 30
    )

    $uri = 'https://javadl-esd-secure.oracle.com/update/baseline.version'
    $previousProtocol = $null

    try {
        # Windows PowerShell 5.1 aktiviert TLS 1.2 nicht immer automatisch.
        $previousProtocol = [Net.ServicePointManager]::SecurityProtocol
        [Net.ServicePointManager]::SecurityProtocol = $previousProtocol -bor [Net.SecurityProtocolType]::Tls12
    }
    catch {
        Write-Verbose "TLS-Protokoll konnte nicht angepasst werden: $($_.Exception.Message)"
    }

    try {
        $content = Invoke-RestMethod -Uri $uri -TimeoutSec $TimeoutSeconds -UseBasicParsing
        $text = (@($content) | ForEach-Object { [string]$_ }) -join "`n"

        $match = [regex]::Match($text, '(?m)^\s*1\.8\.0_(\d+)\s*$')
        if (-not $match.Success) {
            Write-Verbose "Keine 1.8-Baseline in $uri gefunden."
            return $null
        }

        $build = [int]$match.Groups[1].Value
        return [pscustomobject]@{
            Version = "1.8.0_$build"
            Build = $build
            Source = $uri
        }
    }
    catch {
        Write-Verbose "Oracle-Baseline nicht abrufbar: $($_.Exception.Message)"
        return $null
    }
    finally {
        if ($null -ne $previousProtocol) {
            try {
                [Net.ServicePointManager]::SecurityProtocol = $previousProtocol
            }
            catch {
                Write-Verbose "TLS-Protokoll konnte nicht zurueckgesetzt werden: $($_.Exception.Message)"
            }
        }
    }
}

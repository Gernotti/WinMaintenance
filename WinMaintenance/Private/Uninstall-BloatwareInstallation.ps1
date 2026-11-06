function Uninstall-BloatwareInstallation {
    <#
    .SYNOPSIS
        Entfernt eine erkannte Bloatware-Installation.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Entfernt genau eine Installation,
        die zuvor von 'Get-BloatwareInstallation' geliefert wurde. Die
        Rueckgabe beschreibt die ausgefuehrte Aktion ('deinstalliert' oder
        'deaktiviert') und eine Meldung fuer das Log.

        Registry: Bevorzugt wird QuietUninstallString, sonst UninstallString.
        MSI-Eintraege werden als 'msiexec /x <GUID> /qn /norestart'
        ausgefuehrt; bei anderen Befehlen wird der hinterlegte Befehl ueber
        'cmd.exe /c' gestartet. Exit-Codes 0, 1605 (bereits entfernt), 3010
        und 1641 (Neustart erforderlich) gelten als Erfolg.

        Appx: 'Remove-AppxPackage' entfernt das Paket des angemeldeten
        Benutzers. Zusaetzlich wird eine vorhandene Bereitstellung
        (Provisioned Package) best effort entfernt, damit das Paket nicht
        fuer neue Benutzer wiederkommt.

        Service: Der Dienst wird gestoppt und auf Starttyp 'Disabled'
        gesetzt. Er wird bewusst nicht geloescht.

    .PARAMETER Installation
        Ein Installationsobjekt aus 'Get-BloatwareInstallation'.

    .EXAMPLE
        Uninstall-BloatwareInstallation -Installation $installation

    .OUTPUTS
        PSCustomObject mit Action und Message.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Installation
    )

    switch ($Installation.Type) {
        'Registry' {
            $command = $Installation.QuietUninstallString
            if ([string]::IsNullOrWhiteSpace($command)) {
                $command = $Installation.UninstallString
            }
            if ([string]::IsNullOrWhiteSpace($command)) {
                throw "Kein Deinstallationsbefehl fuer '$($Installation.DisplayName)' hinterlegt."
            }

            $rebootHint = $false
            if ($command -match '(?i)MsiExec(?:\.exe)?\s+/[IX]\s*(\{[0-9A-Fa-f\-]+\})') {
                $msiExecutable = Join-Path $env:SystemRoot 'System32\msiexec.exe'
                $process = Start-Process -FilePath $msiExecutable `
                    -ArgumentList @('/x', $Matches[1], '/qn', '/norestart') `
                    -Wait -PassThru -WindowStyle Hidden
            }
            else {
                $commandProcessor = Join-Path $env:SystemRoot 'System32\cmd.exe'
                $process = Start-Process -FilePath $commandProcessor `
                    -ArgumentList @('/c', $command) `
                    -Wait -PassThru -WindowStyle Hidden
            }

            $exitCode = $process.ExitCode
            if ($exitCode -eq 3010 -or $exitCode -eq 1641) {
                $rebootHint = $true
            }
            elseif ($exitCode -ne 0 -and $exitCode -ne 1605) {
                throw "Deinstallation von '$($Installation.DisplayName)' fehlgeschlagen (Exit-Code $exitCode)."
            }

            $message = "$($Installation.DisplayName) deinstalliert."
            if ($rebootHint) {
                $message += ' Neustart erforderlich.'
            }

            [pscustomobject]@{
                Action = 'deinstalliert'
                Message = $message
            }
        }
        'Appx' {
            Remove-AppxPackage -Package $Installation.PackageFullName -ErrorAction Stop

            try {
                $provisionedPackages = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop)
                foreach ($provisionedPackage in $provisionedPackages) {
                    if ($provisionedPackage.DisplayName -eq $Installation.PackageName) {
                        Remove-AppxProvisionedPackage -Online -PackageName $provisionedPackage.PackageName -ErrorAction Stop | Out-Null
                    }
                }
            }
            catch {
                # Bereitstellung ist optional: Das Paket ist fuer den aktuellen
                # Benutzer bereits entfernt; ein Fehler hier ist nicht fatal.
                Write-Verbose "Bereitstellung von '$($Installation.PackageName)' konnte nicht entfernt werden: $($_.Exception.Message)"
            }

            [pscustomobject]@{
                Action = 'deinstalliert'
                Message = "$($Installation.DisplayName) deinstalliert."
            }
        }
        'Service' {
            Stop-Service -Name $Installation.ServiceName -Force -ErrorAction Stop
            Set-Service -Name $Installation.ServiceName -StartupType Disabled -ErrorAction Stop

            [pscustomobject]@{
                Action = 'deaktiviert'
                Message = "$($Installation.ServiceName) deaktiviert."
            }
        }
        default {
            throw "Unbekannter Bloatware-Typ '$($Installation.Type)'."
        }
    }
}

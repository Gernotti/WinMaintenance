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
        ausgefuehrt. NVIDIA-Komponenten (RunDll32 + NVI2.DLL) werden direkt
        mit '-silent -n' gestartet; Exit-Code 1 bedeutet dort 'Neustart
        erforderlich'. Bei allen anderen Befehlen wird der hinterlegte Befehl
        ueber 'cmd.exe /c' gestartet; die Befehlszeile wird dabei in ein
        zusaetzliches Paar Anfuehrungszeichen gesetzt, damit cmd.exe mehrere
        gequotete Pfadsegmente nicht zerlegt. Der Programmteil muss unter
        Program Files, Program Files (x86), System32 oder SysWOW64 liegen;
        Skript-Interpreter (cmd.exe, powershell.exe, wscript.exe, ...) werden
        abgelehnt. So kann ein vom Benutzer angelegter HKCU-Eintrag kein
        beliebiges Programm als Administrator starten. Exit-Codes 0, 1605
        (bereits entfernt), 3010 und 1641 (Neustart erforderlich) gelten als
        Erfolg.

        Appx: 'Remove-AppxPackage' entfernt das Paket des angemeldeten
        Benutzers. Mit 'AllUsers = $true' wird es fuer alle Benutzer entfernt.
        Zusaetzlich wird eine vorhandene Bereitstellung (Provisioned Package)
        best effort entfernt, damit das Paket nicht fuer neue Benutzer
        wiederkommt; ein optionaler 'InventoryKey' (XPD-Inventar) wird
        aufgeraeumt.

        Service: Der Dienst wird gestoppt und auf Starttyp 'Disabled'
        gesetzt. Er wird bewusst nicht geloescht.

        Capability: 'Remove-WindowsCapability' entfernt die Windows-Capability
        (Feature on Demand), z. B. WordPad.

        OptionalFeature: 'Disable-WindowsOptionalFeature -NoRestart'
        deaktiviert das Windows-Optionalfeature, z. B. Windows PowerShell 2.0.
        Ein erforderlicher Neustart wird in der Meldung genannt.

        Autostart: Der Run-/RunOnce-Wert wird entfernt. Optional werden
        Policy-Werte aus der Definition gesetzt (z. B. EnableJavaUpdate=0),
        damit der Auto-Updater nicht erneut aktiviert wird. Fehlt der
        Run-Wert bereits, ist das kein Fehler (idempotent).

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
            $rebootExitCodes = @(3010, 1641)
            if ($command -match '(?i)MsiExec(?:\.exe)?\s+/[IX]\s*(\{[0-9A-Fa-f\-]+\})') {
                $msiExecutable = Join-Path $env:SystemRoot 'System32\msiexec.exe'
                $process = Start-Process -FilePath $msiExecutable `
                    -ArgumentList @('/x', $Matches[1], '/qn', '/norestart') `
                    -Wait -PassThru -WindowStyle Hidden
            }
            elseif ($command -match '(?i)^\s*"(?<Exe>[^"]*RunDll32\.exe)"\s+"(?<Dll>[^"]*NVI2\.DLL)"\s*,\s*UninstallPackage\s+(?<Package>\S+)') {
                # NVIDIA NVI2 direkt starten: Der Aufruf ueber cmd.exe wuerde
                # die Befehlszeile mit mehreren gequoteten Pfadsegmenten
                # zerlegen. Ohne '-silent' oeffnet der Deinstaller eine
                # interaktive Oberflaeche; '-n' unterdrueckt einen erzwungenen
                # Neustart. Laut NVIDIA-Dokumentation bedeutet Exit-Code 1
                # 'Erfolg, Neustart erforderlich'.
                $nvidiaExe = $Matches['Exe']
                $nvidiaDll = $Matches['Dll']
                $nvidiaPackage = $Matches['Package']
                if (-not (Test-IsTrustedUninstallPath -Path $nvidiaExe)) {
                    throw "Deinstallation von '$($Installation.DisplayName)' abgebrochen: RunDll32 liegt ausserhalb der erlaubten Verzeichnisse ($nvidiaExe)."
                }
                $process = Start-Process -FilePath $nvidiaExe `
                    -ArgumentList @("`"$nvidiaDll`",UninstallPackage $nvidiaPackage", '-silent', '-n') `
                    -Wait -PassThru -WindowStyle Hidden
                $rebootExitCodes += 1
            }
            else {
                # Die gesamte Befehlszeile in ein zusaetzliches Paar
                # Anfuehrungszeichen setzen. Ohne diese Umschliessung entfernt
                # cmd.exe /c bei mehreren gequoteten Pfadsegmenten das erste
                # und das letzte Anfuehrungszeichen und zerlegt den Befehl.
                # Zuvor den Programmteil pruefen: Ein HKCU-Eintrag darf kein
                # beliebiges Programm aus einem benutzerbeschreibbaren Pfad
                # oder einen Skript-Interpreter starten.
                $commandPath = $null
                if ($command -match '^\s*"([^"]+)"') {
                    $commandPath = $Matches[1]
                }
                elseif ($command -match '^\s*([^\s]+)') {
                    $commandPath = $Matches[1]
                }

                $blockedLaunchers = @('cmd.exe', 'powershell.exe', 'pwsh.exe', 'wscript.exe', 'cscript.exe', 'mshta.exe')
                $launcherName = ''
                if (-not [string]::IsNullOrWhiteSpace($commandPath)) {
                    $launcherName = [IO.Path]::GetFileName($commandPath).ToLowerInvariant()
                }
                if ($blockedLaunchers -contains $launcherName) {
                    throw "Deinstallation von '$($Installation.DisplayName)' abgebrochen: Skript-Interpreter '$launcherName' ist nicht erlaubt."
                }
                if (-not (Test-IsTrustedUninstallPath -Path $commandPath)) {
                    throw "Deinstallation von '$($Installation.DisplayName)' abgebrochen: Befehl liegt ausserhalb der erlaubten Verzeichnisse ($commandPath)."
                }

                $commandProcessor = Join-Path $env:SystemRoot 'System32\cmd.exe'
                $wrappedCommand = '"{0}"' -f $command
                $process = Start-Process -FilePath $commandProcessor `
                    -ArgumentList @('/c', $wrappedCommand) `
                    -Wait -PassThru -WindowStyle Hidden
            }

            $exitCode = $process.ExitCode
            if ($rebootExitCodes -contains $exitCode) {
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
            $allUsers = $false
            if ($Installation.PSObject.Properties['AllUsers']) {
                $allUsers = [bool]$Installation.AllUsers
            }
            if ($allUsers) {
                Remove-AppxPackage -Package $Installation.PackageFullName -AllUsers -ErrorAction Stop
            }
            else {
                Remove-AppxPackage -Package $Installation.PackageFullName -ErrorAction Stop
            }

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

            $inventoryKey = $null
            if ($Installation.PSObject.Properties['InventoryKey']) {
                $inventoryKey = $Installation.InventoryKey
            }
            if (-not [string]::IsNullOrWhiteSpace($inventoryKey) -and (Test-Path -LiteralPath $inventoryKey)) {
                try {
                    Remove-Item -LiteralPath $inventoryKey -Recurse -Force -ErrorAction Stop
                }
                catch {
                    Write-Verbose "XPD-Inventar '$inventoryKey' konnte nicht entfernt werden: $($_.Exception.Message)"
                }
            }

            [pscustomobject]@{
                Action = 'deinstalliert'
                Message = "$($Installation.DisplayName) deinstalliert."
            }
        }
        'Service' {
            $serviceStatus = ''
            if ($Installation.PSObject.Properties['Status']) {
                $serviceStatus = [string]$Installation.Status
            }
            if ($serviceStatus -ne 'Stopped') {
                Stop-Service -Name $Installation.ServiceName -Force -ErrorAction Stop
            }
            Set-Service -Name $Installation.ServiceName -StartupType Disabled -ErrorAction Stop

            [pscustomobject]@{
                Action = 'deaktiviert'
                Message = "$($Installation.ServiceName) deaktiviert."
            }
        }
        'Autostart' {
            $messages = @()

            if (-not [string]::IsNullOrWhiteSpace($Installation.KeyPath) -and
                -not [string]::IsNullOrWhiteSpace($Installation.ValueName)) {
                $existing = Get-ItemProperty -Path $Installation.KeyPath -Name $Installation.ValueName -ErrorAction SilentlyContinue
                if ($null -ne $existing) {
                    Remove-ItemProperty -Path $Installation.KeyPath -Name $Installation.ValueName -ErrorAction Stop
                    $messages += "$($Installation.ValueName) Autostart deaktiviert."
                }
                else {
                    $messages += "$($Installation.ValueName) war bereits nicht mehr als Autostart vorhanden."
                }
            }
            else {
                $messages += 'Autostart-Eintrag war bereits nicht mehr vorhanden.'
            }

            $policy = $null
            if ($Installation.PSObject.Properties['Policy']) {
                $policy = $Installation.Policy
            }
            if ($null -ne $policy) {
                foreach ($policyEntry in @($policy)) {
                    if (-not (Test-Path -LiteralPath $policyEntry.Path)) {
                        New-Item -Path $policyEntry.Path -Force | Out-Null
                    }
                    New-ItemProperty -Path $policyEntry.Path -Name $policyEntry.Name -Value $policyEntry.Value -PropertyType DWord -Force | Out-Null
                    $messages += "$($policyEntry.Name)=$($policyEntry.Value) unter $($policyEntry.Path) gesetzt."
                }
            }

            [pscustomobject]@{
                Action = 'deaktiviert'
                Message = ($messages -join ' ')
            }
        }
        'Capability' {
            $result = Remove-WindowsCapability -Online -Name $Installation.CapabilityName -ErrorAction Stop

            $message = "$($Installation.DisplayName) entfernt."
            if ($null -ne $result -and $result.PSObject.Properties['RestartNeeded'] -and [bool]$result.RestartNeeded) {
                $message += ' Neustart erforderlich.'
            }

            [pscustomobject]@{
                Action = 'deinstalliert'
                Message = $message
            }
        }
        'OptionalFeature' {
            $result = Disable-WindowsOptionalFeature -Online -FeatureName $Installation.FeatureName -NoRestart -ErrorAction Stop

            $message = "$($Installation.DisplayName) deaktiviert."
            if ($null -ne $result -and $result.PSObject.Properties['RestartNeeded'] -and [bool]$result.RestartNeeded) {
                $message += ' Neustart erforderlich.'
            }

            [pscustomobject]@{
                Action = 'deinstalliert'
                Message = $message
            }
        }
        default {
            throw "Unbekannter Bloatware-Typ '$($Installation.Type)'."
        }
    }
}

function Confirm-WslSudoCredential {
    <#
    .SYNOPSIS
        Stellt ein gueltiges sudo-Passwort fuer WSL sicher.

    .DESCRIPTION
        Prueft das gespeicherte sudo-Passwort der WSL-Distribution. Liegt ein
        gespeichertes Passwort vor, prueft Test-WslAptAndSudoPassword in einem
        WSL-Aufruf zugleich die apt-Verfuegbarkeit und das Passwort. Ist kein
        gueltiges Passwort vorhanden, kann der Eintrag nicht entschluesselt
        werden oder ist das Passwort falsch, wird es einmalig abgefragt,
        geprueft und DPAPI-verschluesselt in der gemeinsamen Secrets-Datei
        gespeichert (eine bestehende Datei wird aktualisiert).

        Das Passwort wird nie protokolliert. Ein abgebrochener oder ungueltiger
        Prompt laesst eine vorhandene Datei unveraendert.

        Der Aufruf erfolgt sinnvollerweise direkt nach der Erhoehung, damit die
        Abfrage in derselben UAC-Phase stattfindet.

    .PARAMETER Distribution
        Optionaler Name der WSL-Distribution. Ohne Angabe wird die
        Standarddistribution verwendet.

    .PARAMETER SecretsFile
        Pfad der gemeinsamen Secrets-Datei. Ohne Angabe wird
        WinMaintenance.secrets neben dem aufrufenden Skript verwendet.

    .PARAMETER NoPasswordPrompt
        Fragt kein Passwort ab. Ist kein gueltiges gespeichertes Passwort
        vorhanden, liefert die Funktion Success = $false (Source 'NoPasswordPrompt').
        Fuer den Wartungsschritt nach dem TUI: Die Abfrage ist dort bereits
        erfolgt.

    .EXAMPLE
        $status = Confirm-WslSudoCredential
        $status.Message

    .OUTPUTS
        PSCustomObject mit Success, Source, Distribution und Message.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '',
        Justification = 'SecretsFile ist der Pfad zur DPAPI-verschluesselten Secrets-Datei, kein Klartextpasswort.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string]$Distribution,

        [string]$SecretsFile = $script:MaintenanceSecretsFile,

        [switch]$NoPasswordPrompt
    )

    if ($script:WslSudoPasswordCache) {
        # Der Cache gilt nur fuer die Distribution, gegen die er geprueft
        # wurde; eine andere angefragte Distribution muss neu geprueft werden.
        $cachedDistribution = [string]$script:WslSudoCredentialDistribution
        if ([string]::IsNullOrWhiteSpace($Distribution) -or
            [string]::IsNullOrWhiteSpace($cachedDistribution) -or
            $cachedDistribution -eq $Distribution) {
            return [pscustomobject]@{
                Success = $true
                Source = 'Cache'
                Distribution = if ($cachedDistribution) { $cachedDistribution } else { $Distribution }
                Message = 'sudo-Passwort ist bereits geprueft.'
            }
        }
    }

    $distributions = @(Get-WslDistribution)
    if ($distributions.Count -eq 0) {
        return [pscustomobject]@{
            Success = $false
            Source = 'Unavailable'
            Distribution = $Distribution
            Message = 'WSL nicht verfuegbar oder keine Distribution installiert.'
        }
    }

    if ($Distribution) {
        $target = $distributions | Where-Object { $_.Name -eq $Distribution } | Select-Object -First 1
        if (-not $target) {
            return [pscustomobject]@{
                Success = $false
                Source = 'NotFound'
                Distribution = $Distribution
                Message = "WSL-Distribution '$Distribution' wurde nicht gefunden."
            }
        }
    }
    else {
        $target = $distributions | Where-Object { $_.IsDefault } | Select-Object -First 1
        if (-not $target) {
            $target = $distributions[0]
        }
    }

    $script:WslSudoCredentialDistribution = $target.Name

    $storedPassword = Get-MaintenanceSecret -SecretsFile $SecretsFile -Name 'wsl'
    $aptVerified = $false
    if ($storedPassword) {
        # Ein gemeinsamer WSL-Aufruf prueft apt-Verfuegbarkeit und das
        # gespeicherte sudo-Passwort; ein separater apt-Aufruf entfaellt.
        $combined = Test-WslAptAndSudoPassword -Distribution $target.Name -Password $storedPassword
        if (-not $combined.AptAvailable) {
            return [pscustomobject]@{
                Success = $false
                Source = 'NoApt'
                Distribution = $target.Name
                Message = "WSL-Distribution '$($target.Name)' nutzt kein apt/apt-get."
            }
        }
        $aptVerified = $true
        $script:WslAptDistributionCache[$target.Name] = $true
        if ($combined.Success) {
            $script:WslSudoPasswordCache = $storedPassword
            return [pscustomobject]@{
                Success = $true
                Source = 'Stored'
                Distribution = $target.Name
                Message = "sudo-Passwort aus Datei geprueft ($($target.Name))."
            }
        }
    }

    if (-not $aptVerified -and -not (Test-WslAptDistribution -Name $target.Name)) {
        return [pscustomobject]@{
            Success = $false
            Source = 'NoApt'
            Distribution = $target.Name
            Message = "WSL-Distribution '$($target.Name)' nutzt kein apt/apt-get."
        }
    }

    if ($NoPasswordPrompt) {
        return [pscustomobject]@{
            Success = $false
            Source = 'NoPasswordPrompt'
            Distribution = $target.Name
            Message = 'Kein gespeichertes sudo-Passwort vorhanden.'
        }
    }

    $enteredPassword = $null
    try {
        $enteredPassword = Read-Host -AsSecureString "sudo-Passwort fuer WSL-Distribution '$($target.Name)'"
    }
    catch {
        Write-Verbose "Passwortabfrage abgebrochen: $($_.Exception.Message)"
    }

    if (-not $enteredPassword -or $enteredPassword.Length -eq 0) {
        Write-Warning 'WSL-sudo-Passwort wurde nicht eingegeben - der WSL-Schritt wird uebersprungen.'
        return [pscustomobject]@{
            Success = $false
            Source = 'Cancelled'
            Distribution = $target.Name
            Message = 'sudo-Passwort wurde nicht eingegeben.'
        }
    }

    if (-not (Test-WslSudoPassword -Distribution $target.Name -Password $enteredPassword)) {
        Write-Warning 'Das eingegebene sudo-Passwort ist ungueltig - der WSL-Schritt wird uebersprungen.'
        return [pscustomobject]@{
            Success = $false
            Source = 'Invalid'
            Distribution = $target.Name
            Message = 'Das eingegebene sudo-Passwort ist ungueltig.'
        }
    }

    $null = Set-MaintenanceSecret -SecretsFile $SecretsFile -Name 'wsl' -Password $enteredPassword -Confirm:$false
    $script:WslSudoPasswordCache = $enteredPassword

    return [pscustomobject]@{
        Success = $true
        Source = 'Prompted'
        Distribution = $target.Name
        Message = "sudo-Passwort geprueft und gespeichert ($($target.Name))."
    }
}

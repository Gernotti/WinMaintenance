function Update-JavaHome {
    <#
    .SYNOPSIS
        Zieht JAVA_HOME nach einem JRE-8-Update nach, falls es darauf zeigt.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Vergleicht die aktuell gesetzten
        JAVA_HOME-Werte (Maschine und Benutzer) mit dem JavaHome der alten
        JRE-8-Installation. Nur wenn einer der Werte exakt darauf zeigt, wird
        er auf den neuen Pfad gesetzt; ein anderes JDK (z. B. Temurin) bleibt
        unangetastet.

        Nach dem Setzen wird WM_SETTINGCHANGE gesendet, damit neue Prozesse
        den Wert uebernehmen. Laufende Shells/IDEs behalten bis zum Neustart
        den alten Wert.

        Mit -WhatIf wird nur der geplante Eingriff gemeldet, aber nichts
        geschrieben. Ueber MachineValue/UserValue koennen Testaufrufe die
        Umgebungswerte vorgeben.

    .PARAMETER OldJavaHome
        JavaHome der JRE-8-Installation vor dem Update.

    .PARAMETER NewJavaHome
        JavaHome der JRE-8-Installation nach dem Update.

    .PARAMETER MachineValue
        Vorbelegung fuer den maschinenweiten JAVA_HOME-Wert (nur Tests).

    .PARAMETER UserValue
        Vorbelegung fuer den benutzerweiten JAVA_HOME-Wert (nur Tests).

    .PARAMETER SkipBroadcast
        Unterdrueckt WM_SETTINGCHANGE (nur Tests).

    .EXAMPLE
        Update-JavaHome -OldJavaHome 'C:\Program Files\Java\jre1.8.0_511' -NewJavaHome 'C:\Program Files\Java\jre1.8.0_521'

    .OUTPUTS
        PSCustomObject mit Changed, Planned, Scope, OldValue und NewValue.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string]$OldJavaHome,

        [Parameter(Mandatory = $true)]
        [string]$NewJavaHome,

        [string]$MachineValue = [Environment]::GetEnvironmentVariable('JAVA_HOME', 'Machine'),

        [string]$UserValue = [Environment]::GetEnvironmentVariable('JAVA_HOME', 'User'),

        [switch]$SkipBroadcast
    )

    $normalize = {
        param([string]$Value)
        if ([string]::IsNullOrWhiteSpace($Value)) {
            return $null
        }
        return $Value.Trim().TrimEnd('\', '/')
    }

    $old = & $normalize $OldJavaHome
    $new = & $normalize $NewJavaHome

    $noChange = [pscustomobject]@{
        Changed = $false
        Planned = $false
        Scope = $null
        OldValue = $null
        NewValue = $null
    }

    if ([string]::IsNullOrWhiteSpace($old) -or [string]::IsNullOrWhiteSpace($new)) {
        return $noChange
    }

    $scope = $null
    $current = $null

    $machine = & $normalize $MachineValue
    $user = & $normalize $UserValue

    if (-not [string]::IsNullOrWhiteSpace($machine) -and
        [string]::Equals($machine, $old, [StringComparison]::OrdinalIgnoreCase)) {
        $scope = 'Machine'
        $current = $MachineValue
    }
    elseif (-not [string]::IsNullOrWhiteSpace($user) -and
        [string]::Equals($user, $old, [StringComparison]::OrdinalIgnoreCase)) {
        $scope = 'User'
        $current = $UserValue
    }

    if ($null -eq $scope) {
        return $noChange
    }

    $currentNormalized = & $normalize $current
    if ([string]::Equals($currentNormalized, $new, [StringComparison]::OrdinalIgnoreCase)) {
        return [pscustomobject]@{
            Changed = $false
            Planned = $false
            Scope = $scope
            OldValue = $current
            NewValue = $new
        }
    }

    if (-not $PSCmdlet.ShouldProcess("JAVA_HOME ($scope)", "von '$current' auf '$new' setzen")) {
        return [pscustomobject]@{
            Changed = $false
            Planned = $true
            Scope = $scope
            OldValue = $current
            NewValue = $new
        }
    }

    [Environment]::SetEnvironmentVariable('JAVA_HOME', $new, $scope)

    if (-not $SkipBroadcast) {
        try {
            if (-not ('WinMaintenance.NativeMethods' -as [type])) {
                Add-Type -Namespace WinMaintenance -Name NativeMethods -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
'@
            }

            $broadcastResult = [UIntPtr]::Zero
            [void][WinMaintenance.NativeMethods]::SendMessageTimeout(
                [IntPtr]0xffff,
                0x001A,
                [UIntPtr]::Zero,
                'Environment',
                2,
                5000,
                [ref]$broadcastResult)
        }
        catch {
            Write-Verbose "WM_SETTINGCHANGE konnte nicht gesendet werden: $($_.Exception.Message)"
        }
    }

    return [pscustomobject]@{
        Changed = $true
        Planned = $true
        Scope = $scope
        OldValue = $current
        NewValue = $new
    }
}

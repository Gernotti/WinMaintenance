function Invoke-VirtualBoxManageQuery {
    <#
    .SYNOPSIS
        Ruft VBoxManage auf und liefert Ausgabe, Exit-Code und Fehlertext.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fasst den Aufruf von VBoxManage
        zusammen, wiederholt ihn bei einem Fehlschlag und protokolliert die
        Fehlerausgabe.

        Wiederholt wird, weil VBoxManage direkt nach dem Start des Dienstes
        VBoxSDS vereinzelt mit 'The object is not ready' oder einem
        nicht bereiten COM-Server antwortet; ein zweiter Versuch nach kurzer
        Wartezeit gelingt dann. Ohne Protokollierung bliebe ein wirkungsloses
        VBoxManage unsichtbar (die Ausgabe wurde frueher verworfen).

    .PARAMETER VBoxManagePath
        Vollstaendiger Pfad zu VBoxManage.exe.

    .PARAMETER Arguments
        Argumente fuer VBoxManage, z. B. @('list', 'extpacks').

    .PARAMETER RetryCount
        Anzahl der Versuche insgesamt (Standard 2).

    .PARAMETER RetryDelaySeconds
        Wartezeit zwischen zwei Versuchen in Sekunden (Standard 1).

    .PARAMETER LogPath
        Zieldatei fuer die Fehlerausgabe. Ohne Angabe wird nichts geschrieben.

    .EXAMPLE
        Invoke-VirtualBoxManageQuery -VBoxManagePath 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe' -Arguments @('list', 'extpacks')

    .OUTPUTS
        PSCustomObject mit Success, ExitCode, Output und CommandLine.
    #>
    [CmdletBinding()]
    param(
        [string]$VBoxManagePath,

        [Parameter(Mandatory = $true)]
        [string[]]$Arguments,

        [int]$RetryCount = 2,

        [int]$RetryDelaySeconds = 1,

        [string]$LogPath
    )

    $commandLine = 'VBoxManage ' + ($Arguments -join ' ')
    $result = [pscustomobject]@{
        Success = $false
        ExitCode = $null
        Output = ''
        CommandLine = $commandLine
    }

    if ([string]::IsNullOrWhiteSpace($VBoxManagePath) -or -not (Test-Path -LiteralPath $VBoxManagePath)) {
        return $result
    }

    $attempts = [Math]::Max(1, $RetryCount)
    $exitCode = $null
    $output = ''
    for ($attempt = 1; $attempt -le $attempts; $attempt++) {
        try {
            $output = ((Get-NativeCommandOutput -FilePath $VBoxManagePath -ArgumentList $Arguments) -join [Environment]::NewLine)
            $exitCode = 0
            if (Test-Path -LiteralPath variable:LASTEXITCODE) { $exitCode = $LASTEXITCODE }
        }
        catch {
            $exitCode = -1
            $output = $_.Exception.Message
        }

        if ($exitCode -eq 0) {
            $result.Success = $true
            $result.ExitCode = 0
            $result.Output = $output
            return $result
        }

        if ($attempt -lt $attempts) {
            Start-Sleep -Seconds ([Math]::Max(0, $RetryDelaySeconds))
        }
    }

    $result.ExitCode = $exitCode
    $result.Output = $output

    if (-not [string]::IsNullOrWhiteSpace($LogPath)) {
        $details = @(($output -split "`r?`n") | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 5)
        $text = "$commandLine fehlgeschlagen (Exit-Code $exitCode, $attempts Versuche)"
        if ($details.Count -gt 0) { $text += ": $($details -join ' | ')" }
        $text | Write-MaintenanceLogOutput -LogPath $LogPath | Out-Null
    }

    return $result
}

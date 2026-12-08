function Test-TransientNetworkError {
    <#
    .SYNOPSIS
        Erkennt voruebergehende Netzwerkfehler in einem ErrorRecord.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Trennt Verbindungs- und
        Zeitueberschreitungsfehler von echten Anwendungs- oder HTTP-Fehlern.
        Ein HTTP-Status 4xx (ausser 408/429) gilt nicht als voruebergehend;
        eine fehlende Veröffentlichung oder eine Zugriffsbeschraenkung bleibt
        damit ein echter Fehler. 5xx, Socket-Fehler und Zeitueberschreitungen
        gelten als Netzwerkfehler.

    .PARAMETER ErrorRecord
        Der im catch-Block empfangene ErrorRecord.

    .EXAMPLE
        try { Invoke-RestMethod ... } catch { Test-TransientNetworkError -ErrorRecord $_ }

    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    $chain = New-Object System.Collections.Generic.List[object]
    $exception = $ErrorRecord.Exception
    while ($null -ne $exception) {
        $chain.Add($exception)
        $exception = $exception.InnerException
    }

    # HTTP-Status zuerst auswerten: 4xx ist kein voruebergehender Netzwerkfehler.
    foreach ($item in $chain) {
        $statusCode = $null
        if ($item.PSObject.Properties['StatusCode'] -and $null -ne $item.StatusCode) {
            $statusCode = [int]$item.StatusCode
        }
        elseif ($item.PSObject.Properties['Response'] -and $null -ne $item.Response -and
            $item.Response.PSObject.Properties['StatusCode'] -and $null -ne $item.Response.StatusCode) {
            $statusCode = [int]$item.Response.StatusCode
        }

        if ($null -ne $statusCode -and $statusCode -ge 400 -and $statusCode -lt 500 -and
            $statusCode -ne 408 -and $statusCode -ne 429) {
            return $false
        }
    }

    foreach ($item in $chain) {
        $typeName = $item.GetType().FullName
        if ($typeName -in @(
                'System.Net.WebException',
                'System.Net.Http.HttpRequestException',
                'System.Net.Sockets.SocketException',
                'System.Threading.Tasks.TaskCanceledException',
                'System.TimeoutException')) {
            return $true
        }
    }

    $text = (@($chain | ForEach-Object { [string]$_.Message }) -join ' ') + ' ' + [string]$ErrorRecord
    $patterns = @(
        'Verbindungsversuch',
        'nicht richtig reagiert',
        'Zeit(?:ue|ü)berschreitung',
        'Timeout',
        'timed out',
        'connection attempt failed',
        'actively refused',
        'Verbindung wurde aktiv abgelehnt',
        'could not be resolved',
        'Name or service not known',
        'No such host is known',
        'temporarily unavailable',
        'network is unreachable'
    )
    foreach ($pattern in $patterns) {
        if ($text -match $pattern) {
            return $true
        }
    }

    return $false
}

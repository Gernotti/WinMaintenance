function Save-ArtCraftAsset {
    <#
    .SYNOPSIS
        Laedt ein ArtCraft-Paket mit einem harten Zeitlimit.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Laedt die angegebene Datei ueber
        'System.Net.Http.HttpClient' in die Zieldatei. Das Zeitlimit gilt fuer
        den gesamten Vorgang einschliesslich des Lesens des Antwortinhalts;
        'Invoke-WebRequest -TimeoutSec' deckt bei langsam troepfelnden oder
        haengenden Downloads in Windows PowerShell 5.1 nicht zuverlaessig ab.

        Ein Zeitlimit wird als 'System.Threading.Tasks.TaskCanceledException'
        gemeldet und von 'Test-TransientNetworkError' als voruebergehender
        Netzwerkfehler erkannt. HTTP-Status 4xx (ausser 408/429) bleibt ein
        echter Fehler; 5xx und 408/429 gelten als Netzwerkfehler.

    .PARAMETER Uri
        Quelle des Pakets.

    .PARAMETER OutFile
        Zieldatei. Eine vorhandene Datei wird ueberschrieben.

    .PARAMETER TimeoutSeconds
        Hartes Zeitlimit in Sekunden (Standard 300). Das Limit bleibt unter
        dem 25-Minuten-Watchdog des ArtCraft-Schritts, damit ein haengender
        Download als Warnung endet und nicht den ganzen Schritt abbricht.

    .EXAMPLE
        Save-ArtCraftAsset -Uri 'https://example.invalid/setup.msi' -OutFile 'C:\Temp\setup.msi'

    .OUTPUTS
        Keine. Die Datei liegt nach Erfolg unter 'OutFile'.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Interner Helfer; die aufrufende Wartungsfunktion prueft ShouldProcess.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Uri,

        [Parameter(Mandatory = $true)]
        [string]$OutFile,

        [int]$TimeoutSeconds = 300
    )

    if ($TimeoutSeconds -lt 1) {
        $TimeoutSeconds = 300
    }

    if (-not ('System.Net.Http.HttpClient' -as [type])) {
        Add-Type -AssemblyName System.Net.Http
    }

    $client = New-Object System.Net.Http.HttpClient
    $client.Timeout = [System.Threading.Timeout]::InfiniteTimeSpan
    $cancellation = New-Object System.Threading.CancellationTokenSource
    $cancellation.CancelAfter([TimeSpan]::FromSeconds($TimeoutSeconds))

    $response = $null
    $contentStream = $null
    $fileStream = $null

    try {
        $response = $client.GetAsync(
            [Uri]$Uri,
            [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead,
            $cancellation.Token).GetAwaiter().GetResult()

        $statusCode = [int]$response.StatusCode
        if ($statusCode -lt 200 -or $statusCode -ge 300) {
            $message = "HTTP $statusCode $($response.ReasonPhrase)"
            if ($statusCode -ge 400 -and $statusCode -lt 500 -and $statusCode -ne 408 -and $statusCode -ne 429) {
                throw [System.InvalidOperationException]::new($message)
            }
            throw [System.Net.Http.HttpRequestException]::new($message)
        }

        $contentStream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
        $fileStream = [IO.File]::Create($OutFile)
        $contentStream.CopyToAsync($fileStream, 81920, $cancellation.Token).GetAwaiter().GetResult()
    }
    finally {
        if ($null -ne $fileStream) { $fileStream.Dispose() }
        if ($null -ne $contentStream) { $contentStream.Dispose() }
        if ($null -ne $response) { $response.Dispose() }
        $cancellation.Dispose()
        $client.Dispose()
    }
}

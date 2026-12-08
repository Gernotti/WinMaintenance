function Test-DevCachePrerequisite {
    <#
    .SYNOPSIS
        Prueft eine optionale Voraussetzung fuer eine Cache-Bereinigung.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Manche Cache-Befehle setzen mehr
        voraus als die blosse Existenz des Kommandos. 'dotnet nuget locals'
        gehoert beispielsweise zum .NET SDK; die reine Runtime reicht nicht
        und endet mit 'No .NET SDKs were found'.

    .PARAMETER Name
        Name der Voraussetzung. Derzeit 'DotNetSdk'.

    .EXAMPLE
        Test-DevCachePrerequisite -Name 'DotNetSdk'

    .OUTPUTS
        System.Boolean.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('DotNetSdk')]
        [string]$Name
    )

    switch ($Name) {
        'DotNetSdk' {
            $dotnet = Get-Command -Name 'dotnet' -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($null -eq $dotnet) {
                return $false
            }

            $dotnetCommand = if (-not [string]::IsNullOrWhiteSpace($dotnet.Source)) { $dotnet.Source } else { $dotnet.Name }
            try {
                $sdks = & $dotnetCommand --list-sdks 2>$null
            }
            catch {
                return $false
            }

            return [bool](@($sdks | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count)
        }
    }

    return $true
}

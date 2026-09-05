#Requires -Version 5.1
<#
.SYNOPSIS
    Root-Modul fuer WinMaintenance.

.DESCRIPTION
    Laedt alle Funktionen aus Private\ und Public\ per Dot-Sourcing und
    exportiert ausschliesslich die Public-Funktionen. Die Dateinamen in
    Public\ muessen exakt dem Funktionsnamen entsprechen
    (z. B. Public\Invoke-SfcScan.ps1 -> function Invoke-SfcScan).
#>

Set-StrictMode -Version Latest

$publicPath  = Join-Path -Path $PSScriptRoot -ChildPath 'Public'
$privatePath = Join-Path -Path $PSScriptRoot -ChildPath 'Private'

$private = @(Get-ChildItem -Path $privatePath -Filter '*.ps1' -ErrorAction SilentlyContinue)
$public  = @(Get-ChildItem -Path $publicPath  -Filter '*.ps1' -ErrorAction SilentlyContinue)

foreach ($file in @($private + $public)) {
    try {
        . $file.FullName
    }
    catch {
        Write-Error -Message "Fehler beim Laden von '$($file.FullName)': $($_.Exception.Message)"
    }
}

if ($public.Count -gt 0) {
    Export-ModuleMember -Function $public.BaseName
}

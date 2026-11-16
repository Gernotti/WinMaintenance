function Get-RecycleBinState {
    <#
    .SYNOPSIS
        Ermittelt Anzahl und Groesse der Eintraege im Papierkorb.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Fragt je festem Laufwerk die
        Shell-Schnittstelle 'SHQueryRecycleBin' ab und summiert Anzahl und
        Groesse der Eintraege. Das ist genau die Sicht, die auch
        'Clear-RecycleBin' verwendet.

        Eine eigene Dateisuche unter '<Laufwerk>:\$Recycle.Bin' waere
        ungenau: Verwaiste '$R'- und '$I'-Dateien ohne Shell-Eintrag zaehlen
        mit, obwohl der Papierkorb leer ist. Genau daran scheiterte
        'Clear-RecycleBin' am 16.11.2026 mit 'Das System kann die angegebene
        Datei nicht finden'.

        Nicht lesbare oder nicht erreichbare Laufwerke werden uebersprungen.

    .PARAMETER DriveRoot
        Optionale Liste von Laufwerkswurzeln (z. B. 'C:\'). Ohne Angabe werden
        alle festen Laufwerke verwendet.

    .EXAMPLE
        Get-RecycleBinState

    .OUTPUTS
        PSCustomObject mit ItemCount (Int64) und SizeBytes (Int64).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string[]]$DriveRoot
    )

    if (-not ('WinMaintenance.RecycleBinQuery' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace WinMaintenance
{
    [StructLayout(LayoutKind.Sequential)]
    public struct RecycleBinQueryInfo
    {
        public int cbSize;
        public long i64Size;
        public long i64NumItems;
    }

    public static class RecycleBinQuery
    {
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
        public static extern int SHQueryRecycleBin(string pszRootPath, ref RecycleBinQueryInfo pSHQueryRBInfo);
    }
}
'@
    }

    if (-not $PSBoundParameters.ContainsKey('DriveRoot') -or $null -eq $DriveRoot) {
        $DriveRoot = @(
            [System.IO.DriveInfo]::GetDrives() |
                Where-Object { $_.DriveType -eq [System.IO.DriveType]::Fixed } |
                ForEach-Object { $_.Name }
        )
    }

    $itemCount = [long]0
    $sizeBytes = [long]0
    foreach ($root in $DriveRoot) {
        if ([string]::IsNullOrWhiteSpace($root)) {
            continue
        }

        $info = New-Object -TypeName 'WinMaintenance.RecycleBinQueryInfo'
        $info.cbSize = [System.Runtime.InteropServices.Marshal]::SizeOf([type]'WinMaintenance.RecycleBinQueryInfo')

        try {
            $result = [WinMaintenance.RecycleBinQuery]::SHQueryRecycleBin($root, [ref]$info)
        }
        catch {
            continue
        }
        if ($result -ne 0) {
            continue
        }

        $itemCount += [long]$info.i64NumItems
        $sizeBytes += [long]$info.i64Size
    }

    return [pscustomobject]@{
        ItemCount = $itemCount
        SizeBytes = $sizeBytes
    }
}

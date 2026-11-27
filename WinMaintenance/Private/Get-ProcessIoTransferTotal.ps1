function Get-ProcessIoTransferTotal {
    <#
    .SYNOPSIS
        Liest die kumulierten E/A-Transferzaehler mehrerer Prozesse.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Die Eigenschaften
        'ReadTransferCount' und 'WriteTransferCount' gehoeren nicht zur
        .NET-Klasse System.Diagnostics.Process (weder unter Windows PowerShell
        5.1 noch unter PowerShell 7). Sie stehen nur ueber WMI/CIM im
        'Win32_Process'-Objekt bereit. Die Funktion summiert beide Zaehler je
        Prozess-ID und liefert die Gesamtsumme als Zahl.

        Nicht lesbare oder bereits beendete Prozesse werden uebersprungen; die
        Funktion wirft nicht. Ein Fehler bei einem Prozess verhindert die
        Auswertung der uebrigen nicht.

    .PARAMETER ProcessId
        Prozess-IDs, deren E/A-Zaehler gelesen werden.

    .EXAMPLE
        Get-ProcessIoTransferTotal -ProcessId (Get-Process -Name 'EpicGamesLauncher').Id

    .OUTPUTS
        System.Double mit der Summe aus gelesenen und geschriebenen Bytes.
    #>
    [CmdletBinding()]
    [OutputType([double])]
    param(
        [int[]]$ProcessId = @()
    )

    $total = [double]0
    foreach ($id in $ProcessId) {
        try {
            $cim = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $id" -ErrorAction Stop
            if ($null -ne $cim) {
                $total += [double]$cim.ReadTransferCount
                $total += [double]$cim.WriteTransferCount
            }
        }
        catch {
            # Prozess kann zwischen Abfrage und Zugriff enden.
            Write-Verbose "E/A-Zaehler fuer Prozess $id nicht lesbar: $($_.Exception.Message)"
        }
    }

    return $total
}

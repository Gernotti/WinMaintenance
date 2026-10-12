function Write-MaintenanceEvent {
    <#
    .SYNOPSIS
        Schreibt einen Eintrag ins Windows-EventLog.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Schreibt eine Meldung mit der in der
        Modulkonfiguration hinterlegten Quelle und dem EventLog ins
        Anwendungsprotokoll. Wird von den Wartungsschritten und der
        Schrittsteuerung genutzt.

    .PARAMETER Message
        Der zu protokollierende Text.

    .PARAMETER EventID
        Die EventID des Eintrags (Standard 1000).

    .PARAMETER Type
        Der EventLog-Eintragstyp (Standard Information).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,

        [int]$EventID = 1000,

        [System.Diagnostics.EventLogEntryType]$Type = [System.Diagnostics.EventLogEntryType]::Information
    )

    $writeEventLogParameters = @{
        LogName = $script:MaintenanceEventLog
        Source = $script:MaintenanceEventSource
        EntryType = $Type
        EventId = $EventID
        Message = $Message
    }

    Write-EventLog @writeEventLogParameters
}

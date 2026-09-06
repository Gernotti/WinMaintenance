# Pester-Tests fuer die Hilfsfunktionen des Wartungsskripts Scripts\WinMaintenance.ps1.
# Geschrieben fuer Pester 3.4. Bei Umstieg auf Pester 5 muss die Assertion-Syntax
# auf "Should -Be" angepasst werden.
#
# Die Hilfsfunktionen Write-MaintenanceEvent, Start-Step und End-Step sind im
# Skriptkoerper definiert. Damit sie getestet werden koennen, ohne den Rest des
# Skripts (Systemtools, EventLog- und Registry-Zugriffe) auszufuehren, werden
# ihre Funktionsdefinitionen per Parser (AST) aus der Skriptdatei extrahiert und
# in diesem Testskript nachgestellt.

$repoRoot = Split-Path -Parent $PSScriptRoot
$scriptPath = Join-Path $repoRoot 'Scripts\WinMaintenance.ps1'

# Variablen, auf die sich die Hilfsfunktionen aus dem Skript stuetzen
$script:EventLog = 'Application'
$script:EventSource = 'FullMaintenanceScript'

# Nur die Funktionsdefinitionen aus der Skriptdatei extrahieren (AST-basiert)
$tokenDummy = $null
$errorDummy = $null
$syntaxTree = [System.Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokenDummy, [ref]$errorDummy)

$helperNames = @('Write-MaintenanceEvent', 'Start-Step', 'End-Step')
$helperFilter = {
    param($node)
    ($node -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and
    ($node.Name -in $helperNames)
}
$definitions = @($syntaxTree.FindAll($helperFilter, $true))

if ($definitions.Count -lt $helperNames.Count) {
    throw "Hilfsfunktionen $($helperNames -join ', ') nicht vollstaendig im Skript gefunden."
}

$helperScript = [scriptblock]::Create(($definitions | ForEach-Object { $_.Extent.Text }) -join "`r`n")
. $helperScript

Describe 'Hilfsfunktionen von Scripts\WinMaintenance.ps1' {

    It 'Write-MaintenanceEvent schreibt mit standardmaessigem EventID 1000 als Information' {
        Mock Write-EventLog { }

        Write-MaintenanceEvent -Message 'Standardtestmeldung'

        Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
            $LogName -eq 'Application' -and
            $Source -eq 'FullMaintenanceScript' -and
            $EventId -eq 1000 -and
            $EntryType -eq [System.Diagnostics.EventLogEntryType]::Information -and
            $Message -eq 'Standardtestmeldung'
        }
    }

    It 'Write-MaintenanceEvent setzt explizit EventID und Typ' {
        Mock Write-EventLog { }

        Write-MaintenanceEvent -Message 'Fehlermeldung' -EventID 42 -Type Error

        Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
            $EventId -eq 42 -and
            $EntryType -eq [System.Diagnostics.EventLogEntryType]::Error -and
            $Message -eq 'Fehlermeldung'
        }
    }

    It 'Start-Step liefert eine laufende Stopwatch und loggt EventID 2000' {
        Mock Write-Host { }
        Mock Write-EventLog { }

        $sw = Start-Step 'SFC (erste Runde)'

        ($sw -is [System.Diagnostics.Stopwatch]) | Should Be $true
        $sw.IsRunning | Should Be $true
        Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
            $EventId -eq 2000 -and $Message -eq 'SFC (erste Runde) gestartet.'
        }
    }

    It 'End-Step stoppt die Uhr und loggt EventID 2001 mit der Dauer' {
        Mock Write-Host { }
        Mock Write-EventLog { }

        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        End-Step 'Defragmentierung' $sw

        $sw.IsRunning | Should Be $false
        Assert-MockCalled Write-EventLog -Times 1 -Exactly -ParameterFilter {
            $EventId -eq 2001 -and $Message -like 'Defragmentierung abgeschlossen in *'
        }
    }
}
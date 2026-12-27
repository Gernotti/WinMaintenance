# Pester-Tests fuer die Teil-Exit-Codes der Wartungsschritte.
# Geschrieben fuer Pester 6 (Assertion-Syntax "Should -Be").

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot

    $manifest = Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1'

    Import-Module $manifest -Force
}

BeforeAll {

}

Describe 'New-MaintenanceFailureException' {

    InModuleScope WinMaintenance {

        It 'belegt Bit 1 fuer den ersten Teil' {
            $exception = New-MaintenanceFailureException -Message 'Test' -Part @('a', 'b') -FailedPart @('a')

            $exception.Message | Should -Be 'Test'
            [int]$exception.Data['MaintenanceExitCode'] | Should -Be 1
            (@($exception.Data['MaintenanceFailureParts']) -join ',') | Should -Be 'a'
        }

        It 'fasst mehrere gescheiterte Teile bitorientiert zusammen' {
            $exception = New-MaintenanceFailureException -Message 'Test' -Part @('a', 'b', 'c', 'd') -FailedPart @('a', 'd')

            [int]$exception.Data['MaintenanceExitCode'] | Should -Be 9
            (@($exception.Data['MaintenanceFailureParts']) -join ',') | Should -Be 'a,d'
        }

        It 'belegt ab dem 16. Teil das Sammelbit' {
            $parts = @(1..17 | ForEach-Object { "Teil$_" })
            $exception = New-MaintenanceFailureException -Message 'Test' -Part $parts -FailedPart @('Teil1', 'Teil16', 'Teil17')

            # Teil1 = Bit 1, Teil16/17 = Sammelbit 32768.
            [int]$exception.Data['MaintenanceExitCode'] | Should -Be 32769
        }

        It 'uebernimmt einen fertigen Exit-Code' {
            $exception = New-MaintenanceFailureException -Message 'Test' -ExitCode 5

            [int]$exception.Data['MaintenanceExitCode'] | Should -Be 5
            $exception.Data.Contains('MaintenanceFailureParts') | Should -Be $false
        }

        It 'setzt ohne Teilliste keinen Code' {
            $exception = New-MaintenanceFailureException -Message 'Test'

            $exception.Data.Contains('MaintenanceExitCode') | Should -Be $false
        }
    }
}

Describe 'Get-MaintenanceFailureSummary' {

    InModuleScope WinMaintenance {

        It 'liest die letzte Markerzeile aus dem Text' {
            $marker = Get-MaintenanceFailureMarker
            $text = "Zeile 1`r`n$($marker)erste Meldung`r`n$($marker)letzte Meldung`r`n"

            (Get-MaintenanceFailureSummary -Text $text) | Should -Be 'erste Meldung'
        }

        It 'erkennt den Marker hinter einem Prozesspraefix' {
            $marker = Get-MaintenanceFailureMarker
            $text = "powershell.exe : $($marker)Teilfehler im Benutzerkontext: b`r`nIn C:\...\invoke.ps1:4 Zeichen:1`r`n    + CategoryInfo : NotSpecified: ($($marker)T...utzerkontext: b:String) [], RemoteException`r`n"

            (Get-MaintenanceFailureSummary -Text $text) | Should -Be 'Teilfehler im Benutzerkontext: b'
        }

        It 'liest die Markerzeile aus einer Datei' {
            $marker = Get-MaintenanceFailureMarker
            $path = Join-Path ([IO.Path]::GetTempPath()) ('wmint_marker_' + [guid]::NewGuid().ToString('N') + '.log')
            try {
                [IO.File]::WriteAllText($path, "Ausgabe`r`n$($marker)Dateimeldung`r`n", (New-Object Text.UTF8Encoding $true))

                (Get-MaintenanceFailureSummary -Path $path) | Should -Be 'Dateimeldung'
            }
            finally {
                Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            }
        }

        It 'liefert ohne Marker nichts' {
            (Get-MaintenanceFailureSummary -Text 'nur Ausgabe') | Should -BeNullOrEmpty
            (Get-MaintenanceFailureSummary -Path 'C:\gibt\es\nicht.log') | Should -BeNullOrEmpty
        }
    }
}

Describe 'Get-MaintenanceChildScriptText' {

    InModuleScope WinMaintenance {

        It 'enthaelt Aufruf, Marker und Exit-Code-Uebernahme' {
            $marker = Get-MaintenanceFailureMarker
            $text = Get-MaintenanceChildScriptText -ManifestPath 'C:\Modul\WinMaintenance.psd1' -Call 'Update-CliTool -SkipElevation'
            $manifestPattern = [regex]::Escape("Import-Module 'C:\Modul\WinMaintenance.psd1' -Force")

            $text | Should -Match $manifestPattern
            $text | Should -Match 'Update-CliTool -SkipElevation'
            $text | Should -Match 'MaintenanceExitCode'
            $text.Contains($marker) | Should -Be $true
            $text | Should -Match 'exit 0'
        }

        It 'maskiert Anfuehrungszeichen im Manifestpfad' {
            $text = Get-MaintenanceChildScriptText -ManifestPath "C:\O'Brien\WinMaintenance.psd1" -Call 'Get-Date'
            $pattern = [regex]::Escape("'C:\O''Brien\WinMaintenance.psd1'")

            $text | Should -Match $pattern
        }

        It 'baut die Aufrufzeile aus CommandName und Parameters' {
            $text = Get-MaintenanceChildScriptText -ManifestPath 'C:\Modul\WinMaintenance.psd1' `
                -CommandName 'Clear-TempDirectory' `
                -Parameters @{ SkipElevation = $true; LogPath = 'C:\Logs\l.txt' }

            $text | Should -Match 'Clear-TempDirectory'
            $text | Should -Match '-SkipElevation'
            $text | Should -Match "-LogPath 'C:\\Logs\\l\.txt'"
        }

        It 'setzt den Logpfad des Laufs im Kindprozess' {
            $text = Get-MaintenanceChildScriptText -ManifestPath 'C:\Modul\WinMaintenance.psd1' `
                -CommandName 'Update-CondaPackage' `
                -Parameters @{ LogPath = "C:\O'Brien\l.txt" } `
                -LogPath "C:\O'Brien\l.txt"

            $text | Should -Match ([regex]::Escape("`$script:MaintenanceLogFile = `$Path"))
            $text | Should -Match ([regex]::Escape("'C:\O''Brien\l.txt'"))
        }

        It 'laesst den Logpfad ohne -LogPath unveraendert' {
            $text = Get-MaintenanceChildScriptText -ManifestPath 'C:\Modul\WinMaintenance.psd1' -Call 'Get-Date'

            $text | Should -Not -Match ([regex]::Escape('$script:MaintenanceLogFile'))
        }
    }
}

Describe 'UTF-8-Fehlermeldungen aus dem Watchdog-Kindprozess' {

    It 'schreibt und liest die Standardstroeme im Hauptskript ausdruecklich als UTF-8' {
        $scriptPath = Join-Path (Split-Path -Parent $PSScriptRoot) 'Scripts\WinMaintenance.ps1'
        $scriptText = Get-Content -LiteralPath $scriptPath -Raw

        # Kindprozess: Umlaute wie 'StartMenueCleaner' duerfen nicht in der
        # Konsolen-Codepage (z.B. CP850) ankommen; der Elternprozess liest
        # Standardausgabe und -fehler deshalb ebenfalls als UTF-8.
        $scriptText.Contains('[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding(`$false)') | Should -Be $true
        $scriptText.Contains('$startInfo.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)') | Should -Be $true
        $scriptText.Contains('$startInfo.StandardErrorEncoding = New-Object System.Text.UTF8Encoding($false)') | Should -Be $true

        # Die Umstellung darf erst im catch fuer die Markerzeile erfolgen;
        # frueher wuerden verschachtelte Kindprozesse (benutzereigene Skripte)
        # ihre Ausgabe in einer anderen Codepage schreiben als der
        # Elternprozess erwartet.
        $childStart = $scriptText.IndexOf('$childScript = @"')
        $tryIndex = $scriptText.IndexOf('try {', $childStart)
        $catchIndex = $scriptText.IndexOf('catch {', $tryIndex)
        $childEnd = $scriptText.IndexOf('"@', $catchIndex)
        $childStart | Should -BeGreaterThan 0
        $tryIndex | Should -BeGreaterThan $childStart
        $catchIndex | Should -BeGreaterThan $tryIndex
        $childEnd | Should -BeGreaterThan $catchIndex
        $topPart = $scriptText.Substring($childStart, $tryIndex - $childStart)
        $catchPart = $scriptText.Substring($catchIndex, $childEnd - $catchIndex)
        $topPart.Contains('[Console]::OutputEncoding') | Should -BeFalse
        $catchPart.Contains('[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding(`$false)') | Should -BeTrue
    }

    InModuleScope WinMaintenance {

        It 'liefert Umlaute in der Markerzeile unveraendert' {
            $marker = Get-MaintenanceFailureMarker
            $text = "Ausgabe`r`n$($marker)Benutzereigene Skripts fehlgeschlagen: StartMenüCleaner`r`n"

            (Get-MaintenanceFailureSummary -Text $text) | Should -Be 'Benutzereigene Skripts fehlgeschlagen: StartMenüCleaner'
        }
    }
}

Describe 'Format-MaintenanceChildCall' {

    InModuleScope WinMaintenance {

        It 'quotet Zeichenketten und verdoppelt innere Anfuehrungszeichen' {
            $call = Format-MaintenanceChildCall -CommandName 'Test-Funktion' -Parameters @{ LogPath = "C:\O'Brien\l.txt" }

            $call | Should -Be "Test-Funktion -LogPath 'C:\O''Brien\l.txt'"
        }

        It 'gibt Schalter nur bei $true aus und ueberspringt $null' {
            $call = Format-MaintenanceChildCall -CommandName 'Test-Funktion' -Parameters @{
                Aktiv = $true
                Inaktiv = $false
                Leer = $null
            }

            $call | Should -Be 'Test-Funktion -Aktiv'
        }

        It 'serialisiert Arrays als Aufzaehlung mit einfachen Anfuehrungszeichen' {
            $call = Format-MaintenanceChildCall -CommandName 'Test-Funktion' -Parameters @{ Name = @('a', "b'c") }

            $call | Should -Be "Test-Funktion -Name @('a', 'b''c')"
        }

        It 'gibt Zahlen unveraendert aus' {
            $call = Format-MaintenanceChildCall -CommandName 'Test-Funktion' -Parameters @{ TimeoutMinutes = 30 }

            $call | Should -Be 'Test-Funktion -TimeoutMinutes 30'
        }

        It 'sortiert die Parameter nach Namen' {
            $call = Format-MaintenanceChildCall -CommandName 'Test-Funktion' -Parameters @{ Zebra = 'z'; Alpha = 'a' }

            $call | Should -Be "Test-Funktion -Alpha 'a' -Zebra 'z'"
        }

        It 'ist gegen Kommandozeilen-Einschleusung ueber Parameterwerte gefestigt' {
            $boese = "C:\l.txt'; Remove-Item -Recurse C:\ -Force; '"
            $call = Format-MaintenanceChildCall -CommandName 'Test-Funktion' -Parameters @{ LogPath = $boese }

            # Die Aufrufzeile wird nur geparst, nicht ausgefuehrt. Ein einziger
            # Parameter mit genau dem urspruenglichen Wert belegt, dass das
            # Anfuehrungszeichen im Wert maskiert ist und nichts als Befehl
            # interpretiert werden kann.
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseInput($call, [ref]$null, [ref]$errors)

            $errors.Count | Should -Be 0
            $commandAst = $ast.EndBlock.Statements[0].PipelineElements[0]
            $commandAst.GetCommandName() | Should -Be 'Test-Funktion'
            $commandAst.CommandElements.Count | Should -Be 3
            $commandAst.CommandElements[1].ParameterName | Should -Be 'LogPath'
            $commandAst.CommandElements[2].Value | Should -Be $boese
        }
    }
}

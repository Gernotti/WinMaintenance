function Get-BloatwareDefinition {
    <#
    .SYNOPSIS
        Liefert die zu entfernenden unerwuenschten Programme.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Liefert eine Liste von Bloatware-
        Eintraegen; jede Definition besteht aus Name, Type, Match und
        Description. 'Remove-Bloatware' prueft je Eintrag zuerst, ob er
        installiert ist, und entfernt ihn anschliessend.

        Unterstuetzte Typen:

            Registry  Klassische Win32-Programme. 'Match' enthaelt regulaere
                      Ausdruecke fuer DisplayName in den Uninstall-Schluesseln
                      von HKLM (32/64 Bit) und HKCU. Entfernt wird ueber
                      QuietUninstallString/UninstallString; MSI-Eintraege
                      werden als 'msiexec /x <GUID> /qn /norestart' ausgefuehrt.
            Appx      Store-/UWP-Pakete. 'Match' enthaelt Paketnamen (exakt
                      oder mit Platzhalter). Entfernt wird das Paket des
                      angemeldeten Benutzers; zusaetzlich wird die
                      Bereitstellung (Provisioned Package) best effort
                      entfernt, damit es nicht fuer neue Benutzer
                      wiederkommt. Optional entfernt 'AllUsers = $true' das
                      Paket fuer alle Benutzer (erfordert Erhoehung);
                      optional nennt 'InventoryKey' einen XPD-Inventar-
                      schluessel, der nach dem Entfernen aufgeraeumt wird.
            Service   Windows-Dienste. 'Match' enthaelt Dienstnamen. Der Dienst
                      wird gestoppt und auf Starttyp 'Disabled' gesetzt
                      (deaktiviert, nicht geloescht).
            Autostart Run-/RunOnce-Werte in HKLM (32/64 Bit) und HKCU.
                      'Match' enthaelt regulaere Ausdruecke fuer den Wertnamen
                      oder den Befehl. Der Wert wird entfernt; optional werden
                      Policy-Werte gesetzt (z. B. EnableJavaUpdate=0).
            Capability
                      Windows-Capabilities (Features on Demand), z. B.
                      WordPad. 'Match' enthaelt Capability-Namen. Entfernt
                      wird ueber 'Remove-WindowsCapability'.
            OptionalFeature
                      Windows-Optionalfeatures, z. B. Windows PowerShell 2.0.
                      'Match' enthaelt Feature-Namen. Deaktiviert wird ueber
                      'Disable-WindowsOptionalFeature -NoRestart'.

        Erweiterung: Fuer ein weiteres Programm genuegt ein zusaetzlicher
        Eintrag in der Liste unten. 'Remove-Bloatware' muss dafuer nicht
        angepasst werden. Vorlage:

            [pscustomobject]@{
                Name = 'eindeutiger Name'
                Type = 'Registry' | 'Appx' | 'Service' | 'Autostart' | 'Capability' | 'OptionalFeature'
                Match = @('Muster-oder-Name')
                Description = 'kurze Beschreibung'
            }

        Fuer 'Autostart' kann optional eine Liste von Policy-Werten angegeben
        werden, die beim Deaktivieren gesetzt werden:

            Policy = @(
                [pscustomobject]@{ Path = 'HKLM:\...'; Name = 'EnableJavaUpdate'; Value = 0 }
            )

        Fehlt ein Eintrag auf dem System, wird er ohne Fehler uebersprungen.

        Fuer den Integrationstest ersetzt die Umgebungsvariable
        WINMAINTENANCE_TEST_BLOATWARE die echte Liste durch harmlose
        Testeintraege, die auf keinem System installiert sind. So werden im
        Test keine echten Programme entfernt.

    .EXAMPLE
        Get-BloatwareDefinition

    .OUTPUTS
        PSCustomObject[] mit den Eigenschaften Name, Type, Match und
        Description sowie optional Policy (bei Autostart).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    if ($env:WINMAINTENANCE_TEST_BLOATWARE -eq '1') {
        return @(
            [pscustomobject]@{
                Name = 'Test-Registry-Eintrag'
                Type = 'Registry'
                Match = @('^WinMaintenance-Test-Bloatware$')
                Description = 'Harmloser Testeintrag (nicht installiert)'
            },
            [pscustomobject]@{
                Name = 'Test-Appx-Paket'
                Type = 'Appx'
                Match = @('WinMaintenance.Test.Bloatware')
                Description = 'Harmloses Testpaket (nicht installiert)'
            },
            [pscustomobject]@{
                Name = 'Test-Dienst'
                Type = 'Service'
                Match = @('WinMaintenanceTestBloatware')
                Description = 'Harmloser Testdienst (nicht installiert)'
            },
            [pscustomobject]@{
                Name = 'Test-Autostart-Eintrag'
                Type = 'Autostart'
                Match = @('^WinMaintenanceTestAutostart$')
                Description = 'Harmloser Autostart-Test (nicht vorhanden)'
            }
        )
    }

    @(
        [pscustomobject]@{
            Name = 'NVIDIA App'
            Type = 'Registry'
            Match = @('^NVIDIA App(?:\s+\d[\d.]*)?$')
            Description = 'NVIDIA-App (Nachfolger von GeForce Experience)'
        },
        [pscustomobject]@{
            Name = 'NVIDIA HD-Audiotreiber'
            Type = 'Registry'
            Match = @('^NVIDIA HD-Audiotreiber(?:\s|$)')
            Description = 'NVIDIA-HDMI-Audiotreiber (wird bei Treiberupdates mitinstalliert)'
        },
        [pscustomobject]@{
            Name = 'Game Bar'
            Type = 'Appx'
            Match = @('Microsoft.XboxGamingOverlay')
            Description = 'Xbox Game Bar'
        },
        [pscustomobject]@{
            Name = 'Xbox'
            Type = 'Appx'
            Match = @(
                'Microsoft.GamingApp',
                'Microsoft.Xbox.TCUI',
                'Microsoft.XboxGameOverlay',
                'Microsoft.XboxSpeechToTextOverlay'
            )
            Description = 'Xbox-App und zugehoerige Store-Pakete'
        },
        [pscustomobject]@{
            Name = 'Xbox-Service'
            Type = 'Service'
            Match = @('XboxService')
            Description = 'Xbox-Dienst (wird deaktiviert, nicht geloescht)'
        },
        [pscustomobject]@{
            Name = 'Microsoft Edge fuer Game Bar'
            Type = 'Appx'
            Match = @('Microsoft.Edge.GameAssist')
            Description = 'Edge Game Assist in der Game Bar'
        },
        [pscustomobject]@{
            Name = 'Java Auto Updater (jusched)'
            Type = 'Autostart'
            Match = @('^SunJavaUpdateSched$', 'jusched\.exe')
            Description = 'Java Auto Updater (jusched) - Autostart deaktivieren'
            Policy = @(
                [pscustomobject]@{
                    Path = 'HKLM:\SOFTWARE\WOW6432Node\JavaSoft\Java Update\Policy'
                    Name = 'EnableJavaUpdate'
                    Value = 0
                },
                [pscustomobject]@{
                    Path = 'HKLM:\SOFTWARE\JavaSoft\Java Update\Policy'
                    Name = 'EnableJavaUpdate'
                    Value = 0
                }
            )
        },
        [pscustomobject]@{
            Name = 'JackettService'
            Type = 'Autostart'
            Match = @('^JackettService$', 'JackettService\.exe')
            ServiceName = 'Jackett'
            ServiceImageMatch = 'JackettService\.exe'
            Description = 'JackettService (Dienst Jackett, C:\ProgramData\Jackett\JackettService.exe) - Dienst stoppen und deaktivieren'
        },
        [pscustomobject]@{
            Name = 'Microsoft 365 Companions'
            Type = 'Appx'
            Match = @('Microsoft.M365Companions')
            AllUsers = $true
            InventoryKey = 'HKLM:\SOFTWARE\Microsoft\XPD\Inventory\Microsoft.M365Companions_8wekyb3d8bbwe'
            Description = 'Microsoft 365 Begleit-Apps Calendar, People und Files (Einstellung 16.12.2026)'
        },
        [pscustomobject]@{
            Name = 'Cortana'
            Type = 'Appx'
            Match = @('Microsoft.549981C3F5F10')
            AllUsers = $true
            Description = 'Cortana-App (seit August 2023 deaktiviert)'
        },
        [pscustomobject]@{
            Name = 'Teams (classic)'
            Type = 'Appx'
            Match = @('MicrosoftTeams')
            AllUsers = $true
            Description = 'Microsoft Teams (classic/free); das neue Teams heisst MSTeams und bleibt erhalten'
        },
        [pscustomobject]@{
            Name = 'Teams Machine-Wide Installer'
            Type = 'Registry'
            Match = @('^Teams Machine-Wide Installer(?:\s|$)')
            Description = 'Maschinenweiter Teams-Installer (verteilt Teams classic an neue Benutzer)'
        },
        [pscustomobject]@{
            Name = 'Windows Subsystem for Android'
            Type = 'Appx'
            Match = @('MicrosoftCorporationII.WindowsSubsystemForAndroid')
            AllUsers = $true
            Description = 'WSA (Ende der Unterstuetzung 05.03.2025); entfernt auch Android-Apps'
        },
        [pscustomobject]@{
            Name = 'Amazon Appstore'
            Type = 'Appx'
            Match = @('Amazon.com.AmazonAppstore')
            AllUsers = $true
            Description = 'Amazon Appstore fuer Windows (Ende der Unterstuetzung 05.03.2025)'
        },
        [pscustomobject]@{
            Name = 'Skype'
            Type = 'Appx'
            Match = @('Microsoft.SkypeApp')
            AllUsers = $true
            Description = 'Skype (Dienst am 05.05.2025 eingestellt)'
        },
        [pscustomobject]@{
            Name = 'Xbox Console Companion'
            Type = 'Appx'
            Match = @('Microsoft.XboxApp')
            AllUsers = $true
            Description = 'Alte Xbox Console Companion App (Nachfolger: Xbox-App)'
        },
        [pscustomobject]@{
            Name = 'WordPad'
            Type = 'Capability'
            Match = @('Microsoft.Windows.WordPad~~~~0.0.1.0')
            Description = 'WordPad (ab Windows 11 24H2 nicht mehr enthalten)'
        },
        [pscustomobject]@{
            Name = 'Windows PowerShell 2.0'
            Type = 'OptionalFeature'
            Match = @('MicrosoftWindowsPowerShellV2Root', 'MicrosoftWindowsPowerShellV2')
            Description = 'Windows PowerShell 2.0 (ab August 2025 aus Windows entfernt)'
        }
    )
}

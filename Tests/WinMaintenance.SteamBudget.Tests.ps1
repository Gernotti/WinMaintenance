# Pester-Tests fuer das adaptive Steam-Zeitbudget und die Aktivierung
# pausierter/zurueckgestellter Steam-Downloads.
# Geschrieben fuer Pester 6 ("Should -Be") und beide Engines (5.1 und 7).

BeforeDiscovery {
    $repoRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $repoRoot 'WinMaintenance\WinMaintenance.psd1') -Force
}

Describe 'Get-SteamRemainingDownloadSize' {

    InModuleScope WinMaintenance {

        It 'summiert Restmengen inklusive pausierter und geplanter Updates' {
            $apps = @(
                [pscustomobject]@{ StateFlags = 518; BytesToDownload = 5000000000; BytesDownloaded = 3000000000; AutoUpdateBehavior = 0; ScheduledAutoUpdate = 0 }
                [pscustomobject]@{ StateFlags = 6; BytesToDownload = 2000000000; BytesDownloaded = 0; AutoUpdateBehavior = 0; ScheduledAutoUpdate = 2000000000 }
                [pscustomobject]@{ StateFlags = 4; BytesToDownload = 9000000000; BytesDownloaded = 0; AutoUpdateBehavior = 0 }
                [pscustomobject]@{ StateFlags = 0; BytesToDownload = 1000000000; BytesDownloaded = 0; AutoUpdateBehavior = 0 }
                [pscustomobject]@{ StateFlags = 6; BytesToDownload = 1000000000; BytesDownloaded = 0; AutoUpdateBehavior = 1 }
                [pscustomobject]@{ StateFlags = 6; BytesToDownload = 100; BytesDownloaded = 200; AutoUpdateBehavior = 0 }
            )

            (Get-SteamRemainingDownloadSize -Apps $apps) | Should -Be ([long]4000000000)
        }

        It 'liefert 0 ohne Apps' {
            (Get-SteamRemainingDownloadSize -Apps @()) | Should -Be ([long]0)
        }
    }
}

Describe 'Get-SteamAdaptiveTimeout' {

    InModuleScope WinMaintenance {

        It 'haelt den Standard von 9 Minuten ohne Restdownload' {
            (Get-SteamAdaptiveTimeout -RemainingBytes 0) | Should -Be 9
        }

        It 'ergibt fuer 1,80 GB Restdownload 14 Minuten' {
            (Get-SteamAdaptiveTimeout -RemainingBytes 1804707680) | Should -Be 14
        }

        It 'ergibt fuer 5,39 GB Restdownload 34 Minuten' {
            (Get-SteamAdaptiveTimeout -RemainingBytes 5394830096) | Should -Be 34
        }

        It 'waechst ohne Obergrenze mit der Restmenge' {
            (Get-SteamAdaptiveTimeout -RemainingBytes 10000000000) | Should -Be 54
            (Get-SteamAdaptiveTimeout -RemainingBytes 50000000000) | Should -Be 254
        }

        It 'unterschreitet ein hoeheres Minimum nicht' {
            (Get-SteamAdaptiveTimeout -RemainingBytes 1804707680 -MinimumMinutes 20) | Should -Be 20
        }
    }
}

Describe 'Get-GameLauncherAdaptiveTimeout' {

    InModuleScope WinMaintenance {

        It 'bleibt ohne Steam bei 29 Minuten Standardbudget' {
            Mock Get-SteamInstallation { $null }

            $budget = Get-GameLauncherAdaptiveTimeout -TimeoutMinutes 29

            $budget.BaseTimeoutMinutes | Should -Be 29
            $budget.EffectiveTimeoutMinutes | Should -Be 29
            $budget.ExtraMinutes | Should -Be 0
            $budget.SteamMinutes | Should -Be 9
            $budget.RemainingBytes | Should -Be ([long]0)
        }

        It 'erhoeht Steam auf 14 und das Gesamtbudget auf 34 Minuten bei 1,80 GB' {
            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = 'C:\Steam'; AutoLoginUser = 'tester'; RunningAppID = 0 }
            }
            Mock Get-Process { @() }
            Mock Get-SteamAppState {
                @([pscustomobject]@{ StateFlags = 6; BytesToDownload = 5394830096; BytesDownloaded = 3590122416; AutoUpdateBehavior = 0 })
            }

            $budget = Get-GameLauncherAdaptiveTimeout -TimeoutMinutes 29

            $budget.BaseSteamMinutes | Should -Be 9
            $budget.SteamMinutes | Should -Be 14
            $budget.ExtraMinutes | Should -Be 5
            $budget.EffectiveTimeoutMinutes | Should -Be 34
            $budget.RemainingBytes | Should -Be ([long]1804707680)
            $budget.RemainingGigabytes | Should -Be 1.8
        }

        It 'erhoeht das Budget bei 5,39 GB ohne Obergrenze auf 34 Steam- und 54 Gesamtminuten' {
            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = 'C:\Steam'; AutoLoginUser = 'tester'; RunningAppID = 0 }
            }
            Mock Get-Process { @() }
            Mock Get-SteamAppState {
                @([pscustomobject]@{ StateFlags = 6; BytesToDownload = 5394830096; BytesDownloaded = 0; AutoUpdateBehavior = 0 })
            }

            $budget = Get-GameLauncherAdaptiveTimeout -TimeoutMinutes 29

            $budget.SteamMinutes | Should -Be 34
            $budget.ExtraMinutes | Should -Be 25
            $budget.EffectiveTimeoutMinutes | Should -Be 54
        }

        It 'erweitert nicht bei laufendem Spiel oder laufendem Steam' {
            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = 'C:\Steam'; AutoLoginUser = 'tester'; RunningAppID = 123 }
            }
            Mock Get-SteamAppState { throw 'darf nicht gelesen werden' }
            (Get-GameLauncherAdaptiveTimeout -TimeoutMinutes 29).EffectiveTimeoutMinutes | Should -Be 29

            Mock Get-SteamInstallation {
                [pscustomobject]@{ SteamPath = 'C:\Steam'; AutoLoginUser = 'tester'; RunningAppID = 0 }
            }
            Mock Get-Process { @([pscustomobject]@{ Name = 'steam' }) } -ParameterFilter { $Name -eq 'steam' }
            (Get-GameLauncherAdaptiveTimeout -TimeoutMinutes 29).EffectiveTimeoutMinutes | Should -Be 29
        }

        It 'laesst 0 als deaktivierten Watchdog unveraendert' {
            $budget = Get-GameLauncherAdaptiveTimeout -TimeoutMinutes 0

            $budget.EffectiveTimeoutMinutes | Should -Be 0
            $budget.ExtraMinutes | Should -Be 0
        }
    }
}

Describe 'Enable-SteamPendingDownload' {

    InModuleScope WinMaintenance {

        It 'entfernt Pause-Bit 512 und setzt eine Zukunftsplanung auf 0' {
            $root = Join-Path ([IO.Path]::GetTempPath()) ('wmint_steam_manifest_' + [guid]::NewGuid().ToString('N'))
            $steamApps = Join-Path $root 'steamapps'
            New-Item -ItemType Directory -Path $steamApps -Force | Out-Null
            $manifest = Join-Path $steamApps 'appmanifest_410340.acf'
            $original = @'
"AppState"
{
	"appid"		"410340"
	"name"		"Liftoff"
	"StateFlags"		"518"
	"ScheduledAutoUpdate"		"2000"
	"BytesToDownload"		"6097029"
}
'@
            [IO.File]::WriteAllText($manifest, $original, (New-Object Text.UTF8Encoding $false))
            try {
                $app = [pscustomobject]@{
                    Library = $steamApps; AppId = '410340'; Name = 'Liftoff'
                    StateFlags = 518; ScheduledAutoUpdate = 2000
                }

                $result = Enable-SteamPendingDownload -App $app -Now 1000

                $result.Modified | Should -Be $true
                $result.ClearedPause | Should -Be $true
                $result.ClearedSchedule | Should -Be $true
                $content = [IO.File]::ReadAllText($manifest)
                $content | Should -Match '"StateFlags"\s+"6"'
                $content | Should -Match '"ScheduledAutoUpdate"\s+"0"'
                $content | Should -Match '"BytesToDownload"\s+"6097029"'

                $unchanged = Enable-SteamPendingDownload -App ([pscustomobject]@{
                        Library = $steamApps; AppId = '410340'; Name = 'Liftoff'
                        StateFlags = 6; ScheduledAutoUpdate = 0
                    }) -Now 1000
                $unchanged.Modified | Should -Be $false
            }
            finally {
                Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
            }
        }

        It 'meldet ein fehlendes Manifest ohne Aenderung' {
            $app = [pscustomobject]@{
                Library = Join-Path ([IO.Path]::GetTempPath()) 'gibt-es-nicht'; AppId = '1'
                StateFlags = 518; ScheduledAutoUpdate = 0
            }
            $result = Enable-SteamPendingDownload -App $app -Now 1000
            $result.Modified | Should -Be $false
        }
    }
}

Describe 'Hauptskript: adaptives Spiele-Budget' {

    It 'erhoeht das Watchdog-Budget vor dem Schritt aus der Steam-Restmenge' {
        $repoRoot = Split-Path -Parent $PSScriptRoot
        $scriptText = Get-Content -LiteralPath (Join-Path $repoRoot 'Scripts\WinMaintenance.ps1') -Raw

        $scriptText.Contains('Get-GameLauncherAdaptiveTimeout -TimeoutMinutes $BaseTimeoutMinutes') | Should -Be $true
        $scriptText.Contains('$script:gamesTimeoutMinutes = [int]$gamesBudget.EffectiveTimeoutMinutes') | Should -Be $true
        $scriptText.Contains('Steam-Restdownload') | Should -Be $true
        $scriptText.Contains("'Games' = 29") | Should -Be $true
    }
}

# Hinweis: Diese Einstellungen sind auf PSScriptAnalyzer 1.25 ausgelegt.
# Bei einem Update ist ausdrücklich zu prüfen, ob eine Anpassung der
# Einstellungen erforderlich ist (z. B. neue oder geänderte Regeln).
@{
    Severity = @('Error', 'Warning')
    ExcludeRules = @(
        # Write-Host ist in interaktiven Wartungsskripten bewusst gewollt (farbige Statusausgabe).
        'PSAvoidUsingWriteHost'
    )
    Rules = @{
        PSUseConsistentIndentation = @{
            Enable = $true
            IndentationSize = 4
            Kind = 'space'
        }
        PSUseConsistentWhitespace = @{
            Enable = $true
        }
        PSPlaceOpenBrace = @{
            Enable = $true
            OnSameLine = $true
        }
    }
}

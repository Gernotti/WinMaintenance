@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Write-Host ist in interaktiven Wartungsskripten bewusst gewollt (farbige Statusausgabe).
        'PSAvoidUsingWriteHost'
    )
    Rules        = @{
        PSUseConsistentIndentation = @{
            Enable          = $true
            IndentationSize = 4
            Kind            = 'space'
        }
        PSUseConsistentWhitespace  = @{
            Enable = $true
        }
        PSPlaceOpenBrace           = @{
            Enable     = $true
            OnSameLine = $true
        }
    }
}

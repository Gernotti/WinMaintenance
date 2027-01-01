<#
.SYNOPSIS
    Zeichenbausteine und Bildaufbau der TUI.

.DESCRIPTION
    Wird von 'TUI.ps1' dot-sourced. Enthaelt die Bausteine fuer die Ausgabe
    (Segmente und Zeilen), den Aufbau des sichtbaren Bildes in 'ConvertTo-TuiScreen'
    und das inkrementelle Schreiben in 'Write-TuiScreen'.

    Nur 'Write-TuiScreen' greift auf die Konsole zu. 'ConvertTo-TuiScreen' ist frei
    davon und wird in den Pester-Tests ohne Terminal geprueft; dadurch faellt
    auf, wenn eine Zeile oder eine Unteroption nicht mehr gezeichnet wird.
#>

function New-Seg {
    <#
    .SYNOPSIS
        Erzeugt ein farbiges Textsegment einer TUI-Zeile.

    .EXAMPLE
        New-Seg 'SFC' 'White' $null
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur ein Ausgabeobjekt.')]
    [CmdletBinding()]
    param(
        [string]$Text = '',
        [string]$ForegroundColor = 'White',
        [string]$BackgroundColor,
        [switch]$Underline
    )

    $underlineValue = [bool]$Underline
    $sig = "$ForegroundColor|$BackgroundColor|$Text"
    if ($underlineValue) { $sig += '|underline' }
    return [pscustomobject]@{
        text = $Text
        fg = $ForegroundColor
        bg = $BackgroundColor
        underline = $underlineValue
        sig = $sig
    }
}

function New-Row {
    <#
    .SYNOPSIS
        Erzeugt eine TUI-Zeile aus einem einzelnen Segment.

    .EXAMPLE
        New-Row 'Start der Wartung in 10 Sekunden ...' 'Yellow'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur ein Ausgabeobjekt.')]
    [CmdletBinding()]
    param(
        [string]$Text = '',
        [string]$ForegroundColor = 'White',
        [string]$BackgroundColor
    )

    $seg = New-Seg $Text $ForegroundColor $BackgroundColor
    return [pscustomobject]@{ segments = @($seg); sig = $seg.sig }
}

function New-SegmentRow {
    <#
    .SYNOPSIS
        Erzeugt eine TUI-Zeile aus mehreren Segmenten.

    .EXAMPLE
        New-SegmentRow @((New-Seg ' a '), (New-Seg ' b ' 'Black' 'Cyan'))
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur ein Ausgabeobjekt.')]
    [CmdletBinding()]
    param(
        [object[]]$Segments = @()
    )

    $sig = ($Segments | ForEach-Object { $_.sig }) -join '||'
    return [pscustomobject]@{ segments = @($Segments); sig = $sig }
}

function Split-TuiTextLine {
    <#
    .SYNOPSIS
        Teilt einen Text an Wortgrenzen in Zeilen der angegebenen Breite.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [string]$Text = '',
        [int]$Width = 40
    )

    if ($Width -lt 1) { return @($Text) }
    if ([string]::IsNullOrWhiteSpace($Text)) { return @() }
    $words = @([regex]::Split($Text.Trim(), '\s+') | Where-Object { $_ -ne '' })
    $lines = @()
    $current = ''
    foreach ($word in $words) {
        if ([string]::IsNullOrEmpty($current)) { $current = $word }
        elseif (($current.Length + 1 + $word.Length) -le $Width) { $current = $current + ' ' + $word }
        else {
            $lines += $current
            $current = $word
        }
    }
    if (-not [string]::IsNullOrEmpty($current)) { $lines += $current }
    return $lines
}

function New-TuiWrappedLegendRow {
    <#
    .SYNOPSIS
        Erzeugt die Legendenbox der Detailseite mit vollem Zeilenumbruch.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur Ausgabeobjekte.')]
    [CmdletBinding()]
    param(
        [string[]]$Lines = @(),
        [int]$MaxLength = 119,
        [string]$Bar = ''
    )

    $rows = @()
    $inner = $MaxLength - 2
    if ($inner -lt 20) {
        $rows += New-Row $Bar 'DarkCyan'
        foreach ($line in $Lines) { $rows += New-Row $line 'DarkCyan' }
        $rows += New-Row $Bar 'DarkCyan'
        return $rows
    }
    $wrapped = @()
    foreach ($line in $Lines) {
        foreach ($part in (Split-TuiTextLine -Text $line -Width ($inner - 1))) {
            $wrapped += (' ' + $part)
        }
    }
    if ($wrapped.Count -eq 0) { $wrapped = @('') }
    $rule = '|' + ('=' * $inner) + '|'
    $rows += New-Row $rule 'DarkCyan'
    foreach ($line in $wrapped) {
        $rows += New-Row ('|' + $line.PadRight($inner) + '|') 'DarkCyan'
    }
    $rows += New-Row $rule 'DarkCyan'
    return $rows
}

function Get-TuiDetailOverlayLine {
    <#
    .SYNOPSIS
        Liefert die Textzeilen des Detailblocks (Ende) fuer die rechte Haelfte.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [int]$Width = 60,

        [string]$StepId = '',

        [int]$Index = -1
    )

    if ([string]::IsNullOrWhiteSpace($StepId)) { $StepId = [string]$State.detailStep }
    if ($Index -lt 0) { $Index = [int]$State.detailCursor }
    $descriptor = Get-TuiDetailOptionDescriptor -State $State -StepId $StepId -Index $Index
    if ($null -eq $descriptor) { return @() }

    $boxWidth = [Math]::Max(24, $Width)
    $innerWidth = $boxWidth - 2
    $titlePrefix = '-- Detail: '
    $titleLabel = Limit-TuiText -Text ([string]$descriptor.Label) -MaxLength ([Math]::Max(3, $innerWidth - $titlePrefix.Length - 2))
    $title = $titlePrefix + $titleLabel + ' '
    $dashCount = [Math]::Max(0, $innerWidth - $title.Length)
    $lines = @('+' + $title + ('-' * $dashCount) + '+')

    $labelWidth = 11
    $prefixLength = $labelWidth + 2
    $valueWidth = [Math]::Max(4, $boxWidth - 4 - $prefixLength)
    $parentState = if ($descriptor.StepAvailable) {
        $presentationState = Get-TuiStepPresentationState -State $State -StepId ([string]$descriptor.StepId)
        if ($presentationState -eq 'Full') { 'aktiv' }
        elseif ($presentationState -eq 'Partial') { 'teilweise' }
        else { 'aus' }
    }
    else { 'gesperrt' }
    $fields = @()
    $fields += [pscustomobject]@{ Label = 'Unteroption'; Value = [string]$descriptor.Label }
    $fields += [pscustomobject]@{ Label = 'Hauptpunkt'; Value = ('#' + [string]$descriptor.StepNumber + ' ' + $descriptor.StepName + ' (' + $parentState + ' · ' + $descriptor.TimeoutText + ')') }
    $fields += [pscustomobject]@{ Label = 'Konfig'; Value = [string]$descriptor.ConfigKey }
    $fields += [pscustomobject]@{ Label = 'Status'; Value = [string]$descriptor.StatusText }
    $fields += [pscustomobject]@{ Label = 'Abhängig'; Value = [string]$descriptor.DependencyText }
    $fields += [pscustomobject]@{ Label = 'Typ'; Value = [string]$descriptor.TypeLabel }
    if ($descriptor.Derived -and -not [string]::IsNullOrWhiteSpace([string]$descriptor.AutoHint)) {
        $fields += [pscustomobject]@{ Label = 'Regel'; Value = [string]$descriptor.AutoHint }
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$descriptor.ListFlag)) {
        $entryWord = if ([int]$descriptor.ListCount -eq 1) { 'Eintrag' } else { 'Einträge' }
        $fields += [pscustomobject]@{ Label = 'Liste'; Value = ("$($descriptor.ListCount) $entryWord · EINFÜGEN = bearbeiten") }
    }
    $fields += [pscustomobject]@{ Label = 'Wirkung'; Value = [string]$descriptor.Description }

    foreach ($field in $fields) {
        $label = [string]$field.Label
        $value = [string]$field.Value
        $parts = @(Split-TuiTextLine -Text $value -Width $valueWidth)
        if ($parts.Count -eq 0) { $parts = @('') }
        $first = $true
        foreach ($part in $parts) {
            $prefix = if ($first) { $label.PadRight($labelWidth) + ': ' } else { ' ' * $prefixLength }
            $first = $false
            $line = $part
            if ($line.Length -gt $valueWidth) { $line = $line.Substring(0, $valueWidth) }
            $lines += ('| ' + $prefix + $line.PadRight($valueWidth) + ' |')
        }
    }
    $lines += ('+' + ('-' * $innerWidth) + '+')
    return $lines
}

function ConvertTo-TuiDetailScreen {
    <#
    .SYNOPSIS
        Baut das komplette Bild der Detaileinstellungen-Seite.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [int]$Width = 100,

        [int]$Height = 30,

        [string]$Title = '',

        [int]$CountdownSeconds = -1,

        [switch]$ShowSaved,

        [switch]$ShowCancelled,

        [string]$StatusMessage = '',

        [string]$StatusColor = 'Yellow',

        [string[]]$NoticeLines,

        [switch]$ShowDetailBlock
    )

    $w = [Math]::Max(20, $Width)
    $maxLength = $w - 1
    $bar = '=' * ([Math]::Max(10, $w - 1))
    $rows = @()
    $rows += New-Row $bar 'DarkCyan'
    $rows += New-Row $Title 'Cyan'
    $rows += New-Row $bar 'DarkCyan'

    $stepId = [string]$State.detailStep
    $stepIndex = Find-TuiStepIndex -State $State -Id $stepId
    if ($stepIndex -lt 0) {
        $rows += New-Row '  Keine Detaileinstellungen ausgewaehlt.' 'Yellow'
        return @($rows | ForEach-Object { Limit-TuiRow -Segments $_.segments -MaxLength $maxLength })
    }
    $step = $State.steps[$stepIndex]
    $options = @(Get-TuiDetailOptionList -State $State -StepId $stepId)
    if ($options.Count -eq 0) {
        $rows += New-Row '  Fuer diesen Schritt sind keine Detaileinstellungen hinterlegt.' 'Yellow'
        return @($rows | ForEach-Object { Limit-TuiRow -Segments $_.segments -MaxLength $maxLength })
    }
    $stepAvailable = Test-TuiStepAvailable -State $State -Index $stepIndex
    $presentationState = Get-TuiStepPresentationState -State $State -StepId $stepId
    $stepEffective = ($presentationState -eq 'Full')
    $stepPartial = ($presentationState -eq 'Partial')
    $stepStateText = if ($stepEffective) { '[x] aktiv' }
    elseif ($stepPartial) { '[·] teilweise' }
    elseif ($stepAvailable) { '[ ] aus' }
    else { '[ ] gesperrt' }
    $stepStateColor = if ($stepEffective) { 'Green' }
    elseif ($stepPartial) { 'Yellow' }
    else { 'DarkGray' }

    $rows += New-SegmentRow @(
        (New-Seg '  ' 'White'),
        (New-Seg 'Hauptmenü' 'Cyan'),
        (New-Seg '  >  ' 'DarkGray'),
        (New-Seg ('#' + ($stepIndex + 1) + ' ' + $step.name) 'Yellow'),
        (New-Seg '  >  ' 'DarkGray'),
        (New-Seg 'Detaileinstellungen' 'Cyan')
    )
    $availabilityText = if ($stepAvailable) { 'verfügbar' } else { 'gesperrt' }
    $rows += New-SegmentRow @(
        (New-Seg '  Gruppe: ' 'DarkGray'),
        (New-Seg ([string]$step.group) 'White'),
        (New-Seg '   Hauptpunkt: ' 'DarkGray'),
        (New-Seg $stepStateText $stepStateColor),
        (New-Seg '   Timeout: ' 'DarkGray'),
        (New-Seg $(if ([int]$step.timeout -ne 0) { "$([int]$step.timeout)m" } else { 'kein' }) 'White'),
        (New-Seg '   Verfügbarkeit: ' 'DarkGray'),
        (New-Seg $availabilityText $(if ($stepAvailable) { 'White' } else { 'Yellow' }))
    )
    $rows += New-Row ''

    $leftWidth = [int][Math]::Floor(($maxLength - 3) / 2)
    if ($leftWidth -lt 20) { $leftWidth = [Math]::Max(12, $maxLength - 3 - 8) }
    $rightWidth = [Math]::Max(8, $maxLength - 3 - $leftWidth)
    $overlayWidth = [Math]::Max(20, $maxLength - $leftWidth - 1)
    $labelWidth = [Math]::Max(4, $leftWidth - 13)
    $tableHeaderLeft = ('  # | ' + 'An'.PadRight(4) + ' | ' + 'Unteroption'.PadRight($labelWidth))
    $tableHeaderRight = 'Hinweis / Kontext'
    $rows += New-SegmentRow @(
        (New-Seg $tableHeaderLeft 'Yellow'),
        (New-Seg ' | ' 'Yellow'),
        (New-Seg (Limit-TuiText -Text $tableHeaderRight -MaxLength $rightWidth).PadRight($rightWidth) 'Yellow')
    )

    $noteLines = @()
    $noteWidth = [Math]::Max(10, $maxLength - 2)
    $stepNote = Get-TuiDetailStepNote -StepId $stepId
    if (-not [string]::IsNullOrWhiteSpace($stepNote)) {
        foreach ($part in (Split-TuiTextLine -Text $stepNote -Width $noteWidth)) {
            $noteLines += [pscustomobject]@{ Text = ('  ' + $part); Color = 'DarkGray' }
        }
    }
    foreach ($part in (Split-TuiTextLine -Text 'Bild↓ führt zum nächsten feinkonfigurierbaren Punkt.' -Width $noteWidth)) {
        $noteLines += [pscustomobject]@{ Text = ('  ' + $part); Color = 'Cyan' }
    }
    foreach ($part in (Split-TuiTextLine -Text 'Ende halten blendet rechts den Detailblock zur markierten Unteroption ein.' -Width $noteWidth)) {
        $noteLines += [pscustomobject]@{ Text = ('  ' + $part); Color = 'DarkGray' }
    }

    $noticeRows = @()
    foreach ($noticeLine in @($NoticeLines)) {
        if (-not [string]::IsNullOrWhiteSpace($noticeLine)) { $noticeRows += [string]$noticeLine }
    }

    $statusText = ''
    $statusColor = 'White'
    if (-not [string]::IsNullOrWhiteSpace($StatusMessage)) {
        $statusText = $StatusMessage
        $statusColor = $StatusColor
    }
    elseif ($CountdownSeconds -ge 0) {
        $statusText = "Start der Wartung in {0} Sekunden ..." -f $CountdownSeconds
        $statusColor = 'Yellow'
    }
    elseif ($ShowSaved) {
        $statusText = 'Konfiguration gespeichert (F2).'
        $statusColor = 'Green'
    }
    elseif ($ShowCancelled) {
        $statusText = 'Countdown abgebrochen.'
        $statusColor = 'DarkGray'
    }
    $statusRowCount = if ($statusText -ne '') { 2 } else { 0 }

    $legendKeys = if ([bool]$State.startBlocked) {
        ' Bild↑ = Hauptmenü   Bild↓ = nächster feinkonfigurierbarer Punkt   Enter=Start gesperrt   Esc/C = Abbruch'
    }
    else {
        ' Bild↑ = Hauptmenü   Bild↓ = nächster feinkonfigurierbarer Punkt   Enter=Start   EINFÜGEN=Liste bearbeiten   Esc/C = Abbruch'
    }
    $legendActions = ' ↑/↓ = Auswahl   Leer = Schalten   Ende = Detailblock   F2=Sichern   F5=Standard   J=JSON'
    $legendRows = @(New-TuiWrappedLegendRow -Lines @($legendKeys, $legendActions) -MaxLength $maxLength -Bar $bar)

    $reservedRows = 9 + $noteLines.Count + $noticeRows.Count + $statusRowCount + $legendRows.Count
    $maxAvailableRows = [Math]::Max(1, $Height - $reservedRows)
    $detailCursor = [int]$State.detailCursor
    if ($detailCursor -lt 0 -or $detailCursor -ge $options.Count) { $detailCursor = 0 }

    $visibleCount = [Math]::Min($options.Count, $maxAvailableRows)
    if ($visibleCount -lt 1) { $visibleCount = 1 }
    $maxOverlayAll = 0
    for ($oi = 0; $oi -lt $options.Count; $oi++) {
        $overlayCount = @(Get-TuiDetailOverlayLine -State $State -Width $overlayWidth -StepId $stepId -Index $oi).Count
        if ($overlayCount -gt $maxOverlayAll) { $maxOverlayAll = $overlayCount }
    }
    $tableRowCount = [Math]::Min($maxAvailableRows, [Math]::Max($visibleCount, $maxOverlayAll))
    if ($tableRowCount -lt 1) { $tableRowCount = 1 }
    $windowStart = 0
    if ($options.Count -gt $tableRowCount) {
        $windowStart = [Math]::Min([Math]::Max(0, $detailCursor - [int][Math]::Floor($tableRowCount / 2)), $options.Count - $tableRowCount)
    }
    $overlayLines = @()
    if ($ShowDetailBlock) {
        $overlayLines = @(Get-TuiDetailOverlayLine -State $State -Width $overlayWidth -StepId $stepId -Index $detailCursor)
    }

    for ($rowIndex = 0; $rowIndex -lt $tableRowCount; $rowIndex++) {
        $optionIndex = $windowStart + $rowIndex
        if ($optionIndex -lt $options.Count) {
            $descriptor = $options[$optionIndex]
            $selected = ($optionIndex -eq $detailCursor)
            $mark = if ($descriptor.Effective) { '[x]' } else { '[ ]' }
            $label = Limit-TuiText -Text ([string]$descriptor.Label) -MaxLength $labelWidth
            $leftText = ' ' + ('{0,2}' -f ($optionIndex + 1)) + ' | ' + $mark.PadRight(4) + ' | ' + $label.PadRight($labelWidth)
            if ($selected) {
                $leftSeg = New-Seg $leftText 'Black' 'Cyan'
            }
            else {
                $leftColor = if ($descriptor.Usable) { 'White' } else { 'DarkGray' }
                $leftSeg = New-Seg $leftText $leftColor $null
            }
            if ($ShowDetailBlock -and $rowIndex -lt $overlayLines.Count) {
                $overlayLine = [string]$overlayLines[$rowIndex]
                if ($overlayLine.Length -gt $overlayWidth) { $overlayLine = $overlayLine.Substring(0, $overlayWidth) }
                $overlayColor = if ($overlayLine.StartsWith('+')) { 'Cyan' } else { 'White' }
                $rowSegs = @(
                    $leftSeg,
                    (New-Seg ' ' 'White' $null),
                    (New-Seg $overlayLine.PadRight($overlayWidth) $overlayColor $null)
                )
            }
            else {
                $hintText = Limit-TuiText -Text ([string]$descriptor.Hint) -MaxLength $rightWidth
                $rowSegs = @(
                    $leftSeg,
                    (New-Seg ' | ' 'DarkGray' $null),
                    (New-Seg $hintText.PadRight($rightWidth) 'DarkGray' $null)
                )
            }
            $rows += New-SegmentRow $rowSegs
        }
        else {
            $leftText = ' ' * $leftWidth
            if ($ShowDetailBlock -and $rowIndex -lt $overlayLines.Count) {
                $overlayLine = [string]$overlayLines[$rowIndex]
                if ($overlayLine.Length -gt $overlayWidth) { $overlayLine = $overlayLine.Substring(0, $overlayWidth) }
                $overlayColor = if ($overlayLine.StartsWith('+')) { 'Cyan' } else { 'White' }
                $rows += New-SegmentRow @(
                    (New-Seg $leftText 'White' $null),
                    (New-Seg ' ' 'White' $null),
                    (New-Seg $overlayLine.PadRight($overlayWidth) $overlayColor $null)
                )
            }
            else {
                $rows += New-SegmentRow @(
                    (New-Seg $leftText 'White' $null),
                    (New-Seg ' | ' 'DarkGray' $null),
                    (New-Seg (' ' * $rightWidth) 'DarkGray' $null)
                )
            }
        }
    }

    $rows += New-Row ''
    foreach ($noteLine in $noteLines) {
        $rows += New-Row ([string]$noteLine.Text) ([string]$noteLine.Color)
    }
    $rows += New-Row ''
    foreach ($noticeLine in $noticeRows) {
        $rows += New-Row $noticeLine 'Yellow'
    }
    if ($statusText -ne '') {
        $rows += New-Row $statusText $statusColor
        $rows += New-Row ''
    }
    $rows += $legendRows

    $limited = @()
    foreach ($row in $rows) {
        $limited += Limit-TuiRow -Segments $row.segments -MaxLength $maxLength
    }
    return $limited
}

function ConvertTo-TuiDirectoryEditorScreen {
    <#
    .SYNOPSIS
        Baut das eingeblendete Eingabefenster fuer die Verzeichnisliste.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [int]$Width = 100,

        [int]$Height = 30,

        [string]$Title = ''
    )

    $w = [Math]::Max(20, $Width)
    $maxLength = $w - 1
    $bar = '=' * ([Math]::Max(10, $w - 1))
    $editor = $State.editor
    $lines = @($editor.Lines | ForEach-Object { [string]$_ })
    if ($lines.Count -eq 0) { $lines = @('') }
    $cursorLine = [Math]::Max(0, [Math]::Min([int]$editor.CursorLine, $lines.Count - 1))
    $cursorColumn = [Math]::Max(0, [Math]::Min([int]$editor.CursorColumn, $lines[$cursorLine].Length))
    $errorText = [string]$editor.Error
    # Write-TuiScreen zeichnet hoechstens bis Zeile BufferHeight-2; bei
    # gleicher Fenster- und Pufferhoehe bleiben also Height-1 Zeilen nutzbar.
    # Feste Zeilen: Rahmen/Titel/Hinweise/Kopf/Tabellenrahmen, Zaehler sowie
    # Bedien- und Legendenzeilen = 12 (mit Fehlerzeile 13), dazu eine Zeile
    # Reserve fuer den Abbruch der Ausgabe am Fensterrand.
    $fixedRows = if ([string]::IsNullOrWhiteSpace($errorText)) { 12 } else { 13 }
    $visibleCount = [Math]::Max(1, $Height - $fixedRows - 1)
    $windowStart = 0
    if ($lines.Count -gt $visibleCount) {
        $windowStart = [Math]::Min([Math]::Max(0, $cursorLine - [int][Math]::Floor($visibleCount / 2)), $lines.Count - $visibleCount)
    }

    $isScriptEditor = ([string]$editor.Kind -eq 'UserScriptList')
    $editorTitle = if ($isScriptEditor) { 'Benutzereigene Skripte bearbeiten' } else { 'Benutzerdefinierte Verzeichnisse bearbeiten' }
    $editorInstruction = if ($isScriptEditor) {
        '  Ein Skript pro Zeile: Name | Pfad | Admin (ja/nein) | Parameter (optional).'
    }
    else {
        '  Ein Verzeichnis pro Zeile. F3 schaltet den Modus: samt Inhalt / falls leer.'
    }
    $editorColumnTitle = if ($isScriptEditor) { 'Skript (Name | Pfad | Admin | Parameter)' } else { 'Verzeichnis' }
    $rows = @()
    $rows += New-Row $bar 'DarkCyan'
    $rows += New-Row ($Title + '  >  ' + $editorTitle) 'Cyan'
    $rows += New-Row $bar 'DarkCyan'
    $rows += New-Row ''
    $rows += New-Row $editorInstruction 'Yellow'
    $rows += New-Row ''
    $numberWidth = [Math]::Max(2, ([string]$lines.Count).Length)
    if ($isScriptEditor) {
        $contentWidth = [Math]::Max(8, $maxLength - $numberWidth - 9)
        $rows += New-Row ('  ' + '#'.PadLeft($numberWidth) + ' | ' + $editorColumnTitle) 'Yellow'
        $tableWidth = [Math]::Max(20, $maxLength - 2)
        $borderText = '  +' + ('-' * $numberWidth) + '-+--' + ('-' * [Math]::Max(4, $tableWidth - $numberWidth - 4)) + '+'
        $rows += New-Row $borderText 'DarkCyan'
    }
    else {
        $modeWidth = 11
        $contentWidth = [Math]::Max(8, $maxLength - $numberWidth - $modeWidth - 10)
        $rows += New-Row ('  ' + '#'.PadLeft($numberWidth) + ' | ' + 'Modus'.PadRight($modeWidth) + ' | ' + $editorColumnTitle) 'Yellow'
        $borderText = '  +' + ('-' * $numberWidth) + '-+-' + ('-' * $modeWidth) + '-+-' + ('-' * $contentWidth) + '+'
        $rows += New-Row $borderText 'DarkCyan'
    }
    $emptyOnlyFlags = @()
    if (-not $isScriptEditor -and $editor.ContainsKey('EmptyOnly')) { $emptyOnlyFlags = @($editor.EmptyOnly) }
    for ($rowIndex = 0; $rowIndex -lt $visibleCount; $rowIndex++) {
        $lineIndex = $windowStart + $rowIndex
        if ($lineIndex -ge $lines.Count) {
            if ($isScriptEditor) {
                $rows += New-Row ('  |' + (' ' * $numberWidth) + ' |' + (' ' * $contentWidth) + '|') 'DarkCyan'
            }
            else {
                $rows += New-Row ('  |' + (' ' * $numberWidth) + ' | ' + (' ' * $modeWidth) + ' | ' + (' ' * $contentWidth) + '|') 'DarkCyan'
            }
            continue
        }
        $lineText = $lines[$lineIndex]
        $viewStart = 0
        if ($lineIndex -eq $cursorLine -and $lineText.Length -gt $contentWidth) {
            $viewStart = [Math]::Max(0, [Math]::Min($cursorColumn - [int][Math]::Floor($contentWidth / 2), $lineText.Length - $contentWidth))
        }
        $visibleText = $lineText
        if ($viewStart -gt 0) {
            if ($viewStart -ge $visibleText.Length) { $visibleText = '' }
            else { $visibleText = $visibleText.Substring($viewStart) }
        }
        if ($visibleText.Length -gt $contentWidth) { $visibleText = $visibleText.Substring(0, $contentWidth) }
        if ($isScriptEditor) {
            $leftText = '  |' + ([string]($lineIndex + 1)).PadLeft($numberWidth) + ' | '
        }
        else {
            $emptyOnlyFlag = $false
            if ($lineIndex -lt $emptyOnlyFlags.Count) { $emptyOnlyFlag = [bool]$emptyOnlyFlags[$lineIndex] }
            $modeText = if ($emptyOnlyFlag) { 'falls leer' } else { 'samt Inhalt' }
            $leftText = '  |' + ([string]($lineIndex + 1)).PadLeft($numberWidth) + ' | ' + $modeText.PadRight($modeWidth) + ' | '
        }
        if ($lineIndex -eq $cursorLine) {
            $rows += New-SegmentRow @(
                (New-Seg $leftText 'Black' 'Cyan'),
                (New-Seg $visibleText.PadRight($contentWidth) 'Black' 'Cyan'),
                (New-Seg '|' 'Cyan')
            )
        }
        else {
            $rows += New-SegmentRow @(
                (New-Seg $leftText 'DarkGray'),
                (New-Seg $visibleText.PadRight($contentWidth) 'White'),
                (New-Seg '|' 'DarkCyan')
            )
        }
    }
    $rows += New-Row $borderText 'DarkCyan'

    if (-not [string]::IsNullOrWhiteSpace($errorText)) {
        $rows += New-Row ('  Fehler: ' + $errorText) 'Red'
    }
    $entryWord = if ($lines.Count -eq 1) { 'Zeile' } else { 'Zeilen' }
    $rows += New-Row ("  $($lines.Count) $entryWord · Cursor: Zeile $($cursorLine + 1), Spalte $($cursorColumn + 1)") 'DarkGray'
    $rows += New-Row '  Enter = neue Zeile   Rücktaste/Entf = löschen   Strg+V = aus Zwischenablage einfügen' 'DarkGray'
    if ($isScriptEditor) {
        $rows += New-Row '  F2 = übernehmen   Esc = verwerfen   Pfeile/Pos1/Ende = Cursor' 'Yellow'
    }
    else {
        $rows += New-Row '  F3 = Modus (samt Inhalt / falls leer)   F2 = übernehmen   Esc = verwerfen   Pfeile = Cursor' 'Yellow'
    }
    return @($rows | ForEach-Object { Limit-TuiRow -Segments $_.segments -MaxLength $maxLength })
}

function ConvertTo-TuiScreen {
    <#
    .SYNOPSIS
        Baut das komplette TUI-Bild als Liste von Zeilenobjekten.

    .DESCRIPTION
        Reine Berechnung ohne Konsolenzugriff. Width und Height werden
        uebergeben, damit die Tests mit fester Groesse arbeiten koennen.

        CountdownSeconds kleiner 0 blendet den Countdown aus. Sind JsonLines
        gesetzt, wird statt der Schrittliste die JSON-Vorschau gezeigt.
        NoticeLines sind dauerhafte Hinweiszeilen ueber der Statuszeile
        (z. B. ein ausstehender Neustart).

    .EXAMPLE
        $rows = ConvertTo-TuiScreen -State $state -Width 100 -Height 30 -Title 'Titel'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State,

        [int]$Width = 100,

        [int]$Height = 30,

        [string]$Title = '',

        [int]$CountdownSeconds = -1,

        [switch]$ShowSaved,

        [switch]$ShowCancelled,

        [string]$StatusMessage = '',

        [string]$StatusColor = 'Yellow',

        [string[]]$NoticeLines,

        [string[]]$JsonLines,

        [double]$JsonProgress = 0,

        [switch]$ShowDetailBlock
    )

    $w = [Math]::Max(20, $Width)
    $bar = '=' * ([Math]::Max(10, $w - 1))
    $maxLength = $w - 1

    if ($null -ne $State.editor) {
        return (ConvertTo-TuiDirectoryEditorScreen -State $State -Width $w -Height $Height -Title $Title)
    }

    if ($null -eq $JsonLines -and [string]$State.page -eq 'detail') {
        return (ConvertTo-TuiDetailScreen -State $State -Width $w -Height $Height -Title $Title `
                -CountdownSeconds $CountdownSeconds -ShowSaved:$ShowSaved -ShowCancelled:$ShowCancelled `
                -StatusMessage $StatusMessage -StatusColor $StatusColor -NoticeLines $NoticeLines `
                -ShowDetailBlock:$ShowDetailBlock)
    }

    $rows = @()
    $rows += New-Row $bar 'DarkCyan'
    $rows += New-Row $Title 'Cyan'
    $rows += New-Row $bar 'DarkCyan'

    if ($null -ne $JsonLines) {
        $visible = [Math]::Max(5, $Height - 11)
        $progress = [Math]::Min(1.0, [Math]::Max(0.0, $JsonProgress))
        $maxOffset = [Math]::Max(0, $JsonLines.Count - $visible)
        $offset = [int]($progress * $maxOffset)
        $rows += New-Row ' JSON-Vorschau (scrollt...)' 'DarkCyan'
        for ($li = $offset; $li -lt [Math]::Min($JsonLines.Count, $offset + $visible); $li++) {
            $rows += New-Row $JsonLines[$li] 'DarkGray'
        }
    }
    else {
        # Ueberschriftenzeile (Tab in Legendenfarbe, Details rechtsbuendig)
        $hdrBase = " {0,2} | {1,-5} | {2,-30} | {3,5}       Unteroptionen (" -f '#', 'aktiv', 'Wartungsschritt', 'Timeout'
        $hdrSegs = @(
            (New-Seg $hdrBase 'Yellow'),
            (New-Seg 'Tab' 'DarkCyan'),
            (New-Seg ')' 'Yellow')
        )
        $hdrCurrentLength = $hdrBase.Length + 4
        $detailHeader = 'Details'
        $detailHeaderGap = $maxLength - $hdrCurrentLength - $detailHeader.Length
        if ($detailHeaderGap -gt 0) {
            $hdrSegs += New-Seg (' ' * $detailHeaderGap) 'Yellow'
            $hdrSegs += New-Seg $detailHeader 'Cyan'
        }
        $rows += New-SegmentRow $hdrSegs
        $i = 0
        foreach ($s in $State.steps) {
            $presentationState = Get-TuiStepPresentationState -State $State -StepId ([string]$s.id)
            $effectiveEnabled = ($presentationState -eq 'Full')
            $stepPartial = ($presentationState -eq 'Partial')
            $mark = if ($effectiveEnabled) { ' [x]' } elseif ($stepPartial) { ' [·]' } else { ' [ ]' }
            $to = if ($s.timeout -eq 0) { 'kein' } else { "$($s.timeout)m" }
            $leftPrefix = (" {0,2} | {1,-5} | {2,-30} | " -f ($i + 1), $mark, $s.name)
            $timeoutText = ("{0,5}" -f $to)
            $leftLine = $leftPrefix + $timeoutText
            $watchdogDisabled = [bool]$State.watchdogDisabled
            $rightText = ''
            $isOptRow = $false
            $optOn = $false
            $descriptor = Get-TuiOptionDescriptor -State $State -Index $i
            if ($null -ne $descriptor) {
                $optEffective = [bool]$descriptor.Effective
                $om = if ($optEffective) {
                    if ([bool]$descriptor.Partial) { '[·]' } else { '[x]' }
                }
                else { '[ ]' }
                $rightText = "       $om $($descriptor.Label)"
                $isOptRow = $true
                $optOn = $optEffective
            }
            $leftFg = if ($effectiveEnabled -or $stepPartial) { 'White' } else { 'DarkGray' }
            $rightFg = if ($optOn) { 'White' } else { 'DarkGray' }
            $leftHighlighted = ($State.pane -eq 0 -and $i -eq $State.cursor)
            $rightHighlighted = ($State.pane -eq 1 -and $isOptRow -and $i -eq $State.cursor)
            $segs = @()
            if ($watchdogDisabled) {
                # Zeitlimits sind in diesem Lauf fest: Der Wert wird
                # ausgegraut, die Auswahlhervorhebung bleibt auf dem
                # uebrigen Zeilenteil.
                $prefixFg = if ($leftHighlighted) { 'Black' } else { $leftFg }
                $prefixBg = if ($leftHighlighted) { 'Cyan' } else { $null }
                $segs += New-Seg $leftPrefix $prefixFg $prefixBg
                $segs += New-Seg $timeoutText 'DarkGray' $prefixBg
            }
            elseif ($leftHighlighted) {
                # Linke Auswahl immer exakt auf den Hauptteil begrenzen, damit
                # die Laenge nicht davon abhaengt, ob eine Unteroption existiert.
                $segs += New-Seg $leftLine 'Black' 'Cyan'
            }
            else {
                $segs += New-Seg $leftLine $leftFg $null
            }
            if ($rightText -ne '') {
                if ($rightHighlighted) {
                    $segs += New-Seg $rightText 'Black' 'Cyan'
                }
                else {
                    $segs += New-Seg $rightText $rightFg $null
                }
            }
            if (Test-TuiDetailStep -StepId ([string]$s.id)) {
                $currentRowLength = 0
                foreach ($existingSeg in $segs) { $currentRowLength += $existingSeg.text.Length }
                $targetRowLength = $maxLength - 1
                $markerGap = $targetRowLength - $currentRowLength - 1
                if ($markerGap -lt 1) { $markerGap = 1 }
                $segs += New-Seg (' ' * $markerGap) 'White' $null
                $isSelectedRow = ($i -eq $State.cursor)
                $segs += New-Seg '›' 'Cyan' $null -Underline:$isSelectedRow
            }
            $rows += New-SegmentRow $segs
            $i++
        }
    }

    $rows += New-Row ''
    if (-not $State.elevationAvailable) {
        $rows += New-Row 'Ohne UAC (Admin-Freigabe) sind manche Wartungsschritte nicht zugänglich.' 'Yellow'
    }
    # Dauerhafte Hinweise (z. B. ausstehender Neustart) stehen ueber der
    # Statuszeile und bleiben waehrend der gesamten Auswahl sichtbar.
    foreach ($noticeLine in @($NoticeLines)) {
        if (-not [string]::IsNullOrWhiteSpace($noticeLine)) {
            $rows += New-Row $noticeLine 'Yellow'
        }
    }
    $statusText = ''
    $statusColor = 'White'
    if (-not [string]::IsNullOrWhiteSpace($StatusMessage)) {
        $statusText = $StatusMessage
        $statusColor = $StatusColor
    }
    elseif ($CountdownSeconds -ge 0) {
        $statusText = "Start der Wartung in {0} Sekunden ..." -f $CountdownSeconds
        $statusColor = 'Yellow'
    }
    elseif ($ShowSaved) {
        $statusText = 'Konfiguration gespeichert (F2).'
        $statusColor = 'Green'
    }
    elseif ($ShowCancelled) {
        $statusText = 'Countdown abgebrochen.'
        $statusColor = 'DarkGray'
    }

    # Ohne Meldung bleibt es bei einer Leerzeile, damit die abschliessende
    # Legendenzeile im Fenster Platz hat.
    if ($statusText -ne '') {
        $rows += New-Row $statusText $statusColor
        $rows += New-Row ''
    }
    # Keine Zeile darf breiter als das Fenster werden (kein Umbruch).
    $maxLength = $w - 1

    # Legende der Normalansicht als Rahmen. Beide senkrechten Begrenzungen
    # stehen links und rechts am Fensterrand; alle Zeilen enden damit in
    # derselben Spalte. Passt der vollstaendige Text nicht in eine Zeile, wird
    # er an der Tastengruppe geteilt, damit kein Hinweis (etwa
    # 'J=JSON-Vorschau') abgeschnitten wird. Bei sehr schmalen Fenstern
    # entfaellt der Rahmen, damit die Begrenzung nicht in die Kuerzung laeuft.
    $legendKeys = if ([bool]$State.startBlocked) {
        ' Enter=Start gesperrt Esc/C=Abbruch F2=Sichern F5=Standard'
    }
    else {
        ' Enter=Start Esc/C=Abbruch F2=Sichern F5=Standard'
    }
    $timeoutLegend = ', ←/→ = Timeout'
    if ([bool]$State.watchdogDisabled) {
        # Keine Timeout-Bearbeitung in diesem Lauf: Der Hinweis wird durch
        # gleich viele Leerzeichen ersetzt, damit das Layout unveraendert bleibt.
        $timeoutLegend = ' ' * $timeoutLegend.Length
    }
    $legendActions = ' ↑/↓/Tab + Leer = Auswahl' + $timeoutLegend + ' | J=JSON-Vorschau | Bild↓=Detaileinstellungen'
    $legendInner = $maxLength - 2
    $legendBox = $legendInner -ge [Math]::Max($legendKeys.Length, $legendActions.Length)

    if ($legendBox) {
        $legendRule = '|' + ('=' * $legendInner) + '|'
        $rows += New-Row $legendRule 'DarkCyan'
        if (($legendKeys.Length + 2 + $legendActions.Length) -le $legendInner) {
            $rows += New-Row ('|' + ($legendKeys + ' |' + $legendActions).PadRight($legendInner) + '|') 'DarkCyan'
        }
        else {
            $rows += New-Row ('|' + $legendKeys.PadRight($legendInner) + '|') 'DarkCyan'
            $rows += New-Row ('|' + $legendActions.PadRight($legendInner) + '|') 'DarkCyan'
        }
        $rows += New-Row $legendRule 'DarkCyan'
    }
    else {
        $rows += New-Row $bar 'DarkCyan'
        if (($legendKeys.Length + 2 + $legendActions.Length) -le $maxLength) {
            $rows += New-Row ($legendKeys + ' |' + $legendActions) 'DarkCyan'
        }
        else {
            $rows += New-Row $legendKeys 'DarkCyan'
            $rows += New-Row $legendActions 'DarkCyan'
        }
        $rows += New-Row $bar 'DarkCyan'
    }
    $begrenzt = @()
    foreach ($row in $rows) {
        $begrenzt += Limit-TuiRow -Segments $row.segments -MaxLength $maxLength
    }

    return $begrenzt
}

function Limit-TuiText {
    <#
    .SYNOPSIS
        Kuerzt einen Text auf die angegebene Laenge.

    .DESCRIPTION
        Laengere Texte werden mit '...' abgeschnitten. So kann keine Zeile
        breiter als das Konsolenfenster werden und umbrechen; ein Umbruch
        wuerde das inkrementelle Neuzeichnen durcheinanderbringen.

    .EXAMPLE
        Limit-TuiText -Text 'Store-fremde Apps' -MaxLength 10
    #>
    [CmdletBinding()]
    param(
        [string]$Text = '',

        [int]$MaxLength = 0
    )

    if ($MaxLength -le 0) { return '' }
    if ($Text.Length -le $MaxLength) { return $Text }
    if ($MaxLength -le 3) { return $Text.Substring(0, $MaxLength) }
    return $Text.Substring(0, $MaxLength - 3) + '...'
}

function Limit-TuiRow {
    <#
    .SYNOPSIS
        Begrenzt eine TUI-Zeile auf die angegebene Breite.

    .EXAMPLE
        $row = Limit-TuiRow -Segments $segs -MaxLength 79
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Erzeugt nur ein Ausgabeobjekt.')]
    [CmdletBinding()]
    param(
        [object[]]$Segments = @(),

        [int]$MaxLength = 0
    )

    $gekuerzt = @()
    $rest = [Math]::Max(0, $MaxLength)
    foreach ($seg in $Segments) {
        if ($rest -le 0) { break }
        $text = Limit-TuiText -Text $seg.text -MaxLength $rest
        if ($text.Length -eq 0) { continue }
        $gekuerzt += New-Seg $text $seg.fg $seg.bg -Underline:([bool]$seg.underline)
        $rest -= $text.Length
    }
    return New-SegmentRow $gekuerzt
}

function Get-TuiConsoleSize {
    <#
    .SYNOPSIS
        Liest Breite und Hoehe des Konsolenfensters mit Rueckfallwerten.

    .EXAMPLE
        $size = Get-TuiConsoleSize
    #>
    [CmdletBinding()]
    param(
        [int]$DefaultWidth = 100,
        [int]$DefaultHeight = 30
    )

    try {
        $width = [Console]::WindowWidth
        $height = [Console]::WindowHeight
    }
    catch {
        return [pscustomobject]@{ Width = $DefaultWidth; Height = $DefaultHeight }
    }
    if ($width -le 0) { $width = $DefaultWidth }
    if ($height -le 0) { $height = $DefaultHeight }
    return [pscustomobject]@{ Width = $width; Height = $height }
}

function Write-TuiScreen {
    <#
    .SYNOPSIS
        Schreibt die Zeilen inkrementell auf die Konsole.

    .DESCRIPTION
        Es werden nur Zeilen neu geschrieben, deren Signatur sich geaendert
        hat. Kuerzere Bilder loeschen die ueberzaehligen Zeilen.

    .EXAMPLE
        Write-TuiScreen -Rows (ConvertTo-TuiScreen -State $state)
    #>
    [CmdletBinding()]
    param(
        [object[]]$Rows = @()
    )

    $size = Get-TuiConsoleSize
    $w = $size.Width
    $prev = @($script:prevRows)
    $bufferHeight = 0
    try { $bufferHeight = [Console]::BufferHeight } catch { $bufferHeight = 0 }
    if ($bufferHeight -le 0) { $bufferHeight = [Math]::Max($prev.Count, $Rows.Count) + 1 }

    $max = [Math]::Min($bufferHeight - 1, [Math]::Max($prev.Count, $Rows.Count))
    for ($i = 0; $i -lt $max; $i++) {
        if ($i -ge $Rows.Count) {
            # Ueberzaehlige Zeile des vorherigen Bildes leeren
            [Console]::SetCursorPosition(0, $i)
            Write-Host (' ' * ($w - 1)) -NoNewline
        }
        else {
            $row = $Rows[$i]
            $oldSig = if ($i -lt $prev.Count) { $prev[$i].sig } else { '' }
            if ($row.sig -ne $oldSig) {
                [Console]::SetCursorPosition(0, $i)
                $col = 0
                foreach ($seg in $row.segments) {
                    $segmentText = [string]$seg.text
                    if ($seg.PSObject.Properties['underline'] -and [bool]$seg.underline) {
                        # Unterstreichung nur fuer den markierten Linkmarker;
                        # je nach Terminal wird die ANSI-Sequenz direkt
                        # ausgegeben oder bleibt wirkungslos.
                        $segmentText = [char]27 + '[4m' + $segmentText + [char]27 + '[24m'
                    }
                    if ($seg.bg) {
                        Write-Host $segmentText -ForegroundColor $seg.fg -BackgroundColor $seg.bg -NoNewline
                    }
                    else {
                        Write-Host $segmentText -ForegroundColor $seg.fg -NoNewline
                    }
                    $col += $seg.text.Length
                }
                if ($col -lt ($w - 1)) { Write-Host (' ' * ($w - 1 - $col)) -NoNewline }
            }
        }
    }
    $script:prevRows = $Rows
}

function Initialize-TuiWindowType {
    <#
    .SYNOPSIS
        Stellt die Win32-Aufrufe fuer das TUI-Konsolenfenster bereit.

    .DESCRIPTION
        Laedt bei Bedarf den Typ 'WinMaintenance.TuiWindow' mit den
        user32-/kernel32-Aufrufen. Die beiden Fensterfunktionen
        (Set-TuiWindowActive, Test-TuiWindowActive) teilen sich diesen Typ;
        ein zweiter Add-Type-Aufruf wuerde fehlschlagen.

    .EXAMPLE
        Initialize-TuiWindowType
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Definiert nur einen Typ im Prozess, keine Systemaenderung.')]
    [CmdletBinding()]
    param()

    if ('WinMaintenance.TuiWindow' -as [type]) { return }

    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

namespace WinMaintenance {
    public static class TuiWindow {
        [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
        [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, IntPtr processId);
        [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
        [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
        [DllImport("user32.dll")] public static extern void SwitchToThisWindow(IntPtr hWnd, bool fAltTab);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, System.Text.StringBuilder lpString, int nMaxCount);

        public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
        [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

        // Sucht ein sichtbares Fenster mit exakt diesem Titel. FindWindow
        // vergleicht den intern gespeicherten Fensternamen und findet das
        // Fenster von Windows Terminal nicht zuverlaessig, weil dessen Titel
        // dynamisch aus dem aktiven Tab kommt. EnumWindows mit GetWindowText
        // liefert den aktuellen Text.
        public static IntPtr FindVisibleWindowByTitle(string title) {
            IntPtr found = IntPtr.Zero;
            EnumWindows(delegate(IntPtr hWnd, IntPtr lParam) {
                if (!IsWindowVisible(hWnd)) { return true; }
                System.Text.StringBuilder sb = new System.Text.StringBuilder(512);
                GetWindowText(hWnd, sb, sb.Capacity);
                if (string.Equals(sb.ToString(), title, StringComparison.Ordinal)) {
                    found = hWnd;
                    return false;
                }
                return true;
            }, IntPtr.Zero);
            return found;
        }
    }
}
"@
}

function Get-TuiHostWindow {
    <#
    .SYNOPSIS
        Liefert das sichtbare Fenster, das die TUI-Konsole anzeigt.

    .DESCRIPTION
        Bei einer klassischen Konsole (conhost) ist das Konsolenfenster selbst
        das sichtbare Fenster. Laeuft die Konsole in einer Pseudokonsole
        (Windows Terminal, 'PseudoConsoleWindow'), liefert GetConsoleWindow nur
        ein verstecktes Hilfsfenster; das sichtbare Fenster gehoert dem
        Terminal-Host und traegt den Konsolentitel. Die Funktion sucht es
        ueber diesen Titel (EnumWindows, weil FindWindow den dynamischen Titel
        von Windows Terminal nicht zuverlaessig findet) und faellt sonst auf
        das Konsolenfenster zurueck.

        Die TUI setzt vorher einen eindeutigen Fenstertitel
        ('WinMaintenance v<Version>'), damit die Suche nicht auf ein anderes
        Fenster mit demselben Standardtitel trifft.

    .EXAMPLE
        Get-TuiHostWindow

    .OUTPUTS
        System.IntPtr - Fensterhandle oder [IntPtr]::Zero ohne Konsolenfenster.
    #>
    [CmdletBinding()]
    [OutputType([IntPtr])]
    param()

    Initialize-TuiWindowType

    $consoleWindow = [WinMaintenance.TuiWindow]::GetConsoleWindow()
    if ($consoleWindow -eq [IntPtr]::Zero) { return $consoleWindow }

    try {
        $title = [Console]::Title
    }
    catch {
        return $consoleWindow
    }

    if ([string]::IsNullOrWhiteSpace($title)) { return $consoleWindow }

    $hostWindow = [WinMaintenance.TuiWindow]::FindVisibleWindowByTitle($title)
    if ($hostWindow -ne [IntPtr]::Zero) { return $hostWindow }

    return $consoleWindow
}

function Set-TuiWindowActive {
    <#
    .SYNOPSIS
        Holt das Fenster der TUI in den Vordergrund.

    .DESCRIPTION
        Ein per UAC oder aus einem Skript gestartetes Konsolenfenster erhaelt
        nicht immer den Tastaturfokus. Die Funktion aktiviert das
        Konsolenfenster (SetForegroundWindow mit AttachThreadInput), damit
        Cursor-, Leertaste und Enter sofort ankommen. Ein minimiertes Fenster
        wird vorher wiederhergestellt.

        Verweigert Windows den Wechsel (das Fenster wurde gerade erst erzeugt
        oder der Aufrufer ist nicht im Vordergrund), folgt
        'SwitchToThisWindow' als Rueckfall. Damit kommt das TUI-Fenster auch
        nach dem ersten Bild zuverlaessig nach vorn; ein Tastendruck beendet
        den Countdown, ohne dass der Nutzer erst mit der Maus das Fenster
        aktivieren muss.

        Ob der Fokus tatsaechlich angekommen ist, prueft Test-TuiWindowActive.
        Ist das Fenster nicht sichtbar (z. B. eine versteckte Pseudokonsole),
        bleibt es unveraendert.

    .EXAMPLE
        Set-TuiWindowActive
    #>
    # Setzt nur den Fensterfokus, keine Systemaenderung.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Setzt nur den Fensterfokus, keine Systemaenderung.')]
    [CmdletBinding()]
    param()

    try {
        Initialize-TuiWindowType

        # Bei einer Pseudokonsole (Windows Terminal) ist das sichtbare Fenster
        # der Terminal-Host, nicht das Hilfsfenster von GetConsoleWindow.
        $windowHandle = Get-TuiHostWindow
        if ($windowHandle -eq [IntPtr]::Zero) { return }
        if (-not [WinMaintenance.TuiWindow]::IsWindowVisible($windowHandle)) { return }

        # Minimiertes Fenster wiederherstellen, danach den Fokus erzwingen.
        [void][WinMaintenance.TuiWindow]::ShowWindow($windowHandle, 9)

        $foregroundWindow = [WinMaintenance.TuiWindow]::GetForegroundWindow()
        $foregroundThread = [WinMaintenance.TuiWindow]::GetWindowThreadProcessId($foregroundWindow, [IntPtr]::Zero)
        $currentThread = [WinMaintenance.TuiWindow]::GetCurrentThreadId()

        $attached = $false
        if ($foregroundThread -ne 0 -and $foregroundThread -ne $currentThread) {
            $attached = [WinMaintenance.TuiWindow]::AttachThreadInput($currentThread, $foregroundThread, $true)
        }

        # BringWindowToTop und SetWindowPos ergaenzen SetForegroundWindow:
        # Windows verweigert den Fokuswechsel sonst gelegentlich, wenn das
        # Fenster gerade erst erzeugt wurde oder der Aufrufer nicht im
        # Vordergrund ist.
        [void][WinMaintenance.TuiWindow]::BringWindowToTop($windowHandle)
        [void][WinMaintenance.TuiWindow]::SetWindowPos($windowHandle, [IntPtr]::Zero, 0, 0, 0, 0, 0x0043)
        [void][WinMaintenance.TuiWindow]::SetForegroundWindow($windowHandle)

        if ($attached) {
            [void][WinMaintenance.TuiWindow]::AttachThreadInput($currentThread, $foregroundThread, $false)
        }

        # Letzter Rueckfall: SwitchToThisWindow ist an die Vordergrund-Sperre
        # von Windows nicht gebunden und wirkt auch bei einem frisch
        # erzeugten Fenster.
        if ([WinMaintenance.TuiWindow]::GetForegroundWindow() -ne $windowHandle) {
            [WinMaintenance.TuiWindow]::SwitchToThisWindow($windowHandle, $true)
        }
    }
    catch {
        Write-Verbose "Fenster konnte nicht in den Vordergrund geholt werden: $($_.Exception.Message)"
    }
}

function Test-TuiWindowActive {
    <#
    .SYNOPSIS
        Prueft, ob das TUI-Konsolenfenster das aktive Fenster ist.

    .DESCRIPTION
        Liefert $true, wenn das Konsolenfenster den Vordergrund besitzt. Auch
        ohne eigenes sichtbares Fenster (Pseudokonsole von Windows Terminal,
        umgeleitete Ausgabe) ist das Ergebnis $true: Dort kommen die Tasten
        ueber das Terminal an, und es gibt nichts zu aktivieren. Im Zweifel
        (Fehler beim Abfragen) meldet die Funktion $true, damit die TUI nicht
        dauerhaft den Fokus anfordert.

    .EXAMPLE
        Test-TuiWindowActive
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    try {
        Initialize-TuiWindowType

        $windowHandle = Get-TuiHostWindow
        if ($windowHandle -eq [IntPtr]::Zero) { return $true }
        if (-not [WinMaintenance.TuiWindow]::IsWindowVisible($windowHandle)) { return $true }

        return ([WinMaintenance.TuiWindow]::GetForegroundWindow() -eq $windowHandle)
    }
    catch {
        Write-Verbose "Fensterfokus nicht abfragbar: $($_.Exception.Message)"
        return $true
    }
}

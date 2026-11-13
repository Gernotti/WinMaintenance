<#
.SYNOPSIS
    TUI-Mockup J - verfeinerte Variante I (Countdown, Hold-JSON, Enter=Start).
.DESCRIPTION
    - Normalansicht: Auswahlmenue. Cursor hoch/runter, Leertaste toggle, Links/Rechts Timeout +/-.
    - Enter: Konfiguration speichern + Wartung starten.
    - Esc: abbrechen (kein Speichern, kein Start).
    - F2: nur speichern.
    - F5: Standardwerte wiederherstellen.
    - 'J' (gehalten): JSON-Vorschau einblenden und ueber 5 s zum Ende scrollen.
    - Solange keine Taste gedrueckt: Countdown 'Start der Wartung in ... Sekunden' (10 s).
    - Inkrementelles Neuzeichnen: nur geaenderte Zeilen werden aktualisiert.
#>
param(
    [string]$ConfigPath,
    [switch]$WslPasswordRequired
)
if (-not $ConfigPath) { $ConfigPath = Join-Path $PSScriptRoot 'WinMaintenance.mock.json' }

$defaultSteps = @(
    @{ id='DiskCleanup'; name='Datentraegerbereinigung'; group='Reparatur'; enabled=$true; timeout=7 },
    @{ id='Sfc1'; name='SFC'; group='Reparatur'; enabled=$true; timeout=4 },
    @{ id='Dism'; name='DISM RestoreHealth'; group='Reparatur'; enabled=$true; timeout=16 },
    @{ id='Sfc2'; name='SFC (zweiter Durchlauf)'; group='Reparatur'; enabled=$true; timeout=4 },
    @{ id='Defrag'; name='Defragmentierung/Retrim'; group='Reparatur'; enabled=$true; timeout=15 },
    @{ id='Choco'; name='Chocolatey Upgrade'; group='Updates'; enabled=$true; timeout=11 },
    @{ id='Bloatware'; name='Bloatware deinstallieren'; group='Updates'; enabled=$true; timeout=0 },
    @{ id='MikTex'; name='MiKTeX/LaTeX Update'; group='Updates'; enabled=$true; timeout=5 },
    @{ id='Java'; name='Java-Updates (Oracle JRE 8)'; group='Updates'; enabled=$true; timeout=7 },
    @{ id='CliTools'; name='CLI-Tools aktualisieren'; group='Updates'; enabled=$true; timeout=3 },
    @{ id='Conda'; name='Conda Update'; group='Updates'; enabled=$true; timeout=3 },
    @{ id='DevCache'; name='Entwickler-Caches leeren'; group='Cleanup'; enabled=$true; timeout=2 },
    @{ id='Wsl'; name='Ubuntu-Update (WSL)'; group='Updates'; enabled=$true; timeout=5 },
    @{ id='WinUpdate'; name='Windows Update'; group='Updates'; enabled=$true; timeout=12 },
    @{ id='Defender'; name='Defender Update + Scan'; group='Sicherheit'; enabled=$true; timeout=6 },
    @{ id='VirtualBox'; name='VirtualBox + Extension Pack'; group='Updates'; enabled=$true; timeout=8 },
    @{ id='Spybot'; name='Spybot-Update'; group='Sicherheit'; enabled=$true; timeout=40 },
    @{ id='Store'; name='Microsoft Store Updates'; group='Updates'; enabled=$true; timeout=4 }
)
$state = @{ steps=$defaultSteps; javaStop=$false; bloatAutostart=$true; storeExt=$false; winUpdateCache=$false; spybotScan=$false; cursor=0; pane=0; prevCursor=0 }

if (Test-Path -LiteralPath $ConfigPath) {
    try {
        $cfg=(Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8)|ConvertFrom-Json
        if($cfg.steps){ $map=@{}; foreach($s in $cfg.steps){$map[$s.id]=$s}; foreach($s in $state.steps){ if($map.ContainsKey($s.id)){ $s.enabled=[bool]$map[$s.id].enabled; $s.timeout=[int]$map[$s.id].timeout } } }
        if($null -ne $cfg.javaStopProcesses){$state.javaStop=[bool]$cfg.javaStopProcesses}
        if($null -ne $cfg.bloatwareAutostartDisable){$state.bloatAutostart=[bool]$cfg.bloatwareAutostartDisable}
        if($null -ne $cfg.storeExternalUpdates){$state.storeExt=[bool]$cfg.storeExternalUpdates}
        if($null -ne $cfg.windowsUpdateCacheClear){$state.winUpdateCache=[bool]$cfg.windowsUpdateCacheClear}
        if($null -ne $cfg.spybotScan){$state.spybotScan=[bool]$cfg.spybotScan}
    } catch {}
}

function Save-Config {
    $out=[ordered]@{ steps=@($state.steps | ForEach-Object { [ordered]@{ id=$_.id; name=$_.name; group=$_.group; enabled=$_.enabled; timeout=$_.timeout } }); javaStopProcesses=$state.javaStop; bloatwareAutostartDisable=$state.bloatAutostart; storeExternalUpdates=$state.storeExt; windowsUpdateCacheClear=$state.winUpdateCache; spybotScan=$state.spybotScan }
    $dir=Split-Path -Parent $ConfigPath; if(-not(Test-Path -LiteralPath $dir)){New-Item -ItemType Directory -Path $dir -Force|Out-Null}
    ($out|ConvertTo-Json -Depth 5)|Set-Content -LiteralPath $ConfigPath -Encoding UTF8
}

function Get-JsonLines {
    $out=[ordered]@{ steps=@($state.steps | ForEach-Object { [ordered]@{ id=$_.id; name=$_.name; group=$_.group; enabled=$_.enabled; timeout=$_.timeout } }); javaStopProcesses=$state.javaStop; bloatwareAutostartDisable=$state.bloatAutostart; storeExternalUpdates=$state.storeExt; windowsUpdateCacheClear=$state.winUpdateCache; spybotScan=$state.spybotScan }
    return @(($out | ConvertTo-Json -Depth 5) -split "`r?`n")
}

function New-Seg($text, $fg='White', $bg=$null) {
    return [pscustomobject]@{ text=$text; fg=$fg; bg=$bg; sig="$fg|$bg|$text" }
}
function New-Row($text, $fg='White', $bg=$null) {
    $seg = New-Seg $text $fg $bg
    return [pscustomobject]@{ segments=@($seg); sig=$seg.sig }
}
function New-RowSegs($segs) {
    $sig = ($segs | ForEach-Object { $_.sig }) -join '||'
    return [pscustomobject]@{ segments=$segs; sig=$sig }
}

function Render-Screen($rows) {
    $w = [Console]::WindowWidth
    $prev = $script:prevRows
    $bufH = [Console]::BufferHeight
    $max = [Math]::Min($bufH - 1, [Math]::Max($prev.Count, $rows.Count))
    for ($i = 0; $i -lt $max; $i++) {
        if ($i -ge $rows.Count) {
            # clear leftover line
            [Console]::SetCursorPosition(0, $i)
            Write-Host (' ' * $w) -NoNewline
        } else {
            $r = $rows[$i]
            $oldSig = if ($i -lt $prev.Count) { $prev[$i].sig } else { '' }
            if ($r.sig -ne $oldSig) {
                [Console]::SetCursorPosition(0, $i)
                $col = 0
                foreach ($seg in $r.segments) {
                    if ($seg.bg) {
                        Write-Host $seg.text -ForegroundColor $seg.fg -BackgroundColor $seg.bg -NoNewline
                    } else {
                        Write-Host $seg.text -ForegroundColor $seg.fg -NoNewline
                    }
                    $col += $seg.text.Length
                }
                if ($col -lt $w) { Write-Host (' ' * ($w - $col)) -NoNewline }
            }
        }
    }
    $script:prevRows = $rows
}

function Get-NearestOptionRow {
    param([int]$Cursor)
    $optRows = @(6, 8, 13, 16, 17)
    foreach ($row in $optRows) {
        if ($row -ge $Cursor) { return $row }
    }
    return $optRows[-1]
}

function Apply-Dependencies {
    if (-not ($state.steps[1].enabled -and $state.steps[2].enabled)) {
        $state.steps[3].enabled = $false
    }
    # Java-Unteroption 'forciert beenden' haengt logisch am Java-Hauptpunkt (Index 8).
    if (-not $state.steps[8].enabled) {
        $state.javaStop = $false
    }
    # Unteroption 'Store-fremde Apps aktualisieren' haengt am Store-Hauptpunkt (Index 17).
    if (-not $state.steps[17].enabled) {
        $state.storeExt = $false
    }
    # Unteroption 'System-Scan' haengt am Spybot-Hauptpunkt (Index 16).
    if (-not $state.steps[16].enabled) {
        $state.spybotScan = $false
    }
    # Unteroption 'Windows-Update-Cache leeren' haengt am Windows-Update-Hauptpunkt (Index 13).
    if (-not $state.steps[13].enabled) {
        $state.winUpdateCache = $false
    }
}

# Nach dem Laden der Konfiguration Abhaengigkeiten anwenden
Apply-Dependencies

$showSaved = $false

# WSL-Passwort vor dem TUI abfragen/speichern, falls erforderlich
if ($WslPasswordRequired) {
    $modulePath = Join-Path $PSScriptRoot '..\WinMaintenance\WinMaintenance.psd1'
    if (Test-Path -LiteralPath $modulePath) {
        try {
            Import-Module $modulePath -Force -ErrorAction SilentlyContinue
            $null = Confirm-WslSudoCredential
        } catch { }
    }
}

# Wenn Ubuntu-Update aktiviert ist, Cursor dorthin setzen und Countdown abbrechen
$wslIndex = 12
if ($state.steps[$wslIndex].enabled) {
    $state.cursor = $wslIndex
    $state.pane = 0
    $countdownActive = $false
} else {
    $countdownActive = $true
}
$countdownEnd = (Get-Date).AddSeconds(10)
$jsonLastKey = [DateTime]::MinValue
$jsonScrollStart = (Get-Date)
$jsonHolding = $false
$showCancelled = $false
$showSaved = $false
$script:cancelled = $false
$started = $false

[Console]::CursorVisible = $false

while (-not $started -and -not $script:cancelled) {
    $now = Get-Date
    $jsonHold = ($now - $jsonLastKey).TotalSeconds -lt 0.4
    if ($jsonHold -and -not $jsonHolding) {
        $jsonHolding = $true
        $jsonScrollStart = $now
    }
    if (-not $jsonHold) { $jsonHolding = $false }

    if ($countdownActive -and $now -ge $countdownEnd) {
        Save-Config
        $started = $true
        break
    }

    $remaining = if ($countdownActive) { [int][Math]::Ceiling(($countdownEnd - $now).TotalSeconds) } else { -1 }
    if ($remaining -lt 0) { $remaining = 0 }

    # Build rows
    $rows = @()
    $w = [Console]::WindowWidth
    $bar = '=' * ([Math]::Max(10, $w-1))
    $rows += New-Row $bar 'DarkCyan'
    $rows += New-Row ("  WinMaintenance TUI  v0.26.0   config: {0}" -f $ConfigPath) 'Cyan'
    $rows += New-Row $bar 'DarkCyan'
    $rows += New-Row ''

    if ($jsonHold) {
        $lines = Get-JsonLines
        $visible = [Math]::Max(5, [Console]::WindowHeight - 8)
        $progress = [Math]::Min(1.0, ($now - $jsonScrollStart).TotalSeconds / 5.0)
        $maxOffset = [Math]::Max(0, $lines.Count - $visible)
        $offset = [int]($progress * $maxOffset)
        $rows += New-Row ' JSON-Vorschau (scrollt...)' 'DarkCyan'
        for ($li = $offset; $li -lt [Math]::Min($lines.Count, $offset + $visible); $li++) {
            $rows += New-Row $lines[$li] 'DarkGray'
        }
    } else {
        # Ueberschriftenzeile (Tab in Legendenfarbe)
        $hdrSegs = @(
            (New-Seg (" {0,2} | {1,-4} | {2,-30} | {3,5}   Unteroptionen (" -f '#','aktiv','Wartungsschritt','Timeout') 'Yellow'),
            (New-Seg 'Tab' 'DarkCyan'),
            (New-Seg ')' 'Yellow')
        )
        $rows += New-RowSegs $hdrSegs
        $rows += New-Row (" {0}" -f ('-' * 78)) 'DarkGray'
        $i = 0
        foreach ($s in $state.steps) {
            $mark = if ($s.enabled) { '[x]' } else { '[ ]' }
            $to = if ($s.timeout -eq 0) { 'kein' } else { "$($s.timeout)m" }
            $leftLine = (" {0,2} | {1,-4} | {2,-30} | {3,5}" -f ($i+1), $mark, $s.name, $to)
            $rightText = ''
            $isOptRow = $false
            $optOn = $false
            if ($i -eq 8) { # Java
                $om = if ($state.javaStop) { '[x]' } else { '[ ]' }
                $rightText = "       $om Java zum Updaten forciert beenden"
                $isOptRow = $true
                $optOn = $state.javaStop
            } elseif ($i -eq 6) { # Bloatware
                $om = if ($state.bloatAutostart) { '[x]' } else { '[ ]' }
                $rightText = "       $om Bloatware-Autostarts deaktivieren"
                $isOptRow = $true
                $optOn = $state.bloatAutostart
            } elseif ($i -eq 16) { # Spybot
                $om = if ($state.spybotScan) { '[x]' } else { '[ ]' }
                $rightText = "       $om Vollstaendigen System-Scan durchfuehren"
                $isOptRow = $true
                $optOn = $state.spybotScan
            } elseif ($i -eq 17) { # Store
                $om = if ($state.storeExt) { '[x]' } else { '[ ]' }
                $rightText = "       $om Store-fremde Apps (z.B. KeePassXC) mit aktualisieren"
                $isOptRow = $true
                $optOn = $state.storeExt
            } elseif ($i -eq 13) { # Windows Update
                $om = if ($state.winUpdateCache) { '[x]' } else { '[ ]' }
                $rightText = "       $om Update-Cache vorher sicher leeren"
                $isOptRow = $true
                $optOn = $state.winUpdateCache
            }
            $leftFg = if ($s.enabled) { 'White' } else { 'DarkGray' }
            $rightFg = if ($optOn) { 'White' } else { 'DarkGray' }
            $leftHighlighted = ($state.pane -eq 0 -and $i -eq $state.cursor)
            $rightHighlighted = ($state.pane -eq 1 -and $isOptRow -and $i -eq $state.cursor)
            $segs = @()
            if ($leftHighlighted) {
                # Linke Auswahl immer exakt auf den Hauptteil begrenzen, damit
                # die Laenge nicht davon abhaengt, ob eine Unteroption existiert.
                $segs += New-Seg $leftLine 'Black' 'Cyan'
                if ($rightText -ne '') {
                    $segs += New-Seg $rightText $rightFg $null
                }
            } elseif ($rightHighlighted) {
                $segs += New-Seg $leftLine $leftFg $null
                $segs += New-Seg $rightText 'Black' 'Cyan'
            } else {
                $segs += New-Seg $leftLine $leftFg $null
                if ($rightText -ne '') {
                    $segs += New-Seg $rightText $rightFg $null
                }
            }
            $rows += New-RowSegs $segs
            $i++
        }
    }

    $rows += New-Row ''
    if ($countdownActive) {
        $rows += New-Row ("Start der Wartung in {0} Sekunden ..." -f $remaining) 'Yellow'
    } elseif ($showSaved) {
        $rows += New-Row 'Konfiguration gespeichert (F2).' 'Green'
    } elseif ($showCancelled) {
        $rows += New-Row 'Countdown abgebrochen.' 'DarkGray'
    } else {
        $rows += New-Row ''
    }
    $rows += New-Row ''
    $rows += New-Row $bar 'DarkCyan'
    $rows += New-Row ' Enter=Speichern+Start  Esc=Abbrechen  F2=Nur speichern  F5=Standardwerte  |  Up/Down  Space  Left/Right Timeout  J (halten)=JSON' 'DarkCyan'
    $rows += New-Row $bar 'DarkCyan'

    Render-Screen $rows

    # Input polling
    $waited = 0
    while (-not [Console]::KeyAvailable -and $waited -lt 100) {
        Start-Sleep -Milliseconds 10
        $waited += 10
        if ($countdownActive -and (Get-Date) -ge $countdownEnd) { break }
    }
    if ($countdownActive -and (Get-Date) -ge $countdownEnd) { continue }

    if (-not [Console]::KeyAvailable) { continue }

    $key = [Console]::ReadKey($true)

    $showSaved = $false

    if ($countdownActive) {
        $countdownActive = $false
        $showCancelled = $true
        if ($key.Key -eq 'Enter') {
            $showCancelled = $false
            Save-Config
            $started = $true
            break
        }
    }

    switch ($key.Key) {
        'J' { $jsonLastKey = Get-Date; $showCancelled = $false }
        'UpArrow' {
            $optRows = @(6,8,13,16,17)
            if ($state.pane -eq 0) {
                if ($state.cursor -gt 0) { $state.cursor-- } else { $state.cursor = $state.steps.Count - 1 }
            } else {
                $idx = [Array]::IndexOf($optRows, $state.cursor)
                if ($idx -le 0) { $idx = $optRows.Count - 1 } else { $idx-- }
                $state.cursor = $optRows[$idx]
            }
            $showCancelled = $false
        }
        'DownArrow' {
            $optRows = @(6,8,13,16,17)
            if ($state.pane -eq 0) {
                if ($state.cursor -lt ($state.steps.Count-1)) { $state.cursor++ } else { $state.cursor = 0 }
            } else {
                $idx = [Array]::IndexOf($optRows, $state.cursor)
                if ($idx -lt 0 -or $idx -ge ($optRows.Count - 1)) { $idx = 0 } else { $idx++ }
                $state.cursor = $optRows[$idx]
            }
            $showCancelled = $false
        }
        'Tab' {
            if ($state.pane -eq 0) {
                $state.prevCursor = $state.cursor
                $state.pane = 1
                $state.cursor = Get-NearestOptionRow -Cursor $state.prevCursor
            } else {
                $state.pane = 0
                $state.cursor = $state.prevCursor
            }
            $showCancelled = $false
        }
        'Spacebar' {
            if ($state.pane -eq 0) {
                if ($state.cursor -eq 3) {
                    if ($state.steps[1].enabled -and $state.steps[2].enabled) {
                        $state.steps[3].enabled = -not $state.steps[3].enabled
                    }
                } else {
                    $state.steps[$state.cursor].enabled = -not $state.steps[$state.cursor].enabled
                }
                Apply-Dependencies
            } else {
                # Unteroptionen je Zeile; nur umschalten, wenn der Hauptpunkt aktiviert ist.
                if ($state.cursor -eq 6) { $state.bloatAutostart = -not $state.bloatAutostart }
                elseif ($state.cursor -eq 8) {
                    if ($state.steps[8].enabled) { $state.javaStop = -not $state.javaStop }
                }
                elseif ($state.cursor -eq 13) {
                    if ($state.steps[13].enabled) { $state.winUpdateCache = -not $state.winUpdateCache }
                }
                elseif ($state.cursor -eq 16) {
                    if ($state.steps[16].enabled) { $state.spybotScan = -not $state.spybotScan }
                }
                elseif ($state.cursor -eq 17) {
                    if ($state.steps[17].enabled) { $state.storeExt = -not $state.storeExt }
                }
            }
            $showCancelled = $false
        }
        'LeftArrow'  {
            if ($state.pane -eq 1) {
                $state.pane = 0
                $state.cursor = $state.prevCursor
                $showCancelled = $false
            } elseif ($state.pane -eq 0 -and $state.steps[$state.cursor].timeout -gt 0) {
                $state.steps[$state.cursor].timeout--
                $showCancelled = $false
            }
        }
        'RightArrow' { if ($state.pane -eq 0) { $state.steps[$state.cursor].timeout++; $showCancelled = $false } }
        'Enter' { Save-Config; $started = $true }
        'F2' { Save-Config; $showSaved = $true; $showCancelled = $false }
        'F5' {
            $state.steps = @()
            foreach ($s in $defaultSteps) {
                $state.steps += @{ id=$s.id; name=$s.name; group=$s.group; enabled=[bool]$s.enabled; timeout=[int]$s.timeout }
            }
            $state.javaStop = $false
            $state.bloatAutostart = $true
            $state.storeExt = $false
            $state.winUpdateCache = $false
            $state.spybotScan = $false
            Apply-Dependencies
            $showCancelled = $false
        }
        'Escape' { $script:cancelled = $true }
    }
    if ($script:cancelled) { break }
}

[Console]::CursorVisible = $true
[Console]::Clear()
if ($started) {
    Write-Host "Konfiguration gespeichert. Wartung wird gestartet." -ForegroundColor Green
    Write-Host "Config: $ConfigPath" -ForegroundColor DarkGray
    exit 0
} else {
    Write-Host "Abgebrochen (keine Aenderungen gespeichert, kein Start)." -ForegroundColor Yellow
    exit 1
}

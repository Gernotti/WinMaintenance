function Test-StoreUpdateOfferStale {
    <#
    .SYNOPSIS
        Prueft, ob ein Store-Update-Angebot gegenueber der Installation veraltet ist.

    .DESCRIPTION
        Entscheidet, ob ein Angebot der Store-Nachkontrolle nur ein veralteter
        Cache-Eintrag der Store-CLI ist (angebotene Version gleich oder aelter
        als die installierte) oder ein echtes, noch nicht installiertes Update.

        Warum eine Zuordnung ueberhaupt noetig ist
        ------------------------------------------
        'store updates' nennt zu einem Angebot nur Anzeigename und Version,
        keine Paketfamilie. Die installierte Version liefert
        'Get-AppxPackage'; dessen Eigenschaft 'Name' ist aber der Paketname
        (z. B. 'Microsoft.AVCEncoderVideoExtension'), nicht der Anzeigename
        ('AVC Encoder-Videoerweiterung'). Beide Namen koennen deshalb voellig
        verschieden lauten, insbesondere weil der Anzeigename lokalisiert ist:

          Angebot (Store-CLI)          Paket (Get-AppxPackage)
          AVC Encoder-Videoerweiterung  Microsoft.AVCEncoderVideoExtension
          Windows Sandbox               MicrosoftWindows.WindowsSandbox
          PowerShell                    Microsoft.PowerShell

        Eine exakte Zuordnung ueber den Anzeigenamen ist nicht moeglich: Im
        Appx-Manifest steht nur ein Ressourcenverweis
        ('ms-resource:AppStoreName'), der lokalisierte Text liegt in
        'resources.pri' und ist ueber PowerShell nicht ohne Zusatz-APIs
        lesbar. 'Get-StartApps' und 'shell:AppsFolder' helfen nicht, weil
        Erweiterungen ohne Start-Eintrag dort fehlen (geprueft am 14.11.2026
        fuer die AVC-Erweiterung: kein Eintrag).

        Vorgehen (bewusst konservativ)
        ------------------------------
        1. Schluesselkandidaten aus dem Angebotsnamen, laengster zuerst:
           a) der vollstaendige normalisierte Name,
           b) alle zusammenhaengenden Wortfolgen ab zwei Woertern, absteigend
              nach Wortzahl und je Wortzahl von links nach rechts.
           "Normalisiert" heisst: nur Buchstaben und Ziffern, Kleinbuchstaben.
        2. Der erste Kandidat mit Treffern entscheidet:
           - vollstaendiger Name: alle passenden Pakete werden gemeinsam
             geprueft. Das erhaelt das bisherige Verhalten, wenn mehrere
             Varianten installiert sind (z. B. 'Windows Terminal' neben
             'Windows Terminal Preview').
           - abgeleitete Wortfolge: nur ein eindeutiger Treffer wird
             akzeptiert. Mehrere Treffer gelten als nicht zuordenbar und
             damit als echtes Angebot.
        3. Sind alle zugeordneten Pakete gleich oder neuer als das Angebot,
           ist das Angebot veraltet ($true). Ist auch nur eines aelter, gilt
           es als echt ($false).

        Was bewusst nicht geschieht
        ---------------------------
        - Keine Aehnlichkeitsmasse (Editierdistanz) und keine
          Uebersetzungstabellen: Sie verknuepfen Namen, die nichts miteinander
          zu tun haben, und verdecken echte Update-Fehler.
        - Keine Wortfolgen aus nur einem Wort: 'Microsoft' oder 'Windows'
          passen auf zu viele Pakete. Der vollstaendige Name darf dagegen ein
          Wort sein ('PowerShell').
        - Kein Rueckfall auf "irgendein Paket ist neuer": Ohne Bezug zum
          Angebot sagt das nichts aus.

        Restrisiko: Eine eindeutige, aber falsche Zuordnung kann ein echtes
        Angebot als veraltet einstufen - dann fehlt eine Warnung. Deshalb
        wird nur bei eindeutigem Treffer zugeordnet und die Version streng
        verglichen. Anlass fuer die Wortfolgen war der Live-Fall vom
        14.11.2026: Angebot 'AVC Encoder-Videoerweiterung' 1.1.47.0,
        installiert 'Microsoft.AVCEncoderVideoExtension' 1.1.57.0 - der
        Schritt meldete Exit-Code 18, obwohl das Update installiert war.

    .PARAMETER Name
        Anzeigename des Angebots aus der Store-Tabelle.

    .PARAMETER Version
        Angebotene Version aus der Store-Tabelle. Nicht vergleichbare Angaben
        gelten als echtes Angebot.

    .PARAMETER InstalledPackage
        Ergebnis von 'Get-AppxPackage' (Objekte mit Name und Version).

    .OUTPUTS
        Boolean. $true nur bei belegter Veraltung.

    .EXAMPLE
        Test-StoreUpdateOfferStale -Name 'AVC Encoder-Videoerweiterung' -Version '1.1.47.0' -InstalledPackage (Get-AppxPackage)
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Version,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$InstalledPackage
    )

    # Angebotsversion: ohne vergleichbare Version keine Aussage moeglich.
    $offerVersion = $null
    if (-not [version]::TryParse($Version, [ref]$offerVersion)) {
        return $false
    }

    # Installierte Pakete einmal vorbereiten: normalisierter Name und
    # Versionstext. Die Vorbereitung passiert ausserhalb der Kandidaten-
    # schleife, damit nicht jede Wortfolge alle Pakete neu normalisiert.
    $packages = @()
    foreach ($package in $InstalledPackage) {
        $packageName = $null
        $packageVersionText = $null
        if ($package.PSObject.Properties['Name']) { $packageName = [string]$package.Name }
        if ($package.PSObject.Properties['Version']) { $packageVersionText = [string]$package.Version }
        if ([string]::IsNullOrWhiteSpace($packageName)) {
            continue
        }

        $packageNormalized = ($packageName -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
        if ($packageNormalized.Length -lt 3) {
            continue
        }

        $packages += [pscustomobject]@{
            Name = $packageName
            VersionText = $packageVersionText
            Normalized = $packageNormalized
        }
    }
    if ($packages.Count -eq 0) {
        return $false
    }

    $wholeName = ($Name -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
    if ($wholeName.Length -lt 3) {
        return $false
    }

    # Kandidatenliste: Position 0 ist immer der vollstaendige Name; danach
    # folgen die Wortfolgen. Ein HashSet verhindert Doppelarbeit, wenn eine
    # Wortfolge dem vollstaendigen Namen entspricht.
    $candidates = New-Object System.Collections.ArrayList
    $seen = New-Object 'System.Collections.Generic.HashSet[string]'
    if ($seen.Add($wholeName)) {
        $null = $candidates.Add($wholeName)
    }

    $tokens = @([regex]::Matches($Name, '[A-Za-z0-9]+') | ForEach-Object { $_.Value })
    for ($size = $tokens.Count - 1; $size -ge 2; $size--) {
        for ($start = 0; $start -le ($tokens.Count - $size); $start++) {
            $window = (($tokens[$start..($start + $size - 1)]) -join '').ToLowerInvariant()
            # Sehr kurze Wortfolgen sind zu unspezifisch ('app', 'web', 'pc'
            # passen auf beliebige Pakete). Der vollstaendige Name bleibt auch
            # kuerzer erlaubt, weil er das ganze Angebot abbildet.
            if ($window.Length -lt 6) {
                continue
            }
            if ($seen.Add($window)) {
                $null = $candidates.Add($window)
            }
        }
    }

    for ($candidateIndex = 0; $candidateIndex -lt $candidates.Count; $candidateIndex++) {
        $candidate = $candidates[$candidateIndex]
        $isWholeName = ($candidateIndex -eq 0)

        $matchedPackages = @($packages | Where-Object { $_.Normalized.Contains($candidate) })
        if ($matchedPackages.Count -eq 0) {
            # Kuerzere Wortfolge versuchen.
            continue
        }

        if (-not $isWholeName -and $matchedPackages.Count -gt 1) {
            # Mehrdeutige Wortfolge: lieber ein echtes Angebot melden als ein
            # nicht installiertes Update stillschweigend als veraltet werten.
            return $false
        }

        foreach ($matchedPackage in $matchedPackages) {
            $installedVersion = $null
            if (-not [version]::TryParse($matchedPackage.VersionText, [ref]$installedVersion)) {
                # Nicht vergleichbare Paketversion: konservativ als echtes
                # Angebot werten.
                return $false
            }
            if ($installedVersion -lt $offerVersion) {
                return $false
            }
        }

        return $true
    }

    return $false
}

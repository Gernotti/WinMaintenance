function Get-WingetUpdateDefinition {
    <#
    .SYNOPSIS
        Liefert die ausgewaehlten Programme fuer das Update ueber winget.

    .DESCRIPTION
        Interne Hilfsfunktion des Moduls. Die Liste enthaelt ausschliesslich
        Programme aus dem Programm-Inventar, die in der Spalte Entscheidung
        mit WAHR markiert und der Rubrik 'sinnvoll automatisierbar'
        zugeordnet wurden. Jeder Eintrag nennt den Anzeigenamen, die
        winget-ID und die Prozessnamen, bei deren laufendem Prozess das
        Update uebersprungen wird.

        Weitere Programme werden nur nach ausdruecklicher Freigabe ergaenzt.
        'Update-WingetApplication' muss dafuer nicht angepasst werden.

        Im Integrationstest (WINMAINTENANCE_TEST_WINGET_APPS=1) wird eine
        leere Liste geliefert, damit der Sandkasten keine echten Updates
        anstoesst.

    .EXAMPLE
        Get-WingetUpdateDefinition

    .OUTPUTS
        PSCustomObject[] mit Name, WingetId und ProcessNames.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param()

    if ($env:WINMAINTENANCE_TEST_WINGET_APPS -eq '1') {
        return @()
    }

    @(
        [pscustomobject]@{
            Name = '7-Zip 26.06 (x64)'
            WingetId = '7zip.7zip'
            ProcessNames = @('7zFM', '7zG', '7z')
        },
        [pscustomobject]@{
            Name = 'AllDup'
            WingetId = 'MTSD.AllDup'
            ProcessNames = @('AllDup')
        },
        [pscustomobject]@{
            Name = 'Anki'
            WingetId = 'Anki.Anki'
            ProcessNames = @('anki')
        },
        [pscustomobject]@{
            Name = 'Arduino IDE 2.3.11'
            WingetId = 'ArduinoSA.IDE.stable'
            ProcessNames = @('Arduino IDE', 'arduino-ide')
        },
        [pscustomobject]@{
            Name = 'calibre 64bit'
            WingetId = 'calibre.calibre'
            ProcessNames = @('calibre', 'calibre-parallel')
        },
        [pscustomobject]@{
            Name = 'Everything 1.4.1.1032 (x64)'
            WingetId = 'voidtools.Everything'
            ProcessNames = @('Everything')
        },
        [pscustomobject]@{
            Name = 'FreeTube 0.26.1'
            WingetId = 'FreeTube.FreeTube'
            ProcessNames = @('FreeTube')
        },
        [pscustomobject]@{
            Name = 'Futuremark SystemInfo'
            WingetId = 'Futuremark.FuturemarkSystemInfo'
            ProcessNames = @('SystemInfo')
        },
        [pscustomobject]@{
            Name = 'IrfanView 4.76 (64-bit)'
            WingetId = 'IrfanSkiljan.IrfanView'
            ProcessNames = @('i_view64', 'i_view32')
        },
        [pscustomobject]@{
            Name = 'KVIrc'
            WingetId = 'kvirc.KVIrc'
            ProcessNames = @('kvirc')
        },
        [pscustomobject]@{
            Name = 'Mp3tag v3.36.1'
            WingetId = 'FlorianHeidenreich.Mp3tag'
            ProcessNames = @('Mp3tag')
        },
        [pscustomobject]@{
            Name = 'qFlipper 1.3.3'
            WingetId = 'FlipperDevicesInc.qFlipper'
            ProcessNames = @('qFlipper')
        },
        [pscustomobject]@{
            Name = 'Raspberry Pi Imager'
            WingetId = 'RaspberryPiFoundation.RaspberryPiImager'
            ProcessNames = @('rpi-imager')
        },
        [pscustomobject]@{
            Name = 'Registry Finder 2.63'
            WingetId = 'SergeyFilippov.RegistryFinder'
            ProcessNames = @('RegistryFinder')
        },
        [pscustomobject]@{
            Name = 'Resource Hacker version 5.2.8'
            WingetId = 'AngusJohnson.ResourceHacker'
            ProcessNames = @('ResourceHacker')
        },
        [pscustomobject]@{
            Name = 'StepMania 5'
            WingetId = 'StepMania.StepMania'
            ProcessNames = @('StepMania')
        },
        [pscustomobject]@{
            Name = 'SumatraPDF'
            WingetId = 'SumatraPDF.SumatraPDF'
            ProcessNames = @('SumatraPDF')
        },
        [pscustomobject]@{
            Name = 'Total Commander (Remove or Repair)'
            WingetId = 'Ghisler.TotalCommander'
            ProcessNames = @('TOTALCMD64', 'TOTALCMD')
        },
        [pscustomobject]@{
            Name = 'Universal Radio Hacker'
            WingetId = 'JohannesPohl.UniversalRadioHacker'
            ProcessNames = @('urh', 'Universal Radio Hacker')
        },
        [pscustomobject]@{
            Name = 'Winaero Tweaker'
            WingetId = 'winaero.tweaker'
            ProcessNames = @('WinaeroTweaker')
        },
        [pscustomobject]@{
            Name = 'Winamp'
            WingetId = 'Winamp.Winamp'
            ProcessNames = @('winamp')
        },
        [pscustomobject]@{
            Name = 'WinRAR 7.11 (64-Bit)'
            WingetId = 'RARLab.WinRAR'
            ProcessNames = @('WinRAR')
        },
        [pscustomobject]@{
            Name = 'XnView MP (x64)'
            WingetId = 'XnSoft.XnViewMP'
            ProcessNames = @('xnviewmp')
        }
    )
}

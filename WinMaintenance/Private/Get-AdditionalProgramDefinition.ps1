function Get-AdditionalProgramDefinition {
    <#
    .SYNOPSIS
        Liefert die feste Liste der Zusatzprogramme mit winget-Updateweg.

    .DESCRIPTION
        Interne Datenquelle fuer Ausfuehrung und TUI. Der Integrationstest-
        schalter von Get-WingetUpdateDefinition beeinflusst diese Liste nicht.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject[]])]
    param()

    return @(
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
        },
        [pscustomobject]@{
            Name = 'MusicBrainz Picard'
            WingetId = 'MusicBrainz.Picard'
            ProcessNames = @('picard')
        },
        [pscustomobject]@{
            Name = 'SDRangel'
            WingetId = 'f4exb.sdrangel'
            ProcessNames = @('SDRangel')
        },
        [pscustomobject]@{
            Name = 'Gpg4win (5.1.2)'
            WingetId = 'GnuPG.Gpg4win'
            ProcessNames = @('kleopatra', 'gpg-agent', 'dirmngr')
        },
        [pscustomobject]@{
            Name = 'Synology Image Assistant 1.0.3-76'
            WingetId = 'Synology.ImageAssistant'
            ProcessNames = @('Synology Image Assistant')
        },
        [pscustomobject]@{
            Name = 'Virtual Desktop Streamer'
            WingetId = 'VirtualDesktop.Streamer'
            ProcessNames = @('VirtualDesktop.Streamer')
        },
        [pscustomobject]@{
            Name = 'cyberJack DriverPackage Version 1.6.2'
            WingetId = 'REINERSCT.cyberJackDriverPackage'
            ProcessNames = @('cyberJack')
        },
        [pscustomobject]@{
            Name = 'Epson Printer Driver Security Support Tool'
            WingetId = 'EPSON.PrinterDriverSecuritySupportTool'
            ProcessNames = @('EpsonPrinterDriverSecuritySupportTool')
        }
    )
}

param([string[]]$Names=@("iq_pair","adc500"))
# Convert active 480x272 RGB565 rasters into PNG files in docs/images.
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
foreach($name in $Names) {
    $pixels=[IO.File]::ReadAllLines((Join-Path $PSScriptRoot "$name.hex"))
    if($pixels.Length -ne 480*272) {throw "Incomplete frame $name"}
    $bmp=[Drawing.Bitmap]::new(480,272)
    try {
        for($i=0;$i -lt $pixels.Length;$i++) {
            $word=[Convert]::ToInt32($pixels[$i],16)
            $r=($word -shr 11)*255/31
            $g=(($word -shr 5) -band 63)*255/63
            $b=($word -band 31)*255/31
            $bmp.SetPixel(($i%480),[Math]::Floor($i/480),[Drawing.Color]::FromArgb($r,$g,$b))
        }
        $bmp.Save((Join-Path (Split-Path $PSScriptRoot -Parent) "docs/images/$name.png"),[Drawing.Imaging.ImageFormat]::Png)
    } finally {$bmp.Dispose()}
}

<#
    make_icon.ps1 — 生成托盘图标（浅色/深色/中性）与快捷方式图标
    仅在打包阶段运行一次，生成 theme.ico / theme-light.ico / theme-dark.ico
#>

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$outDir = Split-Path -Parent $MyInvocation.MyCommand.Path

function New-IconCanvas {
    param([int]$Size)
    $bmp = New-Object System.Drawing.Bitmap($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode     = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.Clear([System.Drawing.Color]::Transparent)
    return @{ Bitmap = $bmp; Graphics = $g }
}

function Add-Star {
    param($Graphics, [double]$X, [double]$Y, [double]$R, $Color)
    $brush = New-Object System.Drawing.SolidBrush($Color)
    $Graphics.FillEllipse($brush, [float]($X - $R), [float]($Y - $R), [float]($R * 2), [float]($R * 2))
    $brush.Dispose()
}

function New-StyleBitmap {
    param([string]$Style, [int]$Size = 256)

    $canvas = New-IconCanvas -Size $Size
    $bmp = $canvas.Bitmap
    $g   = $canvas.Graphics

    $amber  = [System.Drawing.Color]::FromArgb(255, 255, 186, 66)
    $navy   = [System.Drawing.Color]::FromArgb(255, 40, 44, 62)
    $accent = [System.Drawing.Color]::FromArgb(255, 120, 170, 255)
    $mid    = $Size / 2.0
    $r      = $Size * 0.36
    if ($Style -ne 'split') { $r = $Size * 0.30 }

    switch ($Style) {
        'light' {
            # 太阳
            $rayPen = New-Object System.Drawing.Pen($amber, [float]($Size * 0.075))
            $rayPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
            $rayPen.EndCap   = [System.Drawing.Drawing2D.LineCap]::Round
            for ($i = 0; $i -lt 8; $i++) {
                $ang = $i * [math]::PI / 4.0
                $x1 = $mid + [math]::Cos($ang) * ($r * 1.28)
                $y1 = $mid + [math]::Sin($ang) * ($r * 1.28)
                $x2 = $mid + [math]::Cos($ang) * ($r * 1.45)
                $y2 = $mid + [math]::Sin($ang) * ($r * 1.45)
                $g.DrawLine($rayPen, [float]$x1, [float]$y1, [float]$x2, [float]$y2)
            }
            $brush = New-Object System.Drawing.SolidBrush($amber)
            $g.FillEllipse($brush, [float]($mid - $r), [float]($mid - $r), [float]($r * 2), [float]($r * 2))
            $brush.Dispose(); $rayPen.Dispose()
        }
        'dark' {
            # 月亮（用 SourceCopy 抠出月牙）+ 星星
            $brush = New-Object System.Drawing.SolidBrush($navy)
            $g.FillEllipse($brush, [float]($mid - $r), [float]($mid - $r), [float]($r * 2), [float]($r * 2))
            $brush.Dispose()

            $old = $g.CompositingMode
            $g.CompositingMode = [System.Drawing.Drawing2D.CompositingMode]::SourceCopy
            $eraser = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(0, 0, 0, 0))
            $ox = $mid + $r * 0.72
            $oy = $mid - $r * 0.58
            $g.FillEllipse($eraser, [float]($ox - $r), [float]($oy - $r), [float]($r * 2), [float]($r * 2))
            $eraser.Dispose()
            $g.CompositingMode = $old

            Add-Star -Graphics $g -X ($Size * 0.80) -Y ($Size * 0.26) -R ($Size * 0.050) -Color $accent
            Add-Star -Graphics $g -X ($Size * 0.90) -Y ($Size * 0.50) -R ($Size * 0.032) -Color $accent
            Add-Star -Graphics $g -X ($Size * 0.68) -Y ($Size * 0.12) -R ($Size * 0.026) -Color $accent
        }
        default {
            # 中性：左浅右深，一眼看出是“切换主题”
            $leftBrush  = New-Object System.Drawing.SolidBrush($amber)
            $rightBrush = New-Object System.Drawing.SolidBrush($navy)
            $rect = New-Object System.Drawing.RectangleF([float]($mid - $r), [float]($mid - $r), [float]($r * 2), [float]($r * 2))
            $g.FillEllipse($leftBrush, $rect)
            $clipRect = New-Object System.Drawing.RectangleF([float]$mid, [float]0, [float]$mid, [float]$Size)
            $g.SetClip($clipRect)
            $g.FillEllipse($rightBrush, $rect)
            $g.ResetClip()
            $pen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(210, 255, 255, 255), [float]($Size * 0.045))
            $g.DrawEllipse($pen, $rect)
            $pen.Dispose(); $leftBrush.Dispose(); $rightBrush.Dispose()
        }
    }

    $g.Dispose()
    return $bmp
}

function Save-Ico {
    param($SourceBitmap, [int[]]$Sizes, [string]$Path)

    $pngs = @()
    foreach ($s in $Sizes) {
        $canvas = New-IconCanvas -Size $s
        $canvas.Graphics.DrawImage($SourceBitmap, 0, 0, $s, $s)
        $canvas.Graphics.Dispose()
        $ms = New-Object System.IO.MemoryStream
        $canvas.Bitmap.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
        $canvas.Bitmap.Dispose()
        $pngs += , @{ Size = $s; Bytes = $ms.ToArray() }
        $ms.Dispose()
    }

    $fs = [System.IO.File]::Create($Path)
    $bw = New-Object System.IO.BinaryWriter($fs)
    try {
        $bw.Write([uint16]0)                 # reserved
        $bw.Write([uint16]1)                 # type = icon
        $bw.Write([uint16]$pngs.Count)
        $offset = 6 + 16 * $pngs.Count
        foreach ($p in $pngs) {
            $dim = $p.Size
            if ($dim -ge 256) { $dim = 0 }
            $bw.Write([byte]$dim)            # width
            $bw.Write([byte]$dim)            # height
            $bw.Write([byte]0)               # palette
            $bw.Write([byte]0)               # reserved
            $bw.Write([uint16]1)             # planes
            $bw.Write([uint16]32)            # bpp
            $bw.Write([uint32]$p.Bytes.Length)
            $bw.Write([uint32]$offset)
            $offset += $p.Bytes.Length
        }
        foreach ($p in $pngs) { $bw.Write($p.Bytes) }
    } finally {
        $bw.Flush(); $bw.Dispose(); $fs.Dispose()
    }
}

$sizes = @(16, 24, 32, 48, 64, 128, 256)
foreach ($style in @('light', 'dark', 'split')) {
    $src  = New-StyleBitmap -Style $style -Size 256
    $name = 'theme.ico'
    if ($style -eq 'light') { $name = 'theme-light.ico' }
    if ($style -eq 'dark')  { $name = 'theme-dark.ico' }
    $path = Join-Path $outDir $name
    Save-Ico -SourceBitmap $src -Sizes $sizes -Path $path
    # 顺便导出一张 PNG 预览，方便肉眼检查
    $preview = Join-Path $outDir ("preview-$style.png")
    $src.Save($preview, [System.Drawing.Imaging.ImageFormat]::Png)
    $src.Dispose()
    Write-Host "已生成 $name ($((Get-Item $path).Length) 字节)"
}

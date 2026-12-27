#Requires -Version 5.1
<#
桌宠.ps1 —— 透明桌宠（置顶 / 拖动 / 滚轮缩放 / 右键菜单）
依赖：WPF 原生逐像素透明，PNG 的 alpha 直接生效，无白边
用法：powershell -ExecutionPolicy Bypass -File 桌宠.ps1 [-Image <png>] [-Scale 0.55]
#>
param(
    [string]$Image = 'D:\cs复盘文件\整理脚本\界面素材\桌宠\芙兰_待机.png',
    [double]$Scale = 0.55
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

if (-not (Test-Path -LiteralPath $Image)) { throw "找不到图片: $Image" }
$full = [IO.Path]::GetFullPath($Image)

$bi = New-Object System.Windows.Media.Imaging.BitmapImage
$bi.BeginInit()
$bi.UriSource = [Uri]::new($full)
$bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
$bi.EndInit()
$bi.Freeze()

$win = New-Object System.Windows.Window
$win.WindowStyle      = [System.Windows.WindowStyle]::None
$win.AllowsTransparency = $true
$win.Background       = [System.Windows.Media.Brushes]::Transparent
$win.Topmost          = $true
$win.ShowInTaskbar    = $false
$win.ResizeMode       = [System.Windows.ResizeMode]::NoResize
$win.WindowStartupLocation = [System.Windows.WindowStartupLocation]::Manual
$win.Width  = [int]($bi.PixelWidth  * $Scale)
$win.Height = [int]($bi.PixelHeight * $Scale)

$wa = [System.Windows.SystemParameters]::WorkArea
$win.Left = $wa.Right  - $win.Width  - 40
$win.Top  = $wa.Bottom - $win.Height + 8

$img = New-Object System.Windows.Controls.Image
$img.Source  = $bi
$img.Stretch = [System.Windows.Media.Stretch]::Fill
$win.Content = $img

# 左键拖动
$win.Add_MouseLeftButtonDown({ $win.DragMove() })

# 滚轮缩放
$win.Add_MouseWheel({
    param($s, $e)
    $k = if ($e.Delta -gt 0) { 1.1 } else { 1 / 1.1 }
    $w = [Math]::Min(2000, [Math]::Max(120, $win.Width  * $k))
    $win.Height = [int]($w * $bi.PixelHeight / $bi.PixelWidth)
    $win.Width  = [int]$w
})

# 右键菜单
$cm = New-Object System.Windows.Controls.ContextMenu
$miTop = New-Object System.Windows.Controls.MenuItem
$miTop.Header = '取消置顶'
$miTop.Add_Click({
    $win.Topmost = -not $win.Topmost
    $miTop.Header = if ($win.Topmost) { '取消置顶' } else { '置顶显示' }
})
$miReset = New-Object System.Windows.Controls.MenuItem
$miReset.Header = '回到右下角'
$miReset.Add_Click({
    $wa2 = [System.Windows.SystemParameters]::WorkArea
    $win.Left = $wa2.Right  - $win.Width  - 40
    $win.Top  = $wa2.Bottom - $win.Height + 8
})
$miExit = New-Object System.Windows.Controls.MenuItem
$miExit.Header = '退出'
$miExit.Add_Click({ $win.Close() })
$null = $cm.Items.Add($miTop)
$null = $cm.Items.Add($miReset)
$null = $cm.Items.Add($miExit)
$win.ContextMenu = $cm

Write-Host ("桌宠启动：{0}x{1} @{2},{3}" -f $win.Width, $win.Height, $win.Left, $win.Top)

$app = New-Object System.Windows.Application
$null = $app.Run($win)

# 业务图标提案：按"真红合集"界面语境的 20 个图标
# 依赖：UI资源\图标\lucide\lucide.ttf + codepoints.json
param(
    [string]$Out = 'D:\cs复盘文件\整理脚本\界面素材\UI资源\业务图标提案.png'
)
Add-Type -AssemblyName System.Drawing

$root = 'D:\cs复盘文件\整理脚本\界面素材\UI资源'
$pf = New-Object System.Drawing.Text.PrivateFontCollection
[void]$pf.AddFontFile((Join-Path $root '字体\AlibabaPuHuiTi-3-55-Regular.otf'))
[void]$pf.AddFontFile((Join-Path $root '字体\AlibabaPuHuiTi-3-65-Medium.otf'))
[void]$pf.AddFontFile((Join-Path $root '字体\AlibabaPuHuiTi-3-85-Bold.otf'))
$fReg = $pf.Families[0]
$fMed = $pf.Families[1]

$ipf = New-Object System.Drawing.Text.PrivateFontCollection
[void]$ipf.AddFontFile((Join-Path $root '图标\lucide\lucide.ttf'))
$fIcon = $ipf.Families[0]

$cp = Get-Content (Join-Path $root '图标\lucide\codepoints.json') -Raw | ConvertFrom-Json
$cpmap = @{}
foreach ($p in $cp.PSObject.Properties) { $cpmap[$p.Name] = [int]$p.Value }

$BG   = [System.Drawing.Color]::FromArgb(13,13,17)
$RAIL = [System.Drawing.Color]::FromArgb(19,19,24)
$LINE = [System.Drawing.Color]::FromArgb(42,42,52)
$INK  = [System.Drawing.Color]::FromArgb(232,234,241)
$GREY = [System.Drawing.Color]::FromArgb(146,152,164)
$DIM  = [System.Drawing.Color]::FromArgb(104,110,122)
$GOLD = [System.Drawing.Color]::FromArgb(212,175,90)
$CRIM = [System.Drawing.Color]::FromArgb(176,23,34)

# 分组：[组名, 英文, 图标集(中文名, lucide 名, 颜色)]
$groups = @(
 @{ n='目录与源'; e='SOURCE'; items=@(
   @('选择目录','folder-search',$INK), @('扫描','radar',$CRIM), @('预览文件','eye',$INK), @('排除','filter',$INK)) },
 @{ n='整理核心'; e='ORGANIZE'; items=@(
   @('归类','folder-tree',$INK), @('分组','boxes',$INK), @('重命名','file-pen',$INK), @('去重','copy-check',$INK)) },
 @{ n='执行控制'; e='RUN'; items=@(
   @('开始','play',$GOLD), @('暂停','pause',$INK), @('停止','square',$INK), @('定时','calendar-clock',$INK)) },
 @{ n='规则与脚本'; e='RULE'; items=@(
   @('规则','braces',$INK), @('脚本','file-code',$INK), @('日志','terminal',$INK), @('参数','sliders-horizontal',$INK)) },
 @{ n='输出与人'; e='OUTPUT'; items=@(
   @('报告','file-spreadsheet',$INK), @('导出','download',$INK), @('立绘','image',$INK), @('版本切换','git-branch',$GOLD)) }
)

$W = 1400
$rowH = 150
$H = 60 + 46 + $groups.Count * $rowH + 56
$bmp = New-Object System.Drawing.Bitmap -ArgumentList @($W,$H)
$script:gr = [System.Drawing.Graphics]::FromImage($bmp)
$script:gr.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$script:gr.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
$script:gr.Clear($BG)

function DLine { param($x1,$y1,$x2,$y2,$col=$LINE) $p = New-Object System.Drawing.Pen -ArgumentList @($col,[single]1); $script:gr.DrawLine($p,$x1,$y1,$x2,$y2); $p.Dispose() }
function Txt {
    param($s,$x,$y,$fam,$size,$col,$style=$null)
    if (-not $style) { $style = [System.Drawing.FontStyle]::Regular }
    $f  = New-Object System.Drawing.Font -ArgumentList @($fam,[single]$size,$style,[System.Drawing.GraphicsUnit]::Pixel)
    $br = New-Object System.Drawing.SolidBrush -ArgumentList @($col)
    $script:gr.DrawString($s, $f, $br, [single]$x, [single]$y)
    $f.Dispose(); $br.Dispose()
}

Txt '界面图标方案  /  BUSINESS ICONS' 48 30 $fMed 15 $GREY
DLine 48 58 1352 58
$sub = '按界面语境重新选的一组，不是通用图标墙 · Lucide v1.86（ISC，商用无限制）'
Txt $sub 48 70 $fReg 13 $DIM

$y = 118
foreach ($g in $groups) {
    # 分组左栏
    Txt $g.n 48 ($y + 26) $fMed 17 $INK
    Txt $g.e 48 ($y + 50) $fReg 10 $DIM
    DLine 48 ($y + 74) 148 ($y + 74)

    $x = 190
    foreach ($it in $g.items) {
        $cn = $it[0]; $lic = $it[1]; $col = $it[2]
        # 卡片
        $br = New-Object System.Drawing.SolidBrush -ArgumentList @($RAIL)
        $script:gr.FillRectangle($br, $x, $y, 260, 118); $br.Dispose()
        $pen = New-Object System.Drawing.Pen -ArgumentList @($LINE,[single]1)
        $script:gr.DrawRectangle($pen, $x, $y, 260, 118); $pen.Dispose()
        # 图标
        $code = [string][char]$cpmap[$lic]
        Txt $code ($x + 24) ($y + 20) $fIcon 52 $col
        # 文案
        Txt $cn ($x + 104) ($y + 32) $fMed 19 $INK
        Txt $lic ($x + 104) ($y + 60) $fReg 11 $DIM
        $x += 281
    }
    $y += $rowH
}

DLine 48 ($H - 44) 1352 ($H - 44)
$foot = '金色 = 主动作（开始 / 版本切换）　猩红 = 扫描中的活动态　其余为常规描边图标'
Txt $foot 48 ($H - 34) $fReg 12 $GREY

$script:gr.Dispose()
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Output ("saved {0}  {1}x{2}" -f $Out,$W,$H)

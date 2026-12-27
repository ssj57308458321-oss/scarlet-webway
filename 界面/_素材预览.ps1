# 素材预览板：验证字体字重与图标字体可用性，输出 PNG
# 注意：PowerShell 函数调用参数用空格分隔，不能写逗号
param(
    [string]$Out = 'D:\cs复盘文件\整理脚本\界面素材\UI资源\素材预览.png'
)
Add-Type -AssemblyName System.Drawing

$root = 'D:\cs复盘文件\整理脚本\界面素材\UI资源'
$pf = New-Object System.Drawing.Text.PrivateFontCollection
foreach ($f in (Get-ChildItem (Join-Path $root '字体') -Filter *.otf | Sort-Object Name)) { [void]$pf.AddFontFile($f.FullName) }

# 加载顺序固定：0=55 Regular(+85 Bold 样式) 1=65 Medium 2=95 ExtraBold
$famReg = $pf.Families[0]
$famMed = $pf.Families[1]
$famXB  = $pf.Families[2]

$iconPf = New-Object System.Drawing.Text.PrivateFontCollection
[void]$iconPf.AddFontFile((Join-Path $root '图标\lucide\lucide.ttf'))
$iconFam = $iconPf.Families[0]

$cp = Get-Content (Join-Path $root '图标\lucide\codepoints.json') -Raw | ConvertFrom-Json
$hmap = @{}
foreach ($p in $cp.PSObject.Properties) { $hmap[$p.Name] = [int]$p.Value }

$names = @(
 'folder','folder-open','house','image','play','pause','refresh-cw','search','settings','download',
 'upload','check','x','plus','trash-2','lock','eye','layers','palette','sliders-horizontal',
 'terminal','clock','monitor','zap','cpu','database','file-text','pen-tool','wand-2','external-link',
 'chevron-down','arrow-left','arrow-right','maximize-2','minimize-2','power','sun','moon','bell','star',
 'bookmark','filter','list','grid-3x3','layout-dashboard','save','rotate-cw','share-2','copy','undo-2'
) | Where-Object { $hmap.ContainsKey($_) }

$BG   = [System.Drawing.Color]::FromArgb(13,13,17)
$RAIL = [System.Drawing.Color]::FromArgb(19,19,24)
$GOLD = [System.Drawing.Color]::FromArgb(212,175,90)
$LINE = [System.Drawing.Color]::FromArgb(42,42,52)
$INK  = [System.Drawing.Color]::FromArgb(232,234,241)
$GREY = [System.Drawing.Color]::FromArgb(146,152,164)
$CRIM = [System.Drawing.Color]::FromArgb(176,23,34)

$W = 1440; $H = 1040
$bmp = New-Object System.Drawing.Bitmap -ArgumentList @($W,$H)
$G = [System.Drawing.Graphics]::FromImage($bmp)
$G.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$G.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
$G.Clear($BG)

function DrawLine2 { param($x1,$y1,$x2,$y2) $p = New-Object System.Drawing.Pen -ArgumentList @($LINE,[single]1); $G.DrawLine($p,$x1,$y1,$x2,$y2); $p.Dispose() }
function Text2 {
    param($s,$x,$y,$fam,$size,$col,$style = $null)
    if ($null -eq $fam) { Write-Output "[NULL-FAM] '$s'"; return }
    if (-not $style) { $style = [System.Drawing.FontStyle]::Regular }
    $f  = New-Object System.Drawing.Font -ArgumentList @($fam,[single]$size,$style,[System.Drawing.GraphicsUnit]::Pixel)
    $br = New-Object System.Drawing.SolidBrush -ArgumentList @($col)
    $G.DrawString($s, $f, $br, [single]$x, [single]$y)
    $f.Dispose(); $br.Dispose()
}

$t1 = '素材预览  /  ASSET BOARD'
Text2 $t1 48 34 $famMed 15 $GREY
DrawLine2 48 62 1392 62

$t2 = '字体：阿里巴巴普惠体 3.0（永久免费商用）'
Text2 $t2 48 82 $famReg 15 $GREY
$acc = New-Object System.Drawing.SolidBrush -ArgumentList @($CRIM)
$G.FillRectangle($acc, 48, 106, 4, 60); $acc.Dispose()
Text2 '真红合集' 62 96 $famXB 62 $INK
Text2 'SCARLET COLLECTION' 400 128 $famMed 26 $GOLD
$t3 = '版本 2 · 856 × 810 · 2026 / 12 / 03'
Text2 $t3 48 176 $famReg 14 $GREY

$y = 212
$sample = '真红 0123456789 ABCdef'
Text2 '105 / 标题' 48 ($y + 8) $famReg 12 $GREY
Text2 $sample 220 $y $famXB 28 $INK
$y += 48
Text2 '85 Bold / 卡片标题' 48 ($y + 8) $famReg 12 $GREY
Text2 $sample 220 $y $famReg 28 $INK ([System.Drawing.FontStyle]::Bold)
$y += 48
Text2 '65 Medium / 标签' 48 ($y + 8) $famReg 12 $GREY
Text2 $sample 220 $y $famMed 28 $INK
$y += 48
Text2 '55 Regular / 正文' 48 ($y + 8) $famReg 12 $GREY
Text2 $sample 220 $y $famReg 28 $INK
$y += 48

Text2 '正文示例：正在扫描 D:\cs复盘文件，256 个文件待整理，预计剩余 00:12:08。' 48 ($y + 10) $famReg 16 $GREY
Text2 '字形检查：真紅集 ABC 0123456789 鬱 龘 鑫 燚 喆 堃 昇 旻（无方块即字库完整）' 48 ($y + 38) $famReg 16 $GREY
DrawLine2 48 ($y + 76) 1392 ($y + 76)

$iy = $y + 96
$cnt = [int](@($cp.PSObject.Properties).Count)
$head = '图标：Lucide（ISC 许可）  字库共 ' + $cnt + ' 个，此处常用 ' + $names.Count + ' 个'
Text2 $head 48 $iy $famReg 15 $GREY
$iy += 34

$cell = 132; $cols = 10; $iconSize = 34
$rowCount = [math]::Ceiling($names.Count / $cols)
for ($i = 0; $i -lt $names.Count; $i++) {
    $c = $i % $cols
    $r = [math]::Floor($i / $cols)
    $cx = 48 + $c * $cell
    $cy = $iy + $r * 96
    $br = New-Object System.Drawing.SolidBrush -ArgumentList @($RAIL)
    $G.FillRectangle($br, $cx, $cy, ($cell - 12), 84); $br.Dispose()
    $pen2 = New-Object System.Drawing.Pen -ArgumentList @($LINE,[single]1)
    $G.DrawRectangle($pen2, $cx, $cy, ($cell - 12), 84); $pen2.Dispose()
    $glyph = [string][char]$hmap[$names[$i]]
    Text2 $glyph ($cx + 44) ($cy + 12) $iconFam $iconSize $INK
    Text2 $names[$i] ($cx + 8) ($cy + 58) $famReg 11 $GREY
}

DrawLine2 48 ($H - 46) 1392 ($H - 46)
$foot = '字体：阿里巴巴普惠体 3.0（阿里官方，永久免费商用）    图标：Lucide v1.86（ISC） / Font Awesome Free 6.7（CC BY 4.0）'
Text2 $foot 48 ($H - 36) $famReg 12 $GREY

$G.Dispose()
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Output ("saved: {0}  {1}x{2}  icons={3}" -f $Out, $W, $H, $names.Count)

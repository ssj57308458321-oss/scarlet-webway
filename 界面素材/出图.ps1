# 真红网道 UI 装饰素材 - 本地 SD(aki API 7860) 出图
# 用法: .\出图.ps1 -Name corner_gem -W 768 -H 768
# 草稿阶段: 低分辨率、steps 20、不开 Hires; 风格构图拍板后再统一高清。
param(
    [string]$Name = "draft",
    [int]$W = 512,
    [int]$H = 512,
    [int]$Steps = 18,
    [double]$Cfg = 7.0,
    [int]$Seed = -1,
    [int]$Batch = 3,
    [string]$Model = "NoobAI-XL-v1.1.safetensors"
)

$ErrorActionPreference = "Stop"
$api = "http://127.0.0.1:7860/sdapi/v1/txt2img"
$outDir = "D:\cs复盘文件\整理脚本\界面素材\ui装饰\草稿"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

# 素材提示词表: 赛璐璐平涂 + 猩红/暖金配色, 冰青点缀
$prompts = @{
    # 四角角花: 单颗切面宝石 + 小星芒
    "corner_gem" = @{
        positive = "anime cel shading, flat color 2D game UI asset, clean thin line art, one single faceted crystal gem icon, simple symmetric jewel, crimson red gem with warm gold facet highlights, tiny teal sparkle, translucent glowing crystal, bright flat highlight, crimson and gold color scheme, deep dark indigo violet background, vector-like illustration, hard edged shadow"
        negative = "watercolor, painterly, brush stroke, texture, noise, realistic, photo, 3d render, soft shading, gradient wash, dominant blue, dominant purple, green, orange, pink, multicolored clutter, person, girl, character, face, portrait, head, hair, eyes, body, ribbon, wing, feather, brooch, shield, badge, medal, wreath, leaves, crown, hands, armor, multiple gems, cluster, scenery, text, logo, watermark, blurry"
    }
    # 标题徽章: 水晶星形晶章 / 纹章
    "title_badge" = @{
        positive = "fantasy game UI emblem, anime cel shading, flat color, clean line art, symmetric crystal star badge, central crimson faceted gem, warm gold ornamental ring, small teal accent, dark violet pendant, crimson and gold scheme, deep dark indigo violet background, hard edged shadow, magical insignia, clean 2D asset"
        negative = "person, girl, character, face, head, human body, text, letters, logo, watermark, photo, realistic, 3d, watercolor, brush texture, dominant blue, green, orange, pink, cluttered, multiple badges, soft shading"
    }
    # 按钮底托: 横向长条矩形按键
    "button_plate" = @{
        positive = "game UI button bar, anime cel shading, flat color, clean line art, wide horizontal rectangular pill button, rounded rectangle, beveled crimson and deep indigo panel, warm gold top outline, glossy flat highlight, small central gold gem, crimson and gold scheme, plain dark gray background, clean 2D asset, symmetric, landscape orientation"
        negative = "person, girl, character, face, head, hands, text, letters, label, logo, watermark, circle, round, circular badge, compass, medallion, room, interior, chest, scenery, photo, realistic, 3d, watercolor, brush, dominant blue, green, orange, pink, cluttered, soft shading"
    }
    # 背景装饰: 水晶簇氛围
    "bg_cluster" = @{
        positive = "fantasy game background, anime cel shading, flat color, scattered faceted crystal shards and gems, faint crimson and gold magical glow, deep dark indigo violet backdrop, soft sparkle, atmospheric low contrast, dreamy, tiny teal accents, no focal object"
        negative = "person, character, face, text, logo, watermark, bright foreground object, realistic, photo, 3d, watercolor, brush texture, dominant blue, green, orange, pink, cluttered, soft shading"
    }
}

if (-not $prompts.ContainsKey($Name)) {
    Write-Host "未知素材: $Name ; 可选: $($prompts.Keys -join ', ')"
    exit 1
}

$p = $prompts[$Name]
$body = @{
    prompt         = $p.positive
    negative_prompt = $p.negative
    width          = $W
    height         = $H
    steps          = $Steps
    cfg_scale      = $Cfg
    sampler_name    = "DPM++ 2M Karras"
    batch_size     = $Batch
    seed           = $Seed
    override_settings = @{ sd_model_checkpoint = $Model }
} | ConvertTo-Json -Depth 5

Write-Host "出图: $Name  ${W}x${H} steps=$Steps batch=$Batch ..."
$resp = Invoke-RestMethod -Uri $api -Method Post -Body $body -ContentType "application/json" -TimeoutSec 600 -NoProxy

$stamp = Get-Date -Format "HHmmss"
$seeds = @($resp.info.seeds)
for ($i = 0; $i -lt $resp.images.Count; $i++) {
    $bytes = [Convert]::FromBase64String($resp.images[$i])
    $seedVal = if ($seeds.Count -gt $i) { $seeds[$i] } else { "?" }
    $out = Join-Path $outDir ("{0}_{1}_{2}.png" -f $Name, $stamp, $i)
    [IO.File]::WriteAllBytes($out, $bytes)
    Write-Host ("已保存: {0}  seed={1}" -f $out, $seedVal)
}

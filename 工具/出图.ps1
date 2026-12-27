#Requires -Version 5.1
<#
出图.ps1 —— Forge Neo 一键出图（预设档 + LoRA + ADetailer + 放大）
服务：D:\SD\forge\启动-SD-api.bat（端口 7870）

用法示例
  1) 默认 SDXL 出 1 张：
     powershell -ExecutionPolicy Bypass -File 出图.ps1
  2) SD1.5 快速草图 4 张：
     ... -Preset sd15 -Count 4 -Seed 741
  3) SDXL 高清修复 1.5x（不再分块，一张约 70-80 秒）：
     ... -Preset sdxl-hd -HrScale 1.5 -Denoise 0.3
  4) 出图并顺手放大到 1248x1824：
     ... -Preset sdxl -Upscale 1.5
  5) 只出图不出声（供其他脚本调用）：
     ... -Quiet

预设档
  sd15     SD1.5 512x768  22 步  cfg 7   快、便宜，用来试构图
  sdxl     SDXL 832x1216  32 步  cfg 7   出正稿
  sdxl-hd  SDXL 832x1216 + 高清修复 1.5x  一步到位出大图
#>
param(
    [ValidateSet('sd15', 'sdxl', 'sdxl-hd', 'noobai', 'noobai-hd', 'wai', 'wai-hd', 'illustrij', 'illustrij7')]
    [string]$Preset = 'sdxl',

    [string]$Prompt = '',
    [string]$Negative = '',
    [string]$Lora = 'flandre_scarlet',
    [double]$LoraWeight = 0.65,
    [string]$Sampler = 'DPM++ 2M Karras',

    [int]$Seed = -1,
    [int]$Count = 1,
    [switch]$Ad,
    [switch]$Upscale,
    [double]$UpscaleScale = 1.5,

    [int]$Width = 0,
    [int]$Height = 0,
    [int]$Steps = 0,
    [double]$Cfg = 0,
    [double]$HrScale = 1.5,
    [double]$Denoise = 0.3,
    [int]$HrSteps = 12,

    [string]$OutDir = '',
    [int]$Port = 7870,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
$Api = "http://127.0.0.1:$Port"

# ---------------- 预设表 ----------------
$Presets = @{
    'sd15'    = @{ Model = 'anything-v5-PrtRE.safetensors'; W = 512; H = 768;  Steps = 22; Cfg = 7; Hires = $false }
    'sdxl'    = @{ Model = 'AnythingXL_xl.safetensors';     W = 832; H = 1216; Steps = 32; Cfg = 7; Hires = $false }
    'sdxl-hd' = @{ Model = 'AnythingXL_xl.safetensors';     W = 832; H = 1216; Steps = 32; Cfg = 7; Hires = $true }
    'noobai'    = @{ Model = 'NoobAI-XL-v1.1.safetensors';   W = 832; H = 1216; Steps = 28; Cfg = 5; Hires = $false }
    'noobai-hd' = @{ Model = 'NoobAI-XL-v1.1.safetensors';   W = 832; H = 1216; Steps = 28; Cfg = 5; Hires = $true }
    'wai'    = @{ Model = 'WAI-illustrious-v17.safetensors'; W = 832; H = 1216; Steps = 30; Cfg = 5; Hires = $false }
    'wai-hd' = @{ Model = 'WAI-illustrious-v17.safetensors'; W = 832; H = 1216; Steps = 30; Cfg = 5; Hires = $true }
    'illustrij'  = @{ Model = 'illustrij_v15.safetensors';  W = 832; H = 1216; Steps = 28; Cfg = 5; Hires = $false }
    'illustrij7' = @{ Model = 'illustrij_v725D.safetensors'; W = 832; H = 1216; Steps = 28; Cfg = 5; Hires = $false }
}
$P = $Presets[$Preset]

$BasePrompt = @'
chibi, 1girl, flandre scarlet, touhou, blonde short hair, red eyes, white mob cap, red ribbon, red dress, black corset, white frills, crystal wings, hands on hips, full body, solo, grey background, masterpiece, best quality
'@

$BaseNegative = @'
lowres, bad anatomy, bad hands, extra fingers, missing fingers, extra limbs, poorly drawn face, watermark, signature, text, feathered wings, angel wings, 3d, realistic, photorealistic
'@

if ($Prompt -eq '') { $Prompt = $BasePrompt.Trim() }
if ($Negative -eq '') { $Negative = $BaseNegative.Trim() }
if ($Width -eq 0) { $Width = $P.W }
if ($Height -eq 0) { $Height = $P.H }
if ($Steps -eq 0) { $Steps = $P.Steps }
if ($Cfg -eq 0) { $Cfg = $P.Cfg }
if ($OutDir -eq '') { $OutDir = Join-Path $PSScriptRoot '..\界面素材\出图' }
$OutDir = [IO.Path]::GetFullPath($OutDir)
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

# ---------------- 服务健康检查 ----------------
function Test-Api {
    try { Invoke-RestMethod "$Api/sdapi/v1/options" -TimeoutSec 4 | Out-Null; return $true } catch { return $false }
}
if (-not (Test-Api)) {
    Write-Host "[!] 7870 端口没有服务。" -ForegroundColor Yellow
    Write-Host "    请先双击 D:\SD\forge\启动-SD-api.bat（约 45 秒就绪）" -ForegroundColor Yellow
    exit 2
}

# ---------------- 切底模（不同才切） ----------------
$cur = (Invoke-RestMethod "$Api/sdapi/v1/options" -TimeoutSec 10).sd_model_checkpoint
if ($cur -ne $P.Model) {
    $ok = $false
    try {
        $all = Invoke-RestMethod "$Api/sdapi/v1/sd-models" -TimeoutSec 10
        $hit = $all | Where-Object { $_.model_name -eq $P.Model -or $_.title -like "*$($P.Model)*" } | Select-Object -First 1
        if ($hit) {
            $body = @{ sd_model_checkpoint = $hit.title } | ConvertTo-Json
            Invoke-RestMethod "$Api/sdapi/v1/options" -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 180 | Out-Null
            $ok = $true
        }
    } catch { }
    if (-not $ok) {
        Write-Host "[×] 找不到底模 $($P.Model)" -ForegroundColor Red
        Write-Host "    当前: $cur" -ForegroundColor DarkGray
        exit 3
    }
    if (-not $Quiet) { Write-Host "[底模] $cur  ->  $($P.Model)" -ForegroundColor DarkGray }
}

# ---------------- 组装请求 ----------------
$finalPrompt = $Prompt
if ($Lora -ne '' -and $Lora -ne 'none') {
    $finalPrompt = "$Prompt <lora:$($Lora):$LoraWeight>"
}

$payload = @{
    prompt                  = $finalPrompt
    negative_prompt         = $Negative
    width                   = $Width
    height                  = $Height
    steps                   = $Steps
    cfg_scale               = $Cfg
    sampler_name            = $Sampler
    seed                    = $Seed
    batch_size              = 1
    n_iter                  = 1
    save_images             = $false
    send_images             = $true
    enable_hr               = $false
    hr_additional_modules   = @()
}

if ($P.Hires) {
    $payload.enable_hr               = $true
    $payload.hr_scale                = $HrScale
    $payload.hr_upscaler             = 'RealESRGAN_x4plus_anime_6B'
    $payload.hr_second_pass_steps    = $HrSteps
    $payload.denoising_strength      = $Denoise
    $payload.hr_resize_x             = 0
    $payload.hr_resize_y             = 0
}

if ($Ad) {
    $payload.alwayson_scripts = @{
        ADetailer = @{
            args = @(
                $true,
                $false,
                @{
                    ad_model          = 'face_yolov8n.pt'
                    ad_prompt         = 'masterpiece, best quality, detailed face, beautiful eyes'
                    ad_negative_prompt = 'lowres, bad face'
                    ad_confidence      = 0.3
                    ad_mask_blur       = 4
                    ad_denoising_strength = 0.45
                    ad_inpaint_only_masked = $true
                }
            )
        }
    }
}

$body = $payload | ConvertTo-Json -Depth 8

# ---------------- 出图（按张排队） ----------------
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$made = @()
$total = [Diagnostics.Stopwatch]::StartNew()

for ($i = 0; $i -lt $Count; $i++) {
    # 每轮换种子：Seed=-1 交给服务端随机；给了固定种子则逐张 +1，避免出重复图
    if ($Seed -ne -1) { $payload.seed = $Seed + $i }
    $body = $payload | ConvertTo-Json -Depth 8
    $t = [Diagnostics.Stopwatch]::StartNew()
    if (-not $Quiet) {
        Write-Host ("[{0}/{1}] {2} {3}x{4} steps={5} ..." -f ($i + 1), $Count, $Preset, $Width, $Height, $(if ($P.Hires) { "$Steps+h$HrSteps" } else { $Steps })) -ForegroundColor Cyan -NoNewline
    }
    try {
        $r = Invoke-RestMethod "$Api/sdapi/v1/txt2img" -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 900
    } catch {
        Write-Host ""
        Write-Host "[×] 出图失败: $($_.Exception.Message)" -ForegroundColor Red
        exit 4
    }
    $idx = 0
    foreach ($b64 in $r.images) {
        $png = Join-Path $OutDir ("{0}_{1}_{2}_{3}.png" -f $Preset, $stamp, $i, $idx)
        [IO.File]::WriteAllBytes($png, [Convert]::FromBase64String($b64))
        $made += $png
        $idx++
    }
    $info = $r.info | ConvertFrom-Json
    if (-not $Quiet) {
        Write-Host (" 完成 {0}s  seed={1}" -f [math]::Round($t.Elapsed.TotalSeconds, 1), $info.seed) -ForegroundColor Green
    }
}

# ---------------- 可选放大 ----------------
if ($Upscale) {
    foreach ($png in ($made | Select-Object -First 1)) {
        $t = [Diagnostics.Stopwatch]::StartNew()
        $ub = @{
            image                  = [Convert]::ToBase64String([IO.File]::ReadAllBytes($png))
            upscaler_1             = 'RealESRGAN_x4plus_anime_6B'
            upscaling_resize       = $UpscaleScale
            upscaling_crop         = $false
            gfpgan_visibility      = 0
            codeformer_visibility  = 0
        } | ConvertTo-Json
        $u = Invoke-RestMethod "$Api/sdapi/v1/extra-single-image" -Method Post -Body $ub -ContentType 'application/json' -TimeoutSec 600
        $up = $png -replace '\.png$', '_x.png'
        [IO.File]::WriteAllBytes($up, [Convert]::FromBase64String($u.image))
        $made += $up
        if (-not $Quiet) { Write-Host ("[放大] {0}x  {1}s" -f $UpscaleScale, [math]::Round($t.Elapsed.TotalSeconds, 1)) -ForegroundColor Green }
    }
}

# ---------------- 结果 ----------------
$summary = [PSCustomObject]@{
    Preset  = $Preset
    Model   = $P.Model
    Size    = "$Width x $Height$(if ($P.Hires) { " -> hr $HrScale x" } else { '' })"
    LoRA    = $(if ($Lora) { "$Lora @ $LoraWeight" } else { '-' })
    Adetailer = $Ad.IsPresent
    Seconds = [math]::Round($total.Elapsed.TotalSeconds, 1)
    Files   = $made
}
if (-not $Quiet) {
    Write-Host ""
    Write-Host ("总计 {0}s  产出 {1} 张 -> {2}" -f $summary.Seconds, $made.Count, $OutDir) -ForegroundColor White
    $made | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkGray }
}
$summary

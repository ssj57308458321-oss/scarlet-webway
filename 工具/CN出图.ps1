<#  ControlNet 出图（Forge builtin controlnet，txt2img + 参考图控制）
    用法示例：
      .\CN出图.ps1 -Image 'C:\ref.png' -Module depth_anything_v2 -Weight 0.7 -Preset wai -Count 2
    约定：先低清样张（hires 关闭），构图拍板后再走 -Hd 统一高清。
#>
param(
    [Parameter(Mandatory = $true)][string]$Image,
    [string]$Module = 'depth_anything_v2',
    [string]$CnModel = 'controlnet-union-sdxl',
    [double]$Weight = 0.7,
    [double]$GuidanceEnd = 0.7,
    [double]$GuidanceStart = 0.0,
    [ValidateSet('sd15', 'sdxl', 'noobai', 'wai', 'illustrij', 'illustrij7')][string]$Preset = 'wai',
    [string]$Prompt = '',
    [string]$Negative = '',
    [int]$Width = 0,
    [int]$Height = 0,
    [int]$Steps = 0,
    [double]$Cfg = 0,
    [string]$Sampler = 'Euler a',
    [string]$Lora = '',
    [double]$LoraWeight = 0.8,
    [int[]]$Seed = @(1234567),
    [string]$OutDir = '',
    [switch]$Hd,
    [int]$ProcessorRes = 1024,
    [double]$HrScale = 1.5,
    [int]$HrSteps = 12,
    [string]$Api = 'http://127.0.0.1:7870'
)

$Presets = @{
    'sd15'  = @{ Model = 'anything-v5-PrtRE.safetensors'; W = 512;  H = 768;  Steps = 22; Cfg = 7 }
    'sdxl'  = @{ Model = 'AnythingXL_xl.safetensors';     W = 832;  H = 1216; Steps = 32; Cfg = 7 }
    'noobai'= @{ Model = 'NoobAI-XL-v1.1.safetensors';    W = 832;  H = 1216; Steps = 28; Cfg = 5 }
    'wai'   = @{ Model = 'WAI-illustrious-v17.safetensors'; W = 832; H = 1216; Steps = 30; Cfg = 5 }
    'illustrij'  = @{ Model = 'illustrij_v15.safetensors'; W = 832; H = 1216; Steps = 28; Cfg = 5 }
    'illustrij7' = @{ Model = 'illustrij_v725D.safetensors'; W = 832; H = 1216; Steps = 28; Cfg = 5 }
}
$P = $Presets[$Preset]

$BasePrompt = @'
chibi, 1girl, flandre scarlet, touhou, blonde short hair, red eyes, white mob cap, red ribbon, red dress, black corset, white frills, crystal wings, colorful crystal wings, standing on wooden crate, black background, dramatic lighting, strong light source, full body, solo, detailed, masterpiece, best quality
'@
$BaseNegative = @'
lowres, bad anatomy, bad hands, extra fingers, missing fingers, extra limbs, poorly drawn face, watermark, signature, text, feathered wings, angel wings, 3d, realistic, photorealistic, grey background
'@

if ($Prompt -eq '') { $Prompt = $BasePrompt.Trim() }
if ($Negative -eq '') { $Negative = $BaseNegative.Trim() }
if ($Width -eq 0) { $Width = $P.W }
if ($Height -eq 0) { $Height = $P.H }
if ($Steps -eq 0) { $Steps = $P.Steps }
if ($Cfg -eq 0) { $Cfg = $P.Cfg }
if ($OutDir -eq '') { $OutDir = Join-Path $PSScriptRoot '..\界面素材\出图\cn' }
$OutDir = [IO.Path]::GetFullPath($OutDir)
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

try { Invoke-RestMethod "$Api/sdapi/v1/options" -TimeoutSec 4 | Out-Null }
catch { Write-Host '[!] 7870 没有服务，先跑 D:\SD\forge\启动-SD-api.bat' -ForegroundColor Yellow; exit 2 }

$ml = (Invoke-RestMethod "$Api/controlnet/model_list" -TimeoutSec 15).model_list
if (-not ($ml -contains $CnModel)) { Write-Host "[!] ControlNet 模型未加载: $CnModel （现有: $($ml -join ',')）" -ForegroundColor Yellow; exit 3 }

$imgBytes = [IO.File]::ReadAllBytes((Resolve-Path $Image))
$imgB64 = [Convert]::ToBase64String($imgBytes)

$promptFinal = $Prompt
if ($Lora -ne '') { $promptFinal = "$Prompt <lora:$($Lora):$LoraWeight>" }

$cnUnit = [ordered]@{
    enabled          = $true
    module           = $Module
    model            = $CnModel
    weight           = $Weight
    image            = @{ image = $imgB64; mask = $null }
    resize_mode      = 1
    processor_res    = $ProcessorRes
    threshold_a      = 64
    threshold_b      = 64
    guidance_start   = $GuidanceStart
    guidance_end     = $GuidanceEnd
    pixel_perfect    = $true
    control_mode     = 0
    low_vram         = $false
    hr_option        = 0
}

$sw = [Diagnostics.Stopwatch]::StartNew()
$i = 0
foreach ($sd in $Seed) {
    $i++
    $payload = [ordered]@{
        prompt                  = $promptFinal
        negative_prompt         = $Negative
        width                   = $Width
        height                  = $Height
        steps                   = $Steps
        cfg_scale               = $Cfg
        sampler_name            = $Sampler
        seed                    = $sd
        batch_size              = 1
        n_iter                  = 1
        override_settings       = @{ sd_model_checkpoint = $P.Model }
        override_settings_restore_afterwards = $true
        alwayson_scripts        = @{ controlnet = @{ args = @($cnUnit) } }
    }
    if ($Hd) {
        $payload.enable_hr = $true
        $payload.hr_scale = $HrScale
        $payload.hr_upscaler = 'RealESRGAN_x4plus_anime_6B'
        $payload.hr_second_pass_steps = $HrSteps
        $payload.denoising_strength = 0.45
        $payload.hr_additional_modules = @()
    }

    Write-Host ("[{0}/{1}] {2} {3}x{4} seed={5} cn={6}@w{7}..." -f $i, $Seed.Count, $Preset, $Width, $Height, $sd, $Module, $Weight) -ForegroundColor Cyan -NoNewline
    $t0 = Get-Date
    try {
        $r = Invoke-RestMethod "$Api/sdapi/v1/txt2img" -Method Post -Body ($payload | ConvertTo-Json -Depth 12) -ContentType 'application/json' -TimeoutSec 900
    }
    catch {
        Write-Host ' 失败' -ForegroundColor Red
        Write-Host ('  ' + $_.Exception.Message) -ForegroundColor DarkGray
        continue
    }
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    for ($k = 0; $k -lt $r.images.Count; $k++) {
        $suffix = if ($r.images.Count -gt 1) { "_$k" } else { '' }
        $out = Join-Path $OutDir ("cn_{0}_{1}{2}.png" -f $Preset, $stamp, $suffix)
        [IO.File]::WriteAllBytes($out, [Convert]::FromBase64String($r.images[$k]))
        Write-Host ("   {0:F1}s -> {1}" -f ((Get-Date) - $t0).TotalSeconds, $out) -ForegroundColor Green
    }
}
$sw.Stop()
Write-Host ("完成，用时 {0:F0}s" -f $sw.Elapsed.TotalSeconds) -ForegroundColor Yellow

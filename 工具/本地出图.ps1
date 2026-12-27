# 本地 Stable Diffusion 出图（走 A1111 API，不消耗云端额度）
# 用法示例：
#   powershell.exe -File 本地出图.ps1 -Prompt "chibi, 1girl ..." -Width 512 -Height 768
#   powershell.exe -File 本地出图.ps1 -Prompt "..." -Ref "D:\...\芙兰朵露_立绘.png" -Weight 0.5
param(
    [Parameter(Mandatory = $true)][string]$Prompt,
    [string]$Negative = 'lowres, bad anatomy, bad hands, extra fingers, watermark, text, worst quality, jpeg artifacts, multiple girls',
    [int]$Width = 512,
    [int]$Height = 768,
    [int]$Steps = 24,
    [double]$Cfg = 7,
    [string]$Sampler = 'DPM++ 2M Karras',
    [int]$Seed = -1,
    [string]$Ref = '',
    [double]$Weight = 0.6,
    [string]$Model = 'anything-v5-PrtRE.safetensors',
    [string]$OutDir = '',
    [int]$Batch = 1
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$Root = 'D:\SD\sd-webui-aki\sd-webui-aki-v4.7\sd-webui-aki-v4.7'
$Api = 'http://127.0.0.1:7860'
if (-not $OutDir) { $OutDir = Join-Path $PSScriptRoot '..\界面素材' }
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir | Out-Null }

function Test-Api {
    try { $o = Invoke-RestMethod -Uri "$Api/sdapi/v1/options" -TimeoutSec 3; return $o } catch { return $null }
}

# 1) 服务没起来就拉起来（首次约 40 秒）
$opt = Test-Api
if (-not $opt) {
    Write-Host 'SD 服务未运行，正在启动（首次约 40 秒）...'
    $env:HF_ENDPOINT = 'https://hf-mirror.com'
    $env:GIT_PYTHON_GIT_EXECUTABLE = Join-Path $Root 'git\cmd\git.exe'
    $env:GIT_PYTHON_REFRESH = 'quiet'
    $ckpt = Join-Path $Root "models\Stable-diffusion\$Model"
    $log = Join-Path $Root '..\..\_webui_script.log'
    Start-Process -FilePath (Join-Path $Root 'python\python.exe') -WindowStyle Hidden `
        -ArgumentList @((Join-Path $Root 'launch.py'), '--skip-install', '--skip-prepare-environment', '--api', '--xformers',
                        '--port', '7860', '--ckpt', $ckpt, '--no-half-vae', '--skip-python-version-check', '--skip-torch-cuda-test') `
        -WorkingDirectory $Root -RedirectStandardOutput $log -RedirectStandardError "$log.err" | Out-Null
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Seconds 5
        $opt = Test-Api
        if ($opt) { break }
    }
    if (-not $opt) { throw "SD 服务 200 秒内未就绪，看日志：$log" }
}
Write-Host ("当前模型: " + $opt.sd_model_checkpoint)

# 2) 拼请求
$body = @{
    prompt          = $Prompt
    negative_prompt = $Negative
    steps           = $Steps
    width           = $Width
    height          = $Height
    cfg_scale       = $Cfg
    sampler_name    = $Sampler
    seed            = $Seed
    batch_size      = $Batch
}
if ($Ref -and (Test-Path -LiteralPath $Ref)) {
    $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Ref)))
    $body.alwayson_scripts = @{ ControlNet = @{ args = @(@{
        enabled       = $true
        image         = $b64
        module        = 'ip-adapter_clip_sd15'
        model         = 'ip-adapter_sd15 [dbbc7cfe]'
        weight        = $Weight
        guidance_end  = 1.0
        resize_mode   = 1
        processor_res = 512
    }) } }
}
$json = $body | ConvertTo-Json -Depth 8

# 3) 出图
$t0 = Get-Date
$r = Invoke-RestMethod -Uri "$Api/sdapi/v1/txt2img" -Method Post -Body $json -ContentType 'application/json' -TimeoutSec 900
$sec = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
for ($k = 0; $k -lt $r.images.Count; $k++) {
    $name = if ($r.images.Count -eq 1) { "本地出图_$stamp.png" } else { "本地出图_${stamp}_$k.png" }
    $p = Join-Path $OutDir $name
    [IO.File]::WriteAllBytes($p, [Convert]::FromBase64String($r.images[$k]))
    Write-Host ("已保存: " + (Resolve-Path $p))
}
Write-Host ("耗时: $sec s（本机生成，不消耗云端额度）")

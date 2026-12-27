#Requires -Version 5.1
<#
下载模型.ps1 —— HF 镜像大文件下载（aria2 多连接 + 断点续传）

为什么不用浏览器/Invoke-WebRequest：
  单连接在国内链路常被限到 0.3 MB/s 左右；aria2 开 16 连接实测能到 ~22 MB/s。

用法
  # 1) 下指定仓库里的指定文件（默认落到 SD 的 Stable-diffusion 目录）
  powershell -ExecutionPolicy Bypass -File 下载模型.ps1 `
      -Repo "Laxhar/noobai-XL-1.1" -File "NoobAI-XL-v1.1.safetensors"

  # 2) 下 LoRA（自动落到 Lora 目录）
  powershell ... -Repo "someuser/some-lora" -File "xxx.safetensors" -Kind Lora

  # 3) 只下到别处、不改名
  powershell ... -Repo "..." -File "..." -Kind Raw -OutDir "D:\SD\_tmp"

  # 4) 断了重跑同一条命令即可续传（.aria2 控制文件还在就自动接上）

  # 5) 整仓库并行下载（diffusers 目录那种，替代 hfd.sh；-Flat 则不保留子目录）
  powershell ... -Repo "Laxhar/noobai-XL-1.1" -All -Kind Raw -Jobs 3
  powershell ... -Repo "..." -All -Pattern "*.safetensors" -Flat -OutDir "D:\SD\_x"

说明
  - 走 https://hf-mirror.com（国内可直连，不必挂 VPN）
  - -x/-s 连接数与分段数，默认 16；-k 最小分段 8M
  - gated 仓库（如官方 NoobAI-XL）需要 -Token，且要先去网页接受协议
  - civitai 的 /api/download 走 aria2 也能试，但当前节点常超时，不作首选
#>
param(
    [Parameter(Mandatory = $true)][string]$Repo,
    [string]$File = '',

    [ValidateSet('Checkpoint', 'Lora', 'Raw')]
    [string]$Kind = 'Checkpoint',

    # 整仓库多文件并行下载（diffusers 目录那种，替代 hfd.sh）
    [switch]$All,
    [string]$Pattern = '*.safetensors',
    [int]$Jobs = 3,
    [switch]$Flat,

    [string]$OutDir = '',
    [string]$Rename = '',
    [string]$Token = '',
    [int]$Split = 16,
    [string]$MinSplit = '1M',
    [string]$Mirror = 'https://hf-mirror.com',
    [switch]$SingleSource
)

$ErrorActionPreference = 'Stop'

# ---------------- 定位 aria2 ----------------
$aria = (Get-Command aria2c -ErrorAction SilentlyContinue).Source
if (-not $aria) {
    $cand = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" -Recurse -Filter 'aria2c.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cand) { $aria = $cand.FullName }
}
if (-not $aria) {
    Write-Host "[×] 没有 aria2c。先装：winget install --id aria2.aria2 -e" -ForegroundColor Red
    exit 2
}

# ---------------- 落地目录 ----------------
$AkiModels = 'D:\SD\sd-webui-aki\sd-webui-aki-v4.7\sd-webui-aki-v4.7\models'
if ($OutDir -eq '') {
    switch ($Kind) {
        'Checkpoint' { $OutDir = Join-Path $AkiModels 'Stable-diffusion' }
        'Lora'       { $OutDir = Join-Path $AkiModels 'Lora' }
        'Raw'        { $OutDir = 'D:\SD\_dl' }
    }
}
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

# ---------------- 整仓库模式 ----------------
if ($All) {
    $headers = @{}
    if ($Token -ne '') { $headers['Authorization'] = "Bearer $Token" }
    # 镜像对"未被缓存过"的仓库会回 308 指向 huggingface.co，而 Windows PowerShell 5.1 不自动跟 308，
    # 这里手动跟一次跳转；跳转到官方域名时需要 VPN 在线。
    $info = $null
    $apiUrl = "$Mirror/api/models/$Repo"
    $hops = 0
    while ($true) {
        try { $info = Invoke-RestMethod $apiUrl -Headers $headers -TimeoutSec 30; break }
        catch {
            $resp = $_.Exception.Response
            $loc = if ($resp) { $resp.Headers['Location'] } else { $null }
            if ($loc -and $loc.ToString().StartsWith('http') -and $hops -lt 2) {
                $apiUrl = $loc.ToString()
                $hops++
                Write-Host "[跳转] 清单接口 → $apiUrl" -ForegroundColor DarkGray
                continue
            }
            Write-Host "[×] 取不到仓库清单：$($_.Exception.Message)" -ForegroundColor Red
            exit 3
        }
    }
    $files = $info.siblings.rfilename | Where-Object { $_ -like $Pattern }
    if ($files.Count -eq 0) {
        Write-Host "[×] 仓库里没有匹配 $Pattern 的文件" -ForegroundColor Red
        exit 4
    }

    $root = Join-Path $OutDir ($Repo -replace '[/\\]', '_')
    Write-Host "[仓] $Repo  →  $($files.Count) 个文件，并发 $Jobs" -ForegroundColor Cyan
    $files | ForEach-Object { Write-Host "     $_" -ForegroundColor DarkGray }

    $sw = [Diagnostics.Stopwatch]::StartNew()
    $queue = [System.Collections.Queue]::new()
    foreach ($f in $files) {
        $rel = if ($Flat) { Split-Path $f -Leaf } else { $f -replace '/', '\' }
        $dst = Join-Path $root $rel
        if (Test-Path $dst) { Write-Host "[=] 已有，跳过 $rel" -ForegroundColor Yellow; continue }
        $d = Split-Path $dst -Parent
        if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
        $queue.Enqueue(@{ f = $f; dst = $dst; d = $d })
    }

    $running = @()
    $failed = @()
    while ($queue.Count -gt 0 -or $running.Count -gt 0) {
        while ($running.Count -lt $Jobs -and $queue.Count -gt 0) {
            $item = $queue.Dequeue()
            $uris = @("$Mirror/$Repo/resolve/main/$($item.f)")
            if (-not $SingleSource) { $uris += "https://huggingface.co/$Repo/resolve/main/$($item.f)" }
            $a = @(
                '-x', $Split, '-s', $(if ($uris.Count -gt 1) { $Split * 2 } else { $Split }), '-k', $MinSplit,
                '--file-allocation=none', '--auto-file-renaming=false', '--continue=true',
                '--max-tries=5', '--retry-wait=5', '--timeout=30',
                '--console-log-level=error', '--summary-interval=15',
                '-d', $item.d, '-o', (Split-Path $item.dst -Leaf)
            )
            if ($Token -ne '') { $a += @('--header', "Authorization: Bearer $Token") }
            $a += $uris
            $p = Start-Process -FilePath $aria -ArgumentList $a -PassThru -WindowStyle Hidden
            $p | Add-Member -NotePropertyName dst -NotePropertyValue $item.dst -Force
            $running += $p
        }
        foreach ($p in ($running | Where-Object { $_.HasExited })) {
            if ($p.ExitCode -ne 0) { $failed += $p.dst }
            else { Write-Host ("[✓] {0:N0} MB  {1}" -f ((Get-Item $p.dst -ErrorAction SilentlyContinue).Length / 1MB), (Split-Path $p.dst -Leaf)) -ForegroundColor Green }
        }
        $running = @($running | Where-Object { -not $_.HasExited })
        if ($running.Count -ge $Jobs) { Start-Sleep 2 } elseif ($queue.Count -gt 0) { Start-Sleep 1 } else { Start-Sleep 2 }
    }

    Write-Host ""
    Write-Host ("[完成] 用时 {0:N1} 分钟 → {1}" -f $sw.Elapsed.TotalMinutes, $root) -ForegroundColor White
    if ($failed.Count -gt 0) {
        Write-Host "[×] 失败 $($failed.Count) 个（断点已保留，重跑可续传）：" -ForegroundColor Red
        $failed | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
        exit 5
    }
    if ($Kind -ne 'Raw') {
        try {
            if ($Kind -eq 'Checkpoint') { Invoke-RestMethod 'http://127.0.0.1:7870/sdapi/v1/refresh-checkpoints' -Method Post -TimeoutSec 60 | Out-Null }
            if ($Kind -eq 'Lora') { Invoke-RestMethod 'http://127.0.0.1:7870/sdapi/v1/refresh-loras' -Method Post -TimeoutSec 60 | Out-Null }
            Write-Host "[刷新] Forge 模型列表已更新" -ForegroundColor DarkGray
        } catch { Write-Host "[刷新] 7870 没起服务，下次启动会自动扫描" -ForegroundColor DarkGray }
    }
    exit 0
}

if ($File -eq '') {
    Write-Host "[×] 单文件模式必须给 -File；要下一个仓库的文件请加 -All" -ForegroundColor Red
    exit 2
}

$name = if ($Rename -ne '') { $Rename } else { Split-Path $File -Leaf }
$target = Join-Path $OutDir $name
if (Test-Path $target) {
    Write-Host "[=] 目标已存在，跳过：$target" -ForegroundColor Yellow
    Write-Host "    （要重下请先自己删掉它）" -ForegroundColor DarkGray
    exit 0
}

$url = "$Mirror/$Repo/resolve/main/$File"
# 多源：hf-mirror 与官方 huggingface.co 各开 -x 条连接，同一分块谁先到用谁（内容一致才安全）
$uris = @($url)
if (-not $SingleSource) { $uris += "https://huggingface.co/$Repo/resolve/main/$File" }
Write-Host "[源] $($uris -join '  +  ')" -ForegroundColor DarkGray
Write-Host "[存] $target" -ForegroundColor DarkGray
Write-Host "[参] -x $Split -s $Split -k $MinSplit" -ForegroundColor DarkGray

# ---------------- 下载 ----------------
$sCount = if ($uris.Count -gt 1) { $Split * 2 } else { $Split }
$args = @(
    "-x", $Split,
    "-s", $sCount,
    "-k", $MinSplit,
    "--file-allocation=none",
    "--auto-file-renaming=false",
    "--allow-overwrite=false",
    "--continue=true",
    "--max-tries=5",
    "--retry-wait=5",
    "--timeout=30",
    "--console-log-level=warn",
    "--summary-interval=10",
    "-d", $OutDir,
    "-o", $name
)
if ($Token -ne '') { $args += @("--header", "Authorization: Bearer $Token") }
$args += $uris

$sw = [Diagnostics.Stopwatch]::StartNew()
& $aria @args
$code = $LASTEXITCODE

if ($code -ne 0) {
    Write-Host "[×] aria2 退出码 $code（4xx/超时常见；gated 仓库请带 -Token）" -ForegroundColor Red
    Write-Host "    断点已保留，重跑同一条命令可续传。" -ForegroundColor Yellow
    exit $code
}

$size = (Get-Item $target).Length
Write-Host ("[✓] 完成 {0:N0} MB，用时 {1:N1} 分钟 → {2}" -f ($size / 1MB), ($sw.Elapsed.TotalMinutes), $target) -ForegroundColor Green

# ---------------- 刷新 SD 的模型列表 ----------------
if ($Kind -ne 'Raw') {
    try {
        $api = 'http://127.0.0.1:7870'
        if ($Kind -eq 'Checkpoint') { Invoke-RestMethod "$api/sdapi/v1/refresh-checkpoints" -Method Post -TimeoutSec 60 | Out-Null }
        if ($Kind -eq 'Lora')       { Invoke-RestMethod "$api/sdapi/v1/refresh-loras" -Method Post -TimeoutSec 60 | Out-Null }
        Write-Host "[刷新] Forge 模型列表已更新（服务在跑才有效）" -ForegroundColor DarkGray
    } catch {
        Write-Host "[刷新] 7870 没起服务，下次启动会自动扫描" -ForegroundColor DarkGray
    }
}

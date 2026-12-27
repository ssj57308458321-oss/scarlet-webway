# 引擎指纹扫描 v2：对真红合集每条目录做文件层判定
$ErrorActionPreference = 'SilentlyContinue'
$listPath = 'D:\cs复盘文件\整理脚本\输出\主程序清单_最新.json'
$outPath  = 'D:\cs复盘文件\整理脚本\输出\引擎指纹.json'

$raw = [System.IO.File]::ReadAllText($listPath, [System.Text.Encoding]::UTF8)
$list = $raw | ConvertFrom-Json

$res = New-Object System.Collections.ArrayList

foreach ($g in $list) {
    $dir  = [string]$g.目录
    $slot = [string]$g.槽位
    $e = [ordered]@{
        槽位=$slot; 目录=$dir; 存在=$false; 引擎='目录缺失'; 可抽='不能'; 回填方式=''; 证据=''; 文件数=0
    }
    if (-not (Test-Path -LiteralPath $dir)) { [void]$res.Add([pscustomobject]$e); continue }
    $e.存在 = $true

    $all = @(Get-ChildItem -LiteralPath $dir -Recurse -Depth 5 -File -ErrorAction SilentlyContinue)
    $e.文件数 = $all.Count
    if ($e.文件数 -eq 0) { $e.引擎='空目录'; [void]$res.Add([pscustomobject]$e); continue }

    $cnt = @{}
    foreach ($f in $all) { $x = $f.Extension.ToLower(); if ($x) { $cnt[$x] = 1 + [int]($cnt[$x]) } }
    $nm = @{}
    foreach ($f in $all) { $n = $f.Name.ToLower(); $nm[$n] = 1 + [int]($nm[$n]) }

    $C = { param($k) [int]$(if ($cnt.ContainsKey($k)) { $cnt[$k] } else { 0 }) }
    $N = { param($k) [int]$(if ($nm.ContainsKey($k))  { $nm[$k] }  else { 0 }) }
    $ev = New-Object System.Collections.ArrayList
    $engine='未识别'; $can='不能'; $back=''

    $cRpy=&$C '.rpy'; $cRpyc=&$C '.rpyc'; $cRpa=&$C '.rpa'; $cXp3=&$C '.xp3'
    $cKs=&$C '.ks'; $cScn=&$C '.scn'
    $cRgss=(&$C '.rgss3a')+(&$C '.rgssad')+(&$C '.rgss2a')
    $cRv=&$C '.rvdata2'; $cRx=&$C '.rxdata'; $cDat=&$C '.dat'; $cArc=&$C '.arc'; $cDll=&$C '.dll'
    $cJson=&$C '.json'; $cPak=&$C '.pak'
    $nUnity=&$N 'unityplayer.dll'; $nGasm=&$N 'gameassembly.dll'
    $nNw=(&$N 'package.nw')+(&$N 'app.asar')
    $prog=[string]$g.主程序

    # 目录探测
    $hasWwwData   = Test-Path -LiteralPath (Join-Path $dir 'www\data\System.json')
    $hasDataSys   = Test-Path -LiteralPath (Join-Path $dir 'data\System.json')
    $hasWolfData  = (Test-Path -LiteralPath (Join-Path $dir 'Data')) -or (Test-Path -LiteralPath (Join-Path $dir 'data'))
    $hasTyrano    = (Test-Path -LiteralPath (Join-Path $dir 'tyrano')) -or ($cKs -gt 0 -and $hasDataSys)
    $hasGameIni   = (Test-Path -LiteralPath (Join-Path $dir 'Game.ini')) -or (Test-Path -LiteralPath (Join-Path $dir 'RPG_RT.ini'))

    if ($hasWwwData) {
        $engine='RPG Maker MV'; $can='能（已支持）'; $back='www\data 替换'
        [void]$ev.Add('www\data\System.json')
    } elseif ($hasDataSys -and $cRpy -eq 0) {
        $engine='RPG Maker MZ'; $can='能（已支持）'; $back='data 替换'
        [void]$ev.Add('data\System.json')
    } elseif ($cRpy -gt 0) {
        $engine='RenPy 源码'; $can='能（直接）'; $back='改 .rpy / tl 包'
        [void]$ev.Add("rpy=$cRpy"); if($cRpa-gt0){[void]$ev.Add("rpa=$cRpa")}
    } elseif ($cRpa -gt 0) {
        $engine='RenPy 打包'; $can='能（解包）'; $back='rpatool → tl 包'
        [void]$ev.Add("rpa=$cRpa"); if($cRpyc-gt0){[void]$ev.Add("rpyc=$cRpyc")}
    } elseif ($cXp3 -gt 0) {
        $engine='KiriKiri'; $can='能（解包）'; $back='loose + AfterInit2.tjs'
        [void]$ev.Add("xp3=$cXp3"); if($cKs-gt0){[void]$ev.Add("ks=$cKs")} if($cScn-gt0){[void]$ev.Add("scn=$cScn")}
    } elseif ($cRgss -gt 0) {
        $engine='RM VX/VA 打包'; $can='能（解包）'; $back='R3EXS 解 rgss3a'
        [void]$ev.Add("rgss=$cRgss"); if($cRv-gt0){[void]$ev.Add("rvdata2=$cRv")}
    } elseif ($cRv -gt 0) {
        $engine='RM 解包目录'; $can='能（直接）'; $back='rvdata2 → JSON'
        [void]$ev.Add("rvdata2=$cRv")
    } elseif ($cRx -gt 0) {
        $engine='RM XP/VX 解包'; $can='能（直接）'; $back='rxdata → Marshal'
        [void]$ev.Add("rxdata=$cRx")
    } elseif ($nUnity -gt 0 -and $nGasm -gt 0) {
        $engine='Unity IL2CPP'; $can='难'; $back=''
        [void]$ev.Add('UnityPlayer.dll + GameAssembly.dll')
    } elseif ($nUnity -gt 0) {
        $engine='Unity Mono'; $can='可能'; $back='ILSpy 读 Assembly-CSharp'
        [void]$ev.Add('UnityPlayer.dll'); if($cDll-gt0){[void]$ev.Add("dll=$cDll")}
    } elseif ($prog -match 'shipping\.exe$' -or $cPak -gt 0) {
        $engine='Unreal'; $can='难'; [void]$ev.Add("pak=$cPak")
    } elseif ($nNw -gt 0) {
        $engine='NW.js 套壳'; $can='看情况'; [void]$ev.Add("nw=$nNw")
    } elseif ($hasTyrano) {
        $engine='TyranoBuilder'; $can='能'; $back='scenario/*.ks 明文'
        [void]$ev.Add("ks=$cKs")
    } elseif ($cArc -gt 0 -and ((&$N 'advhd.exe') -gt 0)) {
        $engine='AliceSoft'; $can='难'; [void]$ev.Add("arc=$cArc")
    } elseif ($hasWolfData -and $cDat -gt 0) {
        $engine='Wolf RPG'; $can='可能'; $back='Data/*.dat'
        [void]$ev.Add("dat=$cDat")
    } elseif ($cKs -gt 0) {
        $engine='KAG 脚本目录'; $can='能（直接）'; $back='改 .ks'
        [void]$ev.Add("ks=$cKs")
    } else {
        $top = $cnt.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 4
        [void]$ev.Add('top: ' + (($top | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' '))
        if ($hasGameIni) { [void]$ev.Add('有 Game.ini') }
    }

    $e.引擎=$engine; $e.可抽=$can; $e.回填方式=$back; $e.证据=($ev -join '; ')
    [void]$res.Add([pscustomobject]$e)
}

[System.IO.File]::WriteAllText($outPath, ($res | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($true)))
"总条目: $($res.Count)"
$res | Group-Object 引擎 | Sort-Object Count -Descending |
    Select-Object @{n='引擎';e={$_.Name}}, @{n='条数';e={$_.Count}} |
    Format-Table -AutoSize | Out-String -Width 40
"已写入: $outPath"

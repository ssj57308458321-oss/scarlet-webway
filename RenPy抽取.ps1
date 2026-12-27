# Ren'Py 原文抽取器 v2：扫描 Ren'Py 游戏的 .rpy，导出可翻译清单
# 关键：说话人必须在 Character 定义白名单里，避免把 style 属性误当对话
$ErrorActionPreference = 'Stop'
$Manifest = 'D:\cs复盘文件\整理脚本\输出\引擎指纹.json'
$OutTsv   = 'D:\cs复盘文件\整理脚本\输出\RenPy原文.tsv'
$OutStat  = 'D:\cs复盘文件\整理脚本\输出\RenPy抽取统计.json'

$finger = [System.IO.File]::ReadAllText($Manifest, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
$targets = @($finger | Where-Object { $_.引擎 -match 'RenPy' -and $_.存在 })

# 行首关键字：这些不是对话
$cmdRx = '^\s*(?:$|\$|#|scene\s|show\s|hide\s|play\s|stop\s|queue\s|voice\s|image\s|define\s|default\s|transform\s|style\s|screen\s|init\s|python\s|label\s|jump\s|call\s|return\b|while\s|for\s|if\s|elif\s|else\s*:|pass\b|nvl\s|pause\s|with\s|at\s|behind\s|onlayer\s|as\s|expression\s|renpy\.|config\.|old\s|new\s)'
# 对话：可选说话人 + 双引号字符串（支持 \" 转义）
# 说话人两种写法：变量名（e "..."）或字符串（"{color=#F00}Alice{/color}" "..."），后者是带样式标记的人名
$sayRx = [regex]'(?m)^[ \t]*(?:(?<who>[A-Za-z_][A-Za-z0-9_.]*)[ \t]+|(?<whoq>"(?:\\.|[^"\\\r\n])*")[ \t]*)?(?<open>")[ \t]*(?<txt>(?:\\.|[^"\\\r\n]){1,})[ \t]*"[ \t]*$'
# menu 选项：缩进 + "文本" + 可选 if 条件 + 冒号
$optRx = [regex]'(?m)^[ \t]+(?<open>")[ \t]*(?<txt>(?:\\.|[^"\\\r\n]){1,})[ \t]*"[ \t]*(?:(?:if|unless)[ \t]+.*?)?:[ \t]*$'
# Character 定义
$charRx = [regex]'(?m)^[ \t]*(?:(?:define|default)[ \t]+)?(?<n>[A-Za-z_][A-Za-z0-9_]*)[ \t]*=[ \t]*(?:Character|DynamicCharacter|ADVCharacter|NVLCharacter|SideCharacter)[ \t]*\('

function Clean-Markup([string]$s) {
    $t = $s -replace '\{[^{}]*\}', ''
    $t = $t -replace '\[[^\[\]]*\]', ''
    $t = $t -replace '\\.', ''
    return $t.Trim()
}

$resSuffixRx = '\.(png|jpg|jpeg|webp|gif|bmp|ogg|mp3|wav|opus|flac|ttf|otf|ttc|rpy|rpyc|rpa|mp4|webm|avi|zip|json|bin|dat|txt|webp)$'

$rows = New-Object System.Collections.ArrayList
$stats = New-Object System.Collections.ArrayList

foreach ($g in $targets) {
    $dir = [string]$g.目录
    $slot = [string]$g.槽位
    $slotRows = 0

    $rpy = @(Get-ChildItem -LiteralPath $dir -Recurse -Depth 6 -File -Filter '*.rpy' -ErrorAction SilentlyContinue |
             Where-Object { $_.FullName -notmatch '\\renpy\\common\\' -and $_.FullName -notmatch '\\tl\\' })

    # 一次读入并缓存
    $texts = @{}
    foreach ($f in $rpy) {
        try { $t = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8) } catch { continue }
        if (-not $t) { continue }
        $texts[$f.FullName] = $t.Replace("`r`n", "`n").Replace("`r", "`n")
    }

    # 收集角色变量
    $chars = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($k in $texts.Keys) {
        foreach ($m in $charRx.Matches($texts[$k])) {
            $n = $m.Groups['n'].Value
            if ($n) { [void]$chars.Add($n) }
        }
    }
    foreach ($b in @('narrator','centered','vcentered','extend','say','nvl_narrator','adv')) { [void]$chars.Add($b) }

    foreach ($k in $texts.Keys) {
        $txt = $texts[$k]
        $rel = $k.Substring($dir.Length).TrimStart('\')

        foreach ($rx in @($sayRx, $optRx)) {
            $nl = 0; $pos = 0
            foreach ($m in $rx.Matches($txt)) {
                $seg = $txt.Substring($pos, [Math]::Max(0, $m.Index - $pos))
                $nl += ([regex]::Matches($seg, "`n")).Count
                $pos = $m.Index
                $lineNo = $nl + 1

                $whole = $m.Value
                if ($whole -match $cmdRx) { continue }

                $who = ''
                $literalWho = $false
                if ($m.Groups['who'].Success -and $m.Groups['who'].Value) {
                    $who = $m.Groups['who'].Value
                } elseif ($m.Groups['whoq'].Success) {
                    # 字符串说话人本身就是人名（常带 {color} 标记），只剥样式，不参与 Character 白名单校验
                    $who = [regex]::Replace($m.Groups['whoq'].Value.Trim('"'), '\{[^{}]*\}', '').Trim()
                    $literalWho = $true
                }
                if ($who -ne '' -and -not $literalWho -and -not $chars.Contains($who)) { continue }

                $raw = $m.Groups['txt'].Value
                if ($raw.Length -lt 1) { continue }
                $plain = Clean-Markup $raw
                if ($plain.Length -eq 0) { continue }
                if ($plain -match '^[\d\W_]+$' -and $plain.Length -lt 3) { continue }
                if ($plain -match $resSuffixRx) { continue }
                if ($plain -match '[\/\\]' -and $plain -match '\.(png|jpg|ogg|mp3|wav|ttf)') { continue }

                $type = if ($rx -eq $optRx) { 'menu' } else { 'say' }
                $safeRaw   = $raw   -replace "`t", '\t'
                $safePlain = $plain -replace "`t", '\t'
                [void]$rows.Add([pscustomobject]@{
                    槽位=$slot; 文件=$rel; 行=$lineNo; 类型=$type; 说话人=$who; 原文=$safeRaw; 纯文本=$safePlain
                })
                $slotRows++
            }
        }
    }

    [void]$stats.Add([pscustomobject]@{
        槽位=$slot; 游戏=(Split-Path $dir -Leaf); rpy文件=$rpy.Count; 角色数=$chars.Count; 抽取条数=$slotRows
    })
}

$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine("槽位`t文件`t行`t类型`t说话人`t原文`t纯文本")
foreach ($r in $rows) {
    [void]$sb.AppendLine("$($r.槽位)`t$($r.文件)`t$($r.行)`t$($r.类型)`t$($r.说话人)`t$($r.原文)`t$($r.纯文本)")
}
[System.IO.File]::WriteAllText($OutTsv, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
[System.IO.File]::WriteAllText($OutStat, ($stats | ConvertTo-Json -Depth 3), (New-Object System.Text.UTF8Encoding($true)))

"--- 每条统计 ---"
$stats | Format-Table -AutoSize | Out-String -Width 90
"总抽取条数: $($rows.Count)"
"输出: $OutTsv"

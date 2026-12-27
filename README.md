# 真红网道 / SCARLET WEBWAY

Windows 本地游戏库整理工具：把一堆 `A0001` 这样的槽位目录变成「能查、能启动、能测」的状态。
界面是 PowerShell WinForms 外壳 + C# 自绘控件，后端检索用 Python。

> 本仓库只包含工具代码与界面素材，不包含任何游戏本体、补丁包或站点账号数据。

## 能做什么

| 模块 | 说明 |
| --- | --- |
| 槽位体检 | 盘点所有 `A\d{4}` 槽位：体积、文件数、主程序、待解压包 |
| 批量解压 | 改名 → 验包 → 解外层 → 解内层 → 压平 → 校验 exe，支持并发与重试 |
| 启动测试 | 逐个拉起主程序，判定「正常 / 启动器模式 / 崩溃」 |
| 游戏清单 | 表格化浏览：状态、补丁、引擎、原文/译文句数、体积；支持搜索、筛选、右键菜单 |
| 补丁检索 | 可插拔站点适配器（`sites.json`），统一 HTTP 出口与限速 |
| 桌宠与立绘 | 三档人物版本、表情帧切换、晶翼分层与节点动作 |
| 自测 | UI 冒烟、二级页回归、一键体检脚本（`测试/`） |

## 目录结构

```
图形界面.ps1            主界面（WinForms 外壳，按钮由 任务\ 模块生成）
真红网道.bat / .exe     启动入口（.exe 为 界面\_host.cs 编译的宿主）
界面\                   C# 自绘控件：美化控件.cs / 标题栏暗色.cs / 窗口无框.cs / 骨骼编辑器.cs
任务\ 核心\             功能模块与调度
patch_finder.py         联网检索后端（唯一 HTTP 出口 http_request()）
browser_search.py       浏览器兜底检索
1~5-*.ps1               命令行版流程：体检 / 检索 / 解压 / 启动测试 / 结构归一
lib-解压函数.ps1        解压公共函数
KRKR抽取.py 等          常见引擎文本抽取脚本（KRKR / RenPy / RPG Maker / xp3 / rpa）
界面素材\               立绘、表情、晶翼、UI 资源与字体
测试\                   UI 冒烟 / 二级页回归 / 体检命令行
docs\                   界面审计报告与原项目说明
sites.example.json      站点配置示例
```

## 运行要求

- Windows 10 / 11，PowerShell 5.1 及以上（脚本按 5.1 兼容编写）
- .NET Framework 自带 `Add-Type`，无需额外安装编译工具
- Python 3.12（可选）：补丁检索与联网功能需要，依赖见 `requirements.txt`
- Bandizip 命令行 `bz.exe`（可选）：批量解压使用，路径在 `lib-解压函数.ps1` 中配置

## 快速开始

```bat
:: 图形界面（首次运行请用 -Root 指定你的游戏库根目录）
powershell -NoProfile -ExecutionPolicy Bypass -File 图形界面.ps1 -Root "D:\你的游戏库"

:: 或直接双击 真红网道.bat / 图形界面.bat
```

命令行流程：

```bat
powershell -NoProfile -ExecutionPolicy Bypass -File 1-文件检索.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File 2-批量解压.ps1 -MaxParallel 3
powershell -NoProfile -ExecutionPolicy Bypass -File 3-启动测试.ps1 -WaitSeconds 15
```

## 配置

| 文件 | 说明 |
| --- | --- |
| `sites.json` | 补丁检索站点列表。复制 `sites.example.json` 后自行增删；**必须 UTF-8 无 BOM**，否则会被判为空列表 |
| `cookies_*.json` | 需登录站点的 Cookie，用 `export_edge_cookies.py` / `edge_cookie_dump.py` 从本机浏览器导出 |
| `proxy.json` | 可选，本机代理配置 |
| `界面配置.json` | 界面风格与日志详略 |
| `立绘版本.txt` | 人物版本（1 / 2 / 3） |

以上本机文件都已在 `.gitignore` 中排除，不会被提交。

## 自测

```bat
测试\运行UI冒烟测试.bat
测试\运行UI交互测试.bat
测试\运行二级页回归.bat
测试\运行体检命令行.bat
```

## 素材与版权

- 界面素材中的芙兰朵露立绘、表情与晶翼为**同人二次创作**，原作角色版权归 ZUN / 上海爱丽丝幻乐团所有。仓库仅作技术演示与个人学习用途，权利人如有异议将随时移除。
- `界面素材\UI资源\字体\` 为阿里巴巴普惠体（Alibaba PuHuiTi），遵循其官方免费商用许可。
- 详见 `NOTICE.md`。

## 免责声明

本工具只管理**用户本地已有**的游戏文件，不提供、不镜像、不索引任何游戏内容。
补丁检索站点由使用者自行配置，使用时请遵守当地法律法规与目标站点条款。
仓库作者不对使用者的配置与行为承担责任。

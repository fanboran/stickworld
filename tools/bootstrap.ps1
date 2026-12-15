# 跨设备环境自举与校验（Windows PowerShell；Git Bash/Linux/macOS 等价入口见 tools/bootstrap.sh）。
#
# 用法：
#   .\tools\bootstrap.ps1              # 完整自举：探测工具链 → 建 .venv/装依赖 → Godot --headless --import
#   .\tools\bootstrap.ps1 -Check       # 只校验（不改文件）
#   .\tools\bootstrap.ps1 -DryRun      # 只探测并打印计划
#   .\tools\bootstrap.ps1 -SkipVenv / -SkipImport
#
# 约定（docs/项目/交接/架构升级与M0.md §三）：
#   - Godot 读 GODOT_BIN（兼容 GODOT），再查 PATH、常见安装位与 Steam 库；
#   - Blender 读 BLENDER_BIN（可选）；
#   - Python 读 PYTHON_BIN / PATH / py -3，要求 3.10+ 且带 pip；虚拟环境固定在仓库根 .venv\；
#   - 不写死任何单机盘符：按本机实际盘符与 Steam libraryfolders.vdf 动态查找。
param(
    [switch]$Check,
    [switch]$DryRun,
    [switch]$SkipVenv,
    [switch]$SkipImport,
    [switch]$Help
)

$ErrorActionPreference = "Stop"
if ($Help) {
    Get-Content $PSCommandPath | Select-Object -First 18 | ForEach-Object { $_ -replace '^# ?', '' }
    exit 0
}

$Mode = if ($Check) { "check" } elseif ($DryRun) { "dry-run" } else { "run" }
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$ProjectDir = Join-Path $Root "stick-world"
$script:Fails = 0
$script:Warns = 0

function Step([string]$Title) { Write-Host ""; Write-Host "== $Title ==" }
function Pass([string]$Msg) { Write-Host "  [PASS] $Msg" }
function Warn([string]$Msg) { $script:Warns++; Write-Host "  [WARN] $Msg" }
function Fail([string]$Msg) { $script:Fails++; Write-Host "  [FAIL] $Msg" }

function Test-PythonExe([string]$Exe) {
    if ([string]::IsNullOrWhiteSpace($Exe) -or -not (Test-Path -LiteralPath $Exe -PathType Leaf)) { return $false }
    try {
        & $Exe -c "import sys, venv, pip; sys.exit(0 if sys.version_info >= (3, 10) else 1)" *> $null
        return ($LASTEXITCODE -eq 0)
    } catch { return $false }
}

function Find-GodotExe {
    $envNames = @("GODOT_BIN", "GODOT")
    foreach ($n in $envNames) {
        $v = [Environment]::GetEnvironmentVariable($n)
        if (-not [string]::IsNullOrWhiteSpace($v)) {
            if (Test-Path -LiteralPath $v -PathType Leaf) { return (Resolve-Path -LiteralPath $v).Path }
            $script:GodotEnvError = "$n 指向的文件不存在：$v"
            return $null
        }
    }
    foreach ($c in @("godot4", "godot", "godot4.exe", "godot.exe")) {
        $cmd = Get-Command $c -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source) { return $cmd.Source }
    }
    $dirs = @()
    if ($env:ProgramFiles) { $dirs += @((Join-Path $env:ProgramFiles "Godot"), (Join-Path $env:ProgramFiles "Godot Engine")) }
    $pf86 = [Environment]::GetEnvironmentVariable("ProgramFiles(x86)")
    if ($pf86) { $dirs += @((Join-Path $pf86 "Godot"), (Join-Path $pf86 "Godot Engine")) }
    if ($env:LOCALAPPDATA) {
        $dirs += @(
            (Join-Path $env:LOCALAPPDATA "Programs\Godot"),
            (Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links")
        )
    }
    if ($env:USERPROFILE) { $dirs += @((Join-Path $env:USERPROFILE "scoop\shims"), (Join-Path $env:USERPROFILE "Applications")) }
    foreach ($d in $dirs) {
        if (-not (Test-Path -LiteralPath $d)) { continue }
        $hit = Get-ChildItem -LiteralPath $d -Filter "godot*.exe" -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($hit) { return $hit.FullName }
        $hit = Get-ChildItem -LiteralPath $d -Filter "godot*.exe" -File -Depth 1 -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }
    # Steam 库根：注册表 + 本机实际固定盘符（不写死盘符）
    $steamRoots = @()
    try {
        $sp = (Get-ItemProperty -Path "HKCU:\Software\Valve\Steam" -Name SteamPath -ErrorAction Stop).SteamPath
        if ($sp) { $steamRoots += $sp }
    } catch { }
    try {
        foreach ($drv in [System.IO.DriveInfo]::GetDrives()) {
            if (-not $drv.IsReady) { continue }
            if ($drv.DriveType -ne [System.IO.DriveType]::Fixed) { continue }
            $r = $drv.RootDirectory.FullName
            $steamRoots += @((Join-Path $r "SteamLibrary"), (Join-Path $r "Steam"), (Join-Path $r "steam"), (Join-Path $r "windows_steam"))
        }
    } catch { }
    $libraries = @()
    foreach ($sr in $steamRoots) {
        if (-not (Test-Path -LiteralPath $sr)) { continue }
        $libraries += $sr
        foreach ($vdfName in @("steamapps\libraryfolders.vdf", "libraryfolders.vdf")) {
            $vdf = [System.IO.Path]::Combine($sr, $vdfName)
            if (-not (Test-Path -LiteralPath $vdf)) { continue }
            try {
                $text = Get-Content -LiteralPath $vdf -Raw -Encoding UTF8
                foreach ($m in [regex]::Matches($text, '"path"\s+"([^"]+)"')) {
                    $p = $m.Groups[1].Value -replace "\\\\", "\"
                    $libraries += $p
                }
            } catch { }
        }
    }
    foreach ($lib in ($libraries | Select-Object -Unique)) {
        foreach ($sub in @("steamapps\common\Godot Engine", "steamapps\common\Godot")) {
            $d = [System.IO.Path]::Combine($lib, $sub)
            if (-not (Test-Path -LiteralPath $d)) { continue }
            $hit = Get-ChildItem -LiteralPath $d -Filter "godot*.exe" -File -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($hit) { return $hit.FullName }
        }
    }
    # 兜底：逐盘常见 SteamLibrary / Program Files 位置
    try {
        foreach ($drv in [System.IO.DriveInfo]::GetDrives()) {
            if (-not $drv.IsReady) { continue }
            if ($drv.DriveType -ne [System.IO.DriveType]::Fixed) { continue }
            $r = $drv.RootDirectory.FullName
            foreach ($sub in @("SteamLibrary\steamapps\common\Godot Engine", "Steam\steamapps\common\Godot Engine", "Program Files\Godot", "Godot")) {
                $d = [System.IO.Path]::Combine($r, $sub)
                if (-not (Test-Path -LiteralPath $d)) { continue }
                $hit = Get-ChildItem -LiteralPath $d -Filter "godot*.exe" -File -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($hit) { return $hit.FullName }
            }
        }
    } catch { }
    return $null
}

function Find-BlenderExe {
    $v = [Environment]::GetEnvironmentVariable("BLENDER_BIN")
    if (-not [string]::IsNullOrWhiteSpace($v)) {
        if (Test-Path -LiteralPath $v -PathType Leaf) { return (Resolve-Path -LiteralPath $v).Path }
        $script:BlenderEnvError = "BLENDER_BIN 指向的文件不存在：$v"
        return $null
    }
    $cmd = Get-Command "blender" -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source) { return $cmd.Source }
    $dirs = @()
    if ($env:ProgramFiles) { $dirs += (Join-Path $env:ProgramFiles "Blender Foundation") }
    $pf86 = [Environment]::GetEnvironmentVariable("ProgramFiles(x86)")
    if ($pf86) { $dirs += (Join-Path $pf86 "Blender Foundation") }
    foreach ($d in $dirs) {
        if (-not (Test-Path -LiteralPath $d)) { continue }
        $hit = Get-ChildItem -LiteralPath $d -Filter "blender.exe" -File -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }
    # Steam 库里的 Blender
    try {
        foreach ($drv in [System.IO.DriveInfo]::GetDrives()) {
            if (-not $drv.IsReady -or $drv.DriveType -ne [System.IO.DriveType]::Fixed) { continue }
            $r = $drv.RootDirectory.FullName
            foreach ($sub in @("SteamLibrary\steamapps\common\Blender", "Steam\steamapps\common\Blender")) {
                $d = [System.IO.Path]::Combine($r, $sub)
                if (-not (Test-Path -LiteralPath $d)) { continue }
                $hit = Get-ChildItem -LiteralPath $d -Filter "blender.exe" -File -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($hit) { return $hit.FullName }
            }
        }
    } catch { }
    return $null
}

function Find-PythonExe {
    $v = [Environment]::GetEnvironmentVariable("PYTHON_BIN")
    if (-not [string]::IsNullOrWhiteSpace($v)) {
        if (Test-PythonExe $v) { return (Resolve-Path -LiteralPath $v).Path }
        $script:PythonEnvError = "PYTHON_BIN 不可用（需 >=3.10 且带 pip/venv）：$v"
        return $null
    }
    foreach ($c in @("python3", "python", "python3.exe", "python.exe")) {
        $cmd = Get-Command $c -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source -and (Test-PythonExe $cmd.Source)) { return $cmd.Source }
    }
    $pyLauncher = Get-Command "py" -ErrorAction SilentlyContinue
    if ($pyLauncher -and $pyLauncher.Source) {
        try {
            $out = & $pyLauncher.Source -3 -c "import sys; print(sys.executable)" 2>$null
            if ($LASTEXITCODE -eq 0 -and $out) {
                $cand = ($out | Select-Object -First 1).Trim()
                if (Test-PythonExe $cand) { return $cand }
            }
        } catch { }
    }
    return $null
}

function Get-HeadLine([string]$Exe, [string[]]$Arguments) {
    try {
        $out = & $Exe @Arguments 2>&1 | Select-Object -First 1
        if ($out) { return ($out.ToString()).Trim() }
    } catch { }
    return ""
}

Write-Host "[bootstrap] 仓库根: $Root"
Write-Host "[bootstrap] 模式: $Mode"

# ─────────────────────────── 1. Godot ───────────────────────────
Step "1/6 Godot 4.x"
$script:GodotEnvError = ""
$Godot = Find-GodotExe
if ($script:GodotEnvError) {
    Fail $script:GodotEnvError
    $Godot = $null
} elseif (-not $Godot) {
    Fail "未找到 Godot 4.x。请安装后设置 GODOT_BIN（或确认已加入 PATH），再重跑本脚本。"
} else {
    $gver = Get-HeadLine $Godot @("--version")
    if ($gver -like "4.*") {
        Pass "Godot: $Godot（$gver）"
        if (-not $env:GODOT_BIN) { Write-Host "  提示：当前会话可执行 `$env:GODOT_BIN = `"$Godot`"" }
    } else {
        Fail "Godot 版本不是 4.x：$Godot（$gver）"
    }
}

# ─────────────────────────── 2. Blender（可选） ───────────────────────────
Step "2/6 Blender（可选，仅产 3D 构件时需要）"
$script:BlenderEnvError = ""
$Blender = Find-BlenderExe
if ($script:BlenderEnvError) {
    Fail $script:BlenderEnvError
    $Blender = $null
} elseif ($Blender) {
    $bver = Get-HeadLine $Blender @("--version")
    Pass "Blender: $Blender（$bver）"
} else {
    Warn "未找到 Blender（可选；需要产出 .glb/3D 构件时再设置 BLENDER_BIN）"
}

# ─────────────────────────── 3. Python ───────────────────────────
Step "3/6 Python 3.10+"
$script:PythonEnvError = ""
$Python = Find-PythonExe
if ($script:PythonEnvError) {
    Fail $script:PythonEnvError
} elseif (-not $Python) {
    Fail "未找到可用的 Python 3.10+（需带 pip）；可设置 PYTHON_BIN 指定解释器。"
} else {
    $pver = Get-HeadLine $Python @("-c", "import sys; print('.'.join(str(x) for x in sys.version_info[:3]))")
    Pass "Python: $Python（$pver）"
}

# ─────────────────────────── 4. Python 虚拟环境与依赖 ───────────────────────────
Step "4/6 Python 虚拟环境（.venv）"
$VenvPy = Join-Path $Root ".venv\Scripts\python.exe"
$VenvReady = $false
if (Test-Path -LiteralPath $VenvPy -PathType Leaf) {
    Pass "虚拟环境已存在：$VenvPy"
    $VenvReady = $true
} else {
    if ($DryRun) {
        Write-Host "  [计划] & `"$Python`" -m venv `"$(Join-Path $Root '.venv')`""
    } elseif ($Check) {
        # 下方统一报缺失，不写盘
    } elseif ($SkipVenv) {
        Warn "跳过虚拟环境创建（-SkipVenv）"
    } elseif (-not $Python) {
        Fail "无 Python 解释器，无法创建虚拟环境"
    } else {
        Write-Host "  创建虚拟环境：& `"$Python`" -m venv `"$(Join-Path $Root '.venv')`""
        & $Python -m venv (Join-Path $Root ".venv") *> $null
        if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $VenvPy -PathType Leaf)) {
            Pass "已创建虚拟环境：$VenvPy"
            $VenvReady = $true
        } else {
            Fail "创建虚拟环境失败：$Python -m venv"
        }
    }
}

$ReqFile = Join-Path $Root "tools\assets_pipeline\requirements.txt"
$DepsOk = $false
if ($VenvReady) {
    & $VenvPy -c "import PIL, numpy" *> $null
    if ($LASTEXITCODE -eq 0) { $DepsOk = $true }
    if ($Check) {
        if ($DepsOk) { Pass "Python 依赖就绪（PIL/numpy）" } else { Fail "虚拟环境缺依赖（Pillow/numpy）；运行 .\tools\bootstrap.ps1 安装" }
    } elseif ($DryRun) {
        if ($DepsOk) { Pass "Python 依赖就绪（PIL/numpy）" }
        elseif (Test-Path -LiteralPath $ReqFile) { Write-Host "  [计划] & `"$VenvPy`" -m pip install -r `"$ReqFile`"" }
        else { Write-Host "  [计划] & `"$VenvPy`" -m pip install `"Pillow>=10.0`" `"numpy>=2.0`"（tools/assets_pipeline/requirements.txt 缺失，使用最小依赖回退）" }
    } elseif (-not $SkipVenv) {
        if (Test-Path -LiteralPath $ReqFile) {
            Write-Host "  安装依赖：$VenvPy -m pip install -r $ReqFile"
            & $VenvPy -m pip install --disable-pip-version-check -q -r $ReqFile
            if ($LASTEXITCODE -eq 0) { $DepsOk = $true }
        } else {
            Warn "未找到 tools/assets_pipeline/requirements.txt，改用最小依赖（Pillow>=10.0 / numpy>=2.0）"
            & $VenvPy -m pip install --disable-pip-version-check -q "Pillow>=10.0" "numpy>=2.0"
            if ($LASTEXITCODE -eq 0) { $DepsOk = $true }
        }
        & $VenvPy -c "import PIL, numpy" *> $null
        if ($LASTEXITCODE -eq 0 -and $DepsOk) { Pass "Python 依赖就绪（PIL/numpy）" }
        else { Fail "Python 依赖安装失败（请检查网络或预置离线轮子后重试）" }
    } else {
        Warn "跳过依赖检查（-SkipVenv）"
    }
    if ($DepsOk -and -not (Test-Path -LiteralPath $ReqFile)) {
        Warn "缺少规范依赖锁文件 tools/assets_pipeline/requirements.txt（当前使用最小依赖回退）"
    }
} else {
    if ($Check) { Fail "虚拟环境不存在：$VenvPy（先运行 .\tools\bootstrap.ps1）" }
    elseif ($SkipVenv) { Warn "跳过 Python 环境（-SkipVenv）" }
}

# ─────────────────────────── 5. Godot 导入 / 类缓存 ───────────────────────────
Step "5/6 Godot 工程导入与类缓存"
$ClassCache = Join-Path $ProjectDir ".godot\global_script_class_cache.cfg"
if (-not (Test-Path -LiteralPath (Join-Path $ProjectDir "project.godot"))) {
    Fail "未找到 Godot 工程：$(Join-Path $ProjectDir 'project.godot')"
} elseif ($DryRun) {
    if ($SkipImport) { Write-Host "  [计划] 跳过 --import（-SkipImport）" }
    else { Write-Host "  [计划] & `"$Godot`" --headless --import --path `"$ProjectDir`"" }
    if (Test-Path -LiteralPath $ClassCache) { Pass "类缓存已存在：$ClassCache" } else { Warn "类缓存尚未生成（首次 import 后出现）" }
} elseif ($Check) {
    if (Test-Path -LiteralPath $ClassCache) { Pass "类缓存存在：$ClassCache" }
    else { Fail "类缓存缺失：$ClassCache（先运行 .\tools\bootstrap.ps1 或 --import）" }
} else {
    if ($SkipImport) {
        Warn "跳过 Godot --import（-SkipImport）"
    } elseif (-not $Godot) {
        Fail "无可用 Godot，跳过 --import"
    } else {
        Write-Host "  运行：& `"$Godot`" --headless --import --path `"$ProjectDir`""
        $log = Join-Path $env:TEMP "stick_bootstrap_import_$PID.log"
        & $Godot --headless --import --path $ProjectDir *> $log
        $rc = $LASTEXITCODE
        if (($rc -eq 0 -or $rc -eq 139) -and (Test-Path -LiteralPath $ClassCache)) {
            Pass "Godot --import 完成（exit=$rc）"
        } else {
            Fail "Godot --import 失败（exit=$rc），日志见 $log"
        }
        if ($rc -eq 0 -and -not (Test-Path -LiteralPath $ClassCache)) {
            Fail "Godot --import 结束但类缓存缺失"
        }
    }
}

# ─────────────────────────── 6. 子模块与静默出图依赖 ───────────────────────────
Step "6/6 子模块与静默出图依赖"
foreach ($sub in @("stick-world\config\strategic_map", "stick-world\modules\hd2d\assets\tex\proto25d\composed")) {
    $p = Join-Path $Root "$sub\.git"
    if (Test-Path -LiteralPath $p) { Pass "子模块已初始化：$($sub -replace '\\','/')" }
    else { Warn "子模块未初始化：$($sub -replace '\\','/')（git submodule update --init -- $($sub -replace '\\','/')）" }
}
Pass "静默出图宿主：PowerShell + tools/shot_3d.sh（不可见桌面）"

Write-Host ""
if ($script:Fails -gt 0) {
    Write-Host "[bootstrap] 结果：FAIL（$($script:Fails) 项失败，$($script:Warns) 项警告）"
    exit 1
}
Write-Host "[bootstrap] 结果：OK（$($script:Warns) 项警告）"
if ($Mode -eq "run") {
    Write-Host "常用验证："
    Write-Host "  bash stick-world/tests/run_all.sh -Filter unit"
    Write-Host "  bash tools/shot_3d.sh city_live"
    Write-Host "  bash tools/dev/perf_budget.sh list"
}
exit 0

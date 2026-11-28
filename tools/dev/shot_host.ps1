# 带窗出图的统一宿主（入口是同目录的 shot.sh，日常用那个）。
#
## 为什么要有它：`--position -3200,-2000` 在单屏机器上会被引擎钳回屏内（实测落 (0,0)），而且引擎
## 自己创建的窗口在建窗那一刻就会抢前台焦点——窗口建好后再挪、再设不可聚焦都拦不住这一下；
## `--wid` 也不行（引擎建的是被拥有的顶层弹出窗，照样可见、照样可激活）。
## 这里新建一张不可见的桌面，把 Godot 整个进程启动在这张桌面上：它的窗口从创建起就不在
## 创始人的输入桌面上——不可见、拿不到前台，也不需要事后补救。
##
## 用法（由 shot.sh 调；手调也行）：
##   powershell -NoProfile -ExecutionPolicy Bypass -File tools/dev/shot_host.ps1 `
##       -Scene res://tests/dev/equip_items_shot.tscn [-Width 1920 -Height 1080] [-TimeoutSec 300] `
##       [-SceneArgs "--out=F:/x|--tiers=all"]
## 退出码 = Godot 的退出码；超时 = 124；建桌面 / 起进程失败 = 125。
param(
    [Parameter(Mandatory = $true)][string]$Scene,
    [int]$Width = 1920,
    [int]$Height = 1080,
    [int]$TimeoutSec = 600,
    # 透传给场景的参数，用 `|` 连成一个字符串（PowerShell -File 调用下裸的 `--xxx` 会被当成参数名）
    [string]$SceneArgs = "",
    # Godot 工程所在的仓库根（含 stick-world/）；缺省 = 本脚本所在的仓库根。跑别的检出（worktree）时由 shot.sh --project 传入
    [string]$WorkDir = "",
    # 给了就把 Godot 的真实 PID 写进这个文件（先写临时名再改名，读的一方不会读到半截）；
    # 后台起进程、之后要按 PID 收尾的探针脚本用，由 shot.sh --pidfile 传入
    [string]$PidFile = "",
    [string]$Godot = "F:\SteamLibrary\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
)

Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class ShotHost {
  [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
  public static extern IntPtr CreateDesktop(string name, IntPtr device, IntPtr devmode, uint flags, uint access, IntPtr sa);
  [DllImport("user32.dll", SetLastError = true)] public static extern bool CloseDesktop(IntPtr h);
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct STARTUPINFO {
    public int cb; public string lpReserved, lpDesktop, lpTitle;
    public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
    public short wShowWindow, cbReserved2; public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
  }
  [StructLayout(LayoutKind.Sequential)]
  public struct PROCESS_INFORMATION { public IntPtr hProcess, hThread; public int dwProcessId, dwThreadId; }
  [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
  public static extern bool CreateProcess(string app, System.Text.StringBuilder cmd, IntPtr pa, IntPtr ta, bool inherit, uint flags, IntPtr env, string cwd, ref STARTUPINFO si, out PROCESS_INFORMATION pi);
  [DllImport("kernel32.dll")] public static extern uint WaitForSingleObject(IntPtr h, uint ms);
  [DllImport("kernel32.dll")] public static extern bool GetExitCodeProcess(IntPtr h, out uint code);
  [DllImport("kernel32.dll")] public static extern bool TerminateProcess(IntPtr h, uint code);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
  [DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int which);

  // 在指定桌面上起进程；成功返回 0，失败返回 Win32 错误码。标准句柄继承给子进程（日志照常回到调用方管道）。
  public static int Start(string exe, string args, string desktop, string cwd, out PROCESS_INFORMATION pi) {
    pi = new PROCESS_INFORMATION();
    STARTUPINFO si = new STARTUPINFO();
    si.cb = Marshal.SizeOf(typeof(STARTUPINFO));
    si.lpDesktop = desktop;
    si.dwFlags = 0x100; // STARTF_USESTDHANDLES
    si.hStdInput = GetStdHandle(-10);
    si.hStdOutput = GetStdHandle(-11);
    si.hStdError = GetStdHandle(-12);
    StringBuilder cmd = new StringBuilder("\"" + exe + "\" " + args);
    if (!CreateProcess(null, cmd, IntPtr.Zero, IntPtr.Zero, true, 0, IntPtr.Zero, cwd, ref si, out pi)) {
      return Marshal.GetLastWin32Error();
    }
    return 0;
  }
}
"@

$ErrorActionPreference = "Stop"
if ($WorkDir -ne "") {
    $workDir = (Resolve-Path $WorkDir).Path
} else {
    $workDir = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
}

# 把 `|` 连接的参数拆开，原样透传给场景（接在 Godot 的 `--` 之后）
$rest = @()
if ($SceneArgs -ne "") {
    $rest = @($SceneArgs -split "\|" | Where-Object { $_ -ne "" })
}

# 目标场景经环境变量交给 Godot 侧入口 shot_runner.tscn（由它定分辨率、装场景）；
# 透传参数照常接在 `--` 之后。子进程继承本进程环境。
$env:SHOT_SCENE = $Scene
$env:SHOT_SIZE = "${Width}x${Height}"
$godotArgs = @("--path", "stick-world", "--audio-driver", "Dummy", "res://tests/dev/shot_runner.tscn")
if ($rest.Count -gt 0) { $godotArgs += @("--") + $rest }
$quoted = @($godotArgs | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } })

# 每次启动一张自己的桌面（并行跑互不影响）；进程退出、句柄关闭后桌面随之销毁
$desk = "stickworld-shot-$PID"
$hdesk = [ShotHost]::CreateDesktop($desk, [IntPtr]::Zero, [IntPtr]::Zero, 0, 0x000F01FF, [IntPtr]::Zero)
if ($hdesk -eq [IntPtr]::Zero) {
    [Console]::Error.WriteLine("SHOT-HOST 建不可见桌面失败（Win32 错误 $([Runtime.InteropServices.Marshal]::GetLastWin32Error())）")
    exit 125
}

$pi = New-Object ShotHost+PROCESS_INFORMATION
$code = 125
try {
    $err = [ShotHost]::Start($Godot, ($quoted -join " "), "Winsta0\$desk", $workDir, [ref]$pi)
    if ($err -ne 0) {
        [Console]::Error.WriteLine("SHOT-HOST 起进程失败（Win32 错误 $err）")
        exit 125
    }
    if ($PidFile -ne "") {
        [IO.File]::WriteAllText("$PidFile.tmp", [string]$pi.dwProcessId)
        Move-Item -Force "$PidFile.tmp" "$PidFile"
    }
    $ms = if ($TimeoutSec -gt 0) { $TimeoutSec * 1000 } else { [uint32]::MaxValue }
    if ([ShotHost]::WaitForSingleObject($pi.hProcess, $ms) -ne 0) {
        [void][ShotHost]::TerminateProcess($pi.hProcess, 124)
        [void][ShotHost]::WaitForSingleObject($pi.hProcess, 5000)
        [Console]::Error.WriteLine("SHOT-HOST 超时 ${TimeoutSec}s，已结束 Godot")
        $code = 124
    } else {
        $exitCode = [uint32]0
        [void][ShotHost]::GetExitCodeProcess($pi.hProcess, [ref]$exitCode)
        # 退出码按 32 位原样带回：Godot 退出期的段错误是 0xC0000005（3221225477），[int] 直转会溢出抛错、
        # 宿主误报 1。按位重解释成有符号 Int32 再 exit，Git Bash 侧与 headless 直跑同样显示 139。
        $code = [BitConverter]::ToInt32([BitConverter]::GetBytes($exitCode), 0)
    }
} finally {
    if ($pi.hProcess -ne [IntPtr]::Zero) { [void][ShotHost]::CloseHandle($pi.hProcess) }
    if ($pi.hThread -ne [IntPtr]::Zero) { [void][ShotHost]::CloseHandle($pi.hThread) }
    [void][ShotHost]::CloseDesktop($hdesk)
    if ($PidFile -ne "" -and (Test-Path -LiteralPath $PidFile)) { Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue }
}
exit $code

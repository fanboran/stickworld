#!/usr/bin/env bash
# 带窗出图 / 带窗自检的统一入口：Godot 整个进程跑在一张不可见桌面上——不占屏、不抢焦点、静音。
#
#   bash tools/dev/shot.sh <res:// 场景> [--size 宽x高] [--timeout 秒] [--project <工程根>]
#                          [--pidfile <文件>] [--godot <exe>] [-- 场景自己的参数...]
#
# 例（仓库根或任意 worktree 根目录下跑；选项写在场景前后都行，`--` 之后一律是场景自己的参数）：
#   bash tools/dev/shot.sh res://tests/dev/equip_items_shot.tscn
#   bash tools/dev/shot.sh res://tests/dev/city_tier_shots.tscn --timeout 900 -- --out=F:/x/y
#   bash /f/VSCode/stickworld/tools/dev/shot.sh --project /f/VSCode/stickworld/.temp/city-build res://tests/dev/city_live_shot.tscn
#
# 选项：
#   --size     出图分辨率，默认 1920x1080（由 Godot 侧入口 shot_runner.tscn 统一设，场景不必自己设）
#   --timeout  秒；到点结束 Godot 并返回 124。默认 600——场景加载失败时 Godot 会空转，不能留隐藏的僵尸进程
#   --project  用别的检出里的 Godot 工程跑（worktree）；默认取本脚本所在的仓库根。给 stick-world/ 目录本身也认
#   --pidfile  让宿主把 Godot 的真实 PID 写进这个文件（后台起、之后要按 PID 收尾的探针脚本用）
#   --godot    Godot 可执行文件，默认取环境变量 GODOT，再缺省见 shot_host.ps1
#
# 退出码 = 场景的退出码（自检不过的出图场景返回 1）；超时 = 124；建桌面 / 起进程失败 = 125；
# 139 = Godot 退出期段错误（引擎已知现象，与 headless 直跑同）——这时以场景末行的自检汇总为准。
# 机制说明见 shot_host.ps1 头注。禁止绕过本脚本直接起带窗的 Godot（`--position` 移不出屏幕，且建窗即抢前台）。
set -uo pipefail

scene=""
size="1920x1080"
timeout_sec=600
project=""
pidfile=""
godot_exe="${GODOT:-}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --size) size="$2"; shift 2 ;;
    --timeout) timeout_sec="$2"; shift 2 ;;
    --project) project="$2"; shift 2 ;;
    --pidfile) pidfile="$2"; shift 2 ;;
    --godot) godot_exe="$2"; shift 2 ;;
    --) break ;;
    *)
      if [[ -z "$scene" ]]; then scene="$1"; shift; else break; fi ;;
  esac
done
if [[ -z "$scene" ]]; then
  echo "用法: bash tools/dev/shot.sh <res:// 场景> [--size 宽x高] [--timeout 秒] [--project <工程根>] [--pidfile <文件>] [--godot <exe>] [-- 场景参数]" >&2
  exit 2
fi
width="${size%x*}"
height="${size#*x}"

# 剩下的全是场景自己的参数：用 `|` 连成一个字符串交给宿主再拆开
scene_args=""
if [[ $# -gt 0 ]]; then
  scene_args="$(printf '%s|' "$@")"
  scene_args="${scene_args%|}"
fi

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
host_args=(-Scene "$scene" -Width "$width" -Height "$height" -TimeoutSec "$timeout_sec" -SceneArgs "$scene_args")
if [[ -n "$project" ]]; then
  # 给的是 stick-world/ 本身就取它的上一级（宿主要的是含 stick-world/ 的目录）
  proj_dir="$project"
  project="$(cd "$proj_dir" 2>/dev/null && pwd)" || { echo "shot.sh: --project 目录不存在：$proj_dir" >&2; exit 2; }
  if [[ "$(basename "$project")" == "stick-world" ]]; then
    project="$(dirname "$project")"
  fi
  host_args+=(-WorkDir "$(cygpath -w "$project")")
fi
if [[ -n "$pidfile" ]]; then
  host_args+=(-PidFile "$(cygpath -w "$pidfile")")
fi
if [[ -n "$godot_exe" ]]; then
  host_args+=(-Godot "$godot_exe")
fi
powershell -NoProfile -ExecutionPolicy Bypass -File "$here/shot_host.ps1" "${host_args[@]}"

#!/usr/bin/env bash
# 世界地图风格化截图工装启动器：先做脚本语法门禁（解析失败即时退出，不让进程空跑挂到超时），
# 再起真实渲染窗口拍图。参数透传 WC_GROUP / WC_TAG / WC_OUT / WC_ZOOM 环境变量。
# 用法：bash tests/dev/run_world_culture_shots.sh [group] [tag]
#   group = map | flags | races | all（默认 map）；tag = 文件名前缀（默认 shot）
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT="$(cd "$HERE/../.." && pwd)"
GODOT="${GODOT:-F:/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe}"
export WC_GROUP="${1:-${WC_GROUP:-map}}"
export WC_TAG="${2:-${WC_TAG:-shot}}"

# 语法门禁：--check-only 只解析不运行；解析报错即非零退出
CHECK_LOG="$(mktemp)"
"$GODOT" --headless --path "$PROJECT" --check-only --script res://tests/dev/world_culture_shots.gd >"$CHECK_LOG" 2>&1 || true
# --check-only 不加载 autoload：Compile Error（WorldState/DebugApi 未找到）是该模式假阳性，
# 只认 Parse Error（语法/preload 缺失/类型推断失败——真正会让场景空跑挂死的那一类）
if grep -qE "Parse Error" "$CHECK_LOG"; then
  echo "SYNTAX CHECK FAILED:"; grep -E "Parse Error" "$CHECK_LOG" | head -20; rm -f "$CHECK_LOG"; exit 2
fi
rm -f "$CHECK_LOG"

# 真实渲染（窗口摆屏外）；--quit-after 兜底防挂死（帧数上限，正常路径脚本自己 quit）
"$GODOT" --path "$PROJECT" --audio-driver Dummy --resolution 1920x1080 --position -3200,-2000 \
  res://tests/dev/world_culture_shots.tscn 2>&1 | grep -vE "rl_core|FileAccess::exists|Unreferenced static string"

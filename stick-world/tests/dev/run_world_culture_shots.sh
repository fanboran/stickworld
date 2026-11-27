#!/usr/bin/env bash
# 世界地图风格化截图工装启动器：先过脚本门禁（解析 / 编译错误即时退出，不让进程空跑挂到超时），
# 再起真实渲染窗口拍图。参数透传 WC_GROUP / WC_TAG / WC_OUT / WC_ZOOM 环境变量。
# 用法：bash tests/dev/run_world_culture_shots.sh [group] [tag]
#   group = map | flags | races | all（默认 map）；tag = 文件名前缀（默认 shot）
#
# 门禁口径（--check-only --script 对主脚本）：
#   · Parse Error 一律拦——含 preload 缺失、类型推断失败、非常量表达式赋 const；
#   · 依赖脚本的真实错误在主脚本上只表现为 "Failed to compile depended scripts"，所以连带拦；
#   · 但该模式不加载 autoload，"Identifier not found: <autoload 名>" 是假阳性，
#     按 project.godot 的 autoload 名单剔除后再判。
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT="$(cd "$HERE/../.." && pwd)"
GODOT="${GODOT:-F:/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe}"
export WC_GROUP="${1:-${WC_GROUP:-map}}"
export WC_TAG="${2:-${WC_TAG:-shot}}"

CHECK_LOG="$(mktemp)"
"$GODOT" --headless --path "$PROJECT" --check-only --script res://tests/dev/world_culture_shots.gd \
  >"$CHECK_LOG" 2>&1 || true

# autoload 名单 → 正则（WorldState|DebugApi|...），用于剔除 check-only 的假阳性
AUTOLOAD_RE="$(sed -n '/^\[autoload\]/,/^\[/p' "$PROJECT/project.godot" | grep -oE '^[A-Za-z_][A-Za-z0-9_]*=' | tr -d '=' | paste -sd'|' -)"
REAL_ERRORS="$(grep -E 'SCRIPT ERROR' "$CHECK_LOG" \
  | grep -vE "Identifier not found: (${AUTOLOAD_RE})\$" \
  | grep -vE 'Failed to compile depended scripts' || true)"
if grep -qE 'Parse Error' "$CHECK_LOG" || [ -n "$REAL_ERRORS" ]; then
  echo "SYNTAX CHECK FAILED:"
  grep -E 'Parse Error' -A1 "$CHECK_LOG" | head -30
  echo "$REAL_ERRORS" | head -30
  rm -f "$CHECK_LOG"; exit 2
fi
rm -f "$CHECK_LOG"

# 真实渲染（经仓库根的 tools/dev/shot.sh 起在不可见桌面：不占屏、不抢焦点）；看门狗节点兜底防挂死
# （主脚本解析失败时它仍会到点退出）。退出码经启动器原样透传
bash "$PROJECT/../tools/dev/shot.sh" --project "$PROJECT" res://tests/dev/world_culture_shots.tscn 2>&1 \
  | grep -vE "rl_core|FileAccess::exists|Unreferenced static string"

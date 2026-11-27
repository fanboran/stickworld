#!/usr/bin/env bash
# 观察场渲染性能跑批（S2 渲染直渲 A/B 工位）——带窗口跑观察场并采样
# 帧时分位/draw calls/显存/烘焙计数，控制台即出数（JSON 仅记路线元信息）。
# A/B 用法：
#   tools/dev/arena_renderperf.sh 1 30           # 预设1（标准48），30s，当前默认路线
#   tools/dev/arena_renderperf.sh 1 30   # 关节烘焙路线（唯一路线）
#   tools/dev/arena_renderperf.sh 2 30           # 预设2（极端压力96）
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
# Godot 可执行文件由 tools/dev/shot.sh 决定（--godot 或环境变量 GODOT）
PRESET="${1:-1}"; SECS="${2:-30}"; EVERY="${3:-10}"; TAG="${4:-perf}"
USER_OUT="$APPDATA/Godot/app_userdata/火柴人帝国模拟/renderperf"
OUT_BASE="$(git -C "$PROJ_ROOT" rev-parse --show-toplevel)/temp/渲染性能"
STAMP="$(date +%Y%m%d_%H%M%S)"
ROUTE="joint3d"   # 角色渲染唯一路线（整卡烘焙已退役）
OUT_DIR="$OUT_BASE/${STAMP}_p${PRESET}_${ROUTE}"
mkdir -p "$OUT_DIR"
rm -f "$USER_OUT"/renderperf_*.json 2>/dev/null
# 带窗口跑（性能口径走真实渲染帧）；经 tools/dev/shot.sh 起在不可见桌面。
# 注意：不可见桌面上没有桌面合成与垂直同步介入，fps 与旧基线不可比；draw calls 等管线精确计数不受影响
bash "$PROJ_ROOT/../tools/dev/shot.sh" --project "$PROJ_ROOT" --timeout $((SECS + 300)) \
	res://tools/dev/arena_shot_boot.tscn -- \
	--preset "$PRESET" --secs "$SECS" --every "$EVERY" --renderperf --tag "$TAG" 2>&1 | tee "$OUT_DIR/console.log" || true
cp "$USER_OUT"/renderperf_*.json "$OUT_DIR/" 2>/dev/null
WIN_DIR="$(cygpath -w "$OUT_DIR" 2>/dev/null || echo "$OUT_DIR")"
echo "[arena_renderperf] 产物 → $WIN_DIR"

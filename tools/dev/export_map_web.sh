#!/usr/bin/env bash
# 战略图 WebGL 作品集切片导出：L3 全大陆 + 核心 L2/L1（region_002/006/013）。
#
# 做法：临时把 config/strategic_map 的 L1/L2 包收窄到核心地块（只留 .bin +
# 贴图 + .import，去掉源 JSON / l1_travel），导出 Web 构建，结束时无条件还原。
# 导出包不依赖全局 4096 WorldStyle：L3/L2/L1 各用自己烘焙的 terrain 做 LOD。
#
# 前置：worktree 首次跑前先拷主工作区的 stick-world/.godot/ 导入缓存（不拷会全量
# 重导入十分钟起步），并初始化 config/strategic_map submodule。
#
# 用法：bash tools/dev/export_map_web.sh
# 产物：stick-world/build/web-map/index.html（.pck 用 gzip 托管，见 docs）
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SM="$ROOT/stick-world/config/strategic_map"
PROJECT="$ROOT/stick-world/project.godot"
BK="$ROOT/.temp/map-web-pack-backup"
OUT="${MAP_WEB_OUT:-$ROOT/stick-world/build/web-map}"
GODOT="${GODOT_BIN:-F:/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe}"
PRESET="Web Map Slice"

L1_PACKS=(006 007 026 027 028 029 030 031 032 033 034 035 036 037 067 068)
L2_PACKS=(region_002 region_006 region_013)

if [ ! -d "$SM/l1_packs" ]; then
  echo "缺少 $SM/l1_packs：先初始化 config/strategic_map submodule" >&2
  exit 1
fi

restore() {
  set +e
  if [ -d "$BK/l1_packs" ]; then
    rm -rf "$SM/l1_packs"
    mv "$BK/l1_packs" "$SM/l1_packs"
  fi
  if [ -d "$BK/l2_packs" ]; then
    rm -rf "$SM/l2_packs"
    mv "$BK/l2_packs" "$SM/l2_packs"
  fi
  if [ -f "$BK/project.godot" ]; then
    cp "$BK/project.godot" "$PROJECT"
  fi
  rmdir "$BK" 2>/dev/null
}
trap restore EXIT

rm -rf "$BK" "$OUT"
mkdir -p "$BK" "$OUT"
# 主场景只在导出期切到 Web 地图入口；构建结束恢复，避免把作品集入口提交成生产主场景。
cp "$PROJECT" "$BK/project.godot"
python - "$PROJECT" <<'PY'
import re
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
s2 = re.sub(r'(?m)^run/main_scene=".*"$',
        'run/main_scene="res://modules/world_map/scenes/map_web_demo.tscn"', s, count=1)
if s2 == s:
    sys.exit("project.godot 缺少 run/main_scene 行")
open(p, "w", encoding="utf-8", newline="").write(s2)
PY
mv "$SM/l1_packs" "$BK/l1_packs"
mv "$SM/l2_packs" "$BK/l2_packs"
mkdir -p "$SM/l1_packs" "$SM/l2_packs"

stage_l1() {
  local n="$1"
  local src="$BK/l1_packs/l1_$n"
  local dst="$SM/l1_packs/l1_$n"
  mkdir -p "$dst"
  cp "$src/l1_world.bin" "$dst/"
  cp "$src/l1_base.png" "$src/l1_base.png.import" "$dst/"
  cp "$src/l1_mask.png" "$src/l1_mask.png.import" "$dst/"
  cp "$src/l1_terrain.png" "$src/l1_terrain.png.import" "$dst/"
  cp "$src/blob_low.png" "$src/blob_low.png.import" "$dst/"
  cp "$src/blob_mid.png" "$src/blob_mid.png.import" "$dst/"
  cp "$src/blob_high.png" "$src/blob_high.png.import" "$dst/"
  cp "$src/blob_v2_geo.bin" "$dst/"
}

stage_l2() {
  local n="$1"
  local src="$BK/l2_packs/$n"
  local dst="$SM/l2_packs/$n"
  mkdir -p "$dst"
  cp "$src/l2_world.bin" "$dst/"
  cp "$src/l2_geom.bin" "$dst/"
  cp "$src/l2_terrain.png" "$src/l2_terrain.png.import" "$dst/"
  cp "$src/l2_city_preview.png" "$src/l2_city_preview.png.import" "$dst/"
  cp "$src/l2_political_id.png" "$src/l2_political_id.png.import" "$dst/"
  cp "$src/l2_tiles_index.png" "$src/l2_tiles_index.png.import" "$dst/"
}

for n in "${L1_PACKS[@]}"; do stage_l1 "$n"; done
for n in "${L2_PACKS[@]}"; do stage_l2 "$n"; done

echo "--- staged sizes"
du -sh "$SM/l1_packs" "$SM/l2_packs"

echo "--- export web"
"$GODOT" --headless --audio-driver Dummy --path "$ROOT/stick-world" \
  --export-release "$PRESET" "$OUT/index.html"

echo "--- web build"
ls -lh "$OUT"
python - "$OUT/index.pck" "$OUT/index.wasm" "$ROOT/tools/dev/inject_web_landing.py" "$OUT/index.html" <<'PY'
import gzip
import os
import subprocess
import sys

total = 0
for p in sys.argv[1:3]:
    raw = open(p, "rb").read()
    gz = len(gzip.compress(raw, 9))
    total += gz
    print("%s raw %d -> gzip %d" % (os.path.basename(p), len(raw), gz))
# 启动页大小按实际 gzip 传输量写死，避免和包体漂移
subprocess.check_call([sys.executable, sys.argv[3], sys.argv[4], "--total-bytes", str(total)])
PY

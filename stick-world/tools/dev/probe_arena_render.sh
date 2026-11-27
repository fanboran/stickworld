#!/usr/bin/env bash
# probe_arena_render.sh —— PerfProbe 运行时探针·观察场渲染提交成本归因
#
# 协议（docs/技术/规范/性能量测规范.md §运行时探针）：临时注入 PerfProbe autoload
# + 文件命令通道 + 每秒 CSV + 隐藏/停摆子树差分（hide 掉的是绘制→量 GPU/提交侧；
# sysoff 掉的是 process/physics→量 CPU 侧）。
#
# 用法：
#   bash tools/dev/probe_arena_render.sh [预设=2] [相位秒数=8]
#
# 测量相位（每相 mark 后采样 N 秒，CSV 每秒一行）：
#   arena_base         基线（全员渲染 + 全天气 + HUD）
#   buckets_hidden     CharJoint3D 整桶隐藏（角色全部 MultiMesh 不提交；CPU 行写照跑）
#   hosts_off          CharEntities 子树 sysoff（rig 宿主写行/喂条停摆；桶内容冻结）
#   weather_hidden     天卡/云/雨隐藏（天气层提交）
#   hud_hidden         HUD/血条层隐藏（UI 层提交）
#   sky_hidden         天空/远景层隐藏
#   all_hidden         全部隐藏（≈只剩地面/建筑底板）
#
# 读数：同 CSV 内各 mark 行的 proc_ms/fps/draws 差（同机同分钟；规范 §铁律 5/6）。
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STICK_WORLD="$(cd "$HERE/../.." && pwd)"
# Godot 可执行文件由 tools/dev/shot.sh 决定（--godot 或环境变量 GODOT）
PRESET="${1:-2}"
PHASE_SECS="${2:-8}"
BATCH_STAMP="$(date +%Y%m%d_%H%M%S)"
OUT_DIR="$(git -C "$STICK_WORLD" rev-parse --show-toplevel)/temp/perf"
PROJ="$STICK_WORLD/project.godot"
PROJ_BAK="$OUT_DIR/project.godot.probe_arena.bak"
PROBE_NAME="火柴人帝国模拟-arenaprobe$$"
APPDATA_DIR="${APPDATA:-$USERPROFILE/AppData/Roaming}/Godot/app_userdata/$PROBE_NAME"
CHAN_DIR="$APPDATA_DIR/perf"

mkdir -p "$OUT_DIR"
rm -rf "$CHAN_DIR"; mkdir -p "$CHAN_DIR"

restore() {
  if [[ -f "$PROJ_BAK" ]]; then mv -f "$PROJ_BAK" "$PROJ"; fi
}
cleanup_kill() {
  if [[ -n "${GAME_PID:-}" ]] && kill -0 "$GAME_PID" 2>/dev/null; then
    send_cmd "quit" >/dev/null 2>&1 || true
    sleep 2
    kill -0 "$GAME_PID" 2>/dev/null && kill -9 "$GAME_PID" 2>/dev/null || true
  fi
}
on_exit() { cleanup_kill; restore; }
trap on_exit EXIT

# ── 临时注入：PerfProbe autoload + 通道隔离名（测完还原）──
cp "$PROJ" "$PROJ_BAK"
python - "$PROJ" "$PROBE_NAME" <<'EOF'
import io, re, sys
p, name = sys.argv[1], sys.argv[2]
s = io.open(p, encoding="utf-8").read()
if 'PerfProbe=' not in s:
    s = s.replace('[autoload]\n\n',
                  '[autoload]\n\nPerfProbe="*res://tests/dev/perf_probe.gd"\n', 1)
s = re.sub(r'config/name="[^"]*"', 'config/name="%s"' % name, s, count=1)
io.open(p, "w", encoding="utf-8", newline="\n").write(s)
EOF

echo "[arena-probe] 通道目录: $CHAN_DIR"

# ── 启动（带窗真渲染；经仓库根的 tools/dev/shot.sh 起在不可见桌面：不占屏、不抢焦点）──
PIDFILE="$OUT_DIR/shot_$BATCH_STAMP.pid"; rm -f "$PIDFILE"
bash "$STICK_WORLD/../tools/dev/shot.sh" --project "$STICK_WORLD" --pidfile "$PIDFILE" --timeout 3600 \
    res://tools/dev/arena_shot_boot.tscn -- --preset "$PRESET" --secs 600 --every 9999 --tag arenaprobe \
    > "$OUT_DIR/arena_probe_console_$BATCH_STAMP.log" 2>&1 &
# 启动器外层是 bash → 宿主 → Godot：$! 是外层 bash，要收尾的是 Godot 本体，真实 PID 由宿主写进 pidfile
GAME_PID=""
for _ in $(seq 1 600); do
  [[ -s "$PIDFILE" ]] && { GAME_PID="$(tr -dc "0-9" < "$PIDFILE")"; break; }
  sleep 0.1
done

send_cmd() {
  local cmd="$1"; local deadline=$((SECONDS + 15))
  local before=0
  [[ -f "$CHAN_DIR/resp.txt" ]] && before=$(wc -l < "$CHAN_DIR/resp.txt")
  printf '%s\n' "$cmd" > "$CHAN_DIR/cmd.txt"
  while (( SECONDS < deadline )); do
    if [[ -f "$CHAN_DIR/resp.txt" ]] && (( $(wc -l < "$CHAN_DIR/resp.txt") > before )); then
      tail -n $(( $(wc -l < "$CHAN_DIR/resp.txt") - before )) "$CHAN_DIR/resp.txt" | sed 's/^/    <- /'
      return 0
    fi
    sleep 0.25
  done
  echo "    !! 命令超时无回应: $cmd" >&2
  return 1
}

phase() {  # phase <mark名>
  echo "[arena-probe] 相位 $1（${PHASE_SECS}s）"
  send_cmd "mark $1" >/dev/null
  sleep "$PHASE_SECS"
}

# ── 等战场就绪（CSV 出现 + ArenaCover 撤除后 ping 通）──
echo "[arena-probe] 等待战场装配..."
deadline=$((SECONDS + 120))
until [[ -n "$(ls "$CHAN_DIR"/audit_*.csv 2>/dev/null)" ]] || (( SECONDS >= deadline )); do
  kill -0 "$GAME_PID" 2>/dev/null || { echo "[arena-probe] 游戏进程早退，看控制台日志"; exit 1; }
  sleep 1
done
sleep 25
PING_RESP="$(send_cmd "ping")" || { echo "[arena-probe] ping 失败"; exit 1; }
if ! grep -q "battle_arena.tscn" <<<"$PING_RESP"; then
  echo "[arena-probe] 通道被其他实例占用（pong: $PING_RESP）——中止"
  exit 1
fi
send_cmd "mark boot" >/dev/null
sleep 6
send_cmd "kids /root/BattleArena/GameRoot/WorldChunkHost/Hd2dBattlefieldMap/HD2DWorld" >/dev/null

# ── 节点路径（结构：GameRoot/WorldChunkHost/Hd2dBattlefieldMap/HD2DWorld）──
BASE="/root/BattleArena/GameRoot/WorldChunkHost/Hd2dBattlefieldMap/HD2DWorld"
BUCKETS="$BASE/CharJoint3D"
CHAR_HOSTS="$BASE/CharEntities"
RIG_HOSTS="$BASE/JointRigHosts"
WEATHER_CLOUDS="$BASE/Clouds"
WEATHER_RAIN="$BASE/Rain"
POST_LAYER="$BASE/PostHD2D"
HUD="/root/BattleArena/ArenaHud"

phase "arena_base"

echo "[arena-probe] 结构核查（CharEntities 首宿主 / 隐藏 rig 画布子节点）"
send_cmd "kids $CHAR_HOSTS" >/dev/null
send_cmd "kids $CHAR_HOSTS/Char0" >/dev/null
send_cmd "kids $RIG_HOSTS/Rigs" >/dev/null
send_cmd "info $CHAR_HOSTS/Char0" >/dev/null

echo "[arena-probe] 隐藏角色整桶（量绘制/提交侧；CPU 行写照跑）"
send_cmd "call $BUCKETS hide" >/dev/null
phase "buckets_hidden"
send_cmd "call $BUCKETS show" >/dev/null

echo "[arena-probe] sysoff rig 宿主（量写行 CPU 侧；桶内容冻结）"
send_cmd "sysoff $CHAR_HOSTS" >/dev/null
phase "hosts_off"
send_cmd "syson $CHAR_HOSTS" >/dev/null

echo "[arena-probe] sysoff 隐藏 rig 画布（量骨架推进/AnimationTree 侧）"
send_cmd "sysoff $RIG_HOSTS" >/dev/null
phase "rigs_off"
send_cmd "syson $RIG_HOSTS" >/dev/null

echo "[arena-probe] 角色链全关（桶隐藏 + 宿主与骨架都停摆）"
send_cmd "call $BUCKETS hide" >/dev/null
send_cmd "sysoff $CHAR_HOSTS" >/dev/null
send_cmd "sysoff $RIG_HOSTS" >/dev/null
phase "char_all_off"
send_cmd "call $BUCKETS show" >/dev/null
send_cmd "syson $CHAR_HOSTS" >/dev/null
send_cmd "syson $RIG_HOSTS" >/dev/null

echo "[arena-probe] 天气层隐藏（云牌 + 雨丝）"
send_cmd "call $WEATHER_CLOUDS hide" >/dev/null
send_cmd "call $WEATHER_RAIN hide" >/dev/null
phase "weather_hidden"
send_cmd "call $WEATHER_CLOUDS show" >/dev/null
send_cmd "call $WEATHER_RAIN show" >/dev/null

echo "[arena-probe] HUD 隐藏（UI 层提交）"
send_cmd "call $HUD hide" >/dev/null
phase "hud_hidden"
send_cmd "call $HUD show" >/dev/null

echo "[arena-probe] HD-2D 后处理层隐藏（全屏 post 拷贝）"
send_cmd "call $POST_LAYER hide" >/dev/null
phase "post_hidden"
send_cmd "call $POST_LAYER show" >/dev/null

send_cmd "quit" >/dev/null
sleep 2
if kill -0 "$GAME_PID" 2>/dev/null; then kill -9 "$GAME_PID" 2>/dev/null || true; fi

mkdir -p "$OUT_DIR/arena_probe_$BATCH_STAMP"
cp "$CHAN_DIR"/audit_*.csv "$OUT_DIR/arena_probe_$BATCH_STAMP/" 2>/dev/null || true
cp "$CHAN_DIR"/resp.txt "$OUT_DIR/arena_probe_$BATCH_STAMP/" 2>/dev/null || true
WIN_DIR="$(cygpath -w "$OUT_DIR/arena_probe_$BATCH_STAMP" 2>/dev/null || echo "$OUT_DIR/arena_probe_$BATCH_STAMP")"
echo "[arena-probe] 产物 → $WIN_DIR"

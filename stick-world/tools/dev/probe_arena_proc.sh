#!/usr/bin/env bash
# probe_arena_proc.sh —— 观察场「帧时归属」通用差分探针（PerfProbe 注入 + 逐相位停摆）
#
# 与 probe_arena_render.sh 的分工：那个按「渲染提交」相位（hide）归因；本脚本按
# 「脚本侧 process/physics 承担者」归因（sysoff 停 process/physics，看 frame_ms/proc
# 落多少）——用于回答「这一帧的 90ms 到底花在谁身上」。
#
# 相位（每个相位只停一组子树，停完立刻恢复；同机同分钟配对）：
#   base            基线
#   ground          地面层 / cards 建筑卡 / props 道具 / lamps 灯
#   chars_body      CharJoint3D 桶（MultiMesh 提交侧）
#   char_hosts      CharEntities（rig 宿主写行/喂条）
#   joint_rigs      JointRigHosts（隐藏骨架推进/AnimationTree/程序化叠加）
#   weather         云+雨
#   hud             ArenaHud
#   post            PostHD2D 后处理层
#   entity2d        EntityHost（2D 实体整树：AI/物理/动画载体）
#   battle          BattleArena 战斗侧系统（战团 tick 等；只停不 hide）
#   world3d         整个 HD2DWorld（角色+场景一起停）
#   base2           复测基线（漂移哨兵）
#
# 用法：
#   bash tools/dev/probe_arena_proc.sh [预设=1] [相位秒=6]
# 产物：temp/perf/arena_proc_<stamp>/（audit CSV + resp + 控制台日志 + 汇总）
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STICK_WORLD="$(cd "$HERE/../.." && pwd)"
GODOT="${GODOT_BIN:-F:/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe}"
PRESET="${1:-1}"
PHASE_SECS="${2:-6}"
FPS_CAP="${FPS_CAP:-20}"
BATCH_STAMP="$(date +%Y%m%d_%H%M%S)"
OUT_DIR="$(git -C "$STICK_WORLD" rev-parse --show-toplevel)/temp/perf"
OUT_SUB="$OUT_DIR/arena_proc_p${PRESET}_$BATCH_STAMP"
PROJ="$STICK_WORLD/project.godot"
PROJ_BAK="$OUT_SUB/project.godot.probe_proc.bak"
PROBE_NAME="火柴人帝国模拟-procprobe$$"
APPDATA_DIR="${APPDATA:-$USERPROFILE/AppData/Roaming}/Godot/app_userdata/$PROBE_NAME"
CHAN_DIR="$APPDATA_DIR/perf"

mkdir -p "$OUT_SUB" "$CHAN_DIR"

restore() {
  if [[ -f "$PROJ_BAK" ]]; then mv -f "$PROJ_BAK" "$PROJ"; fi
}
cleanup_kill() {
  if [[ -n "${GAME_PID:-}" ]] && kill -0 "$GAME_PID" 2>/dev/null; then
    send_cmd_now "quit" >/dev/null 2>&1 || true
    sleep 2
    kill -0 "$GAME_PID" 2>/dev/null && kill -9 "$GAME_PID" 2>/dev/null || true
  fi
}
on_exit() { cleanup_kill; restore; }
trap on_exit EXIT

# ── 临时注入 PerfProbe autoload + 通道隔离名（测完还原）──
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

echo "[proc-probe] 通道: $CHAN_DIR"
echo "[proc-probe] 产物: $OUT_SUB"

"$GODOT" --path "$STICK_WORLD" --resolution 1920x1080 --audio-driver Dummy --position -3200,-2000 \
    res://tools/dev/arena_shot_boot.tscn -- --preset "$PRESET" --secs 600 --every 9999 --tag procprobe \
    > "$OUT_SUB/console.log" 2>&1 &
GAME_PID=$!

send_cmd_now() {  # 无等待版（清理用）
  printf '%s\n' "$1" > "$CHAN_DIR/cmd.txt" 2>/dev/null || true
}

send_cmd() {
  local cmd="$1"; local deadline=$((SECONDS + 20))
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

# ── 等战场就绪（CSV 出现 + ping 通 + 幕布撤除）──
echo "[proc-probe] 等待战场装配..."
deadline=$((SECONDS + 180))
until [[ -n "$(ls "$CHAN_DIR"/audit_*.csv 2>/dev/null)" ]] || (( SECONDS >= deadline )); do
  kill -0 "$GAME_PID" 2>/dev/null || { echo "[proc-probe] 游戏进程早退，见 console.log"; exit 1; }
  sleep 1
done
deadline=$((SECONDS + 180))
while (( SECONDS < deadline )); do
  R="$(send_cmd "ping" 2>/dev/null)" || { sleep 2; continue; }
  if grep -q "battle_arena.tscn" <<<"$R"; then break; fi
  sleep 2
done
echo "[proc-probe] 战场就绪，等混战稳态（15s 墙钟）"
sleep 15
# 同帧率配对口径：钉 20fps + 20Hz 物理 → 每帧恒 1 步。各相位 proc_ms 可直接
# 相减（共享机器负载漂移下，不钉帧率时 fps 反馈会改变每帧物理步数，读数不可比）
send_cmd "tps 20" >/dev/null
send_cmd "fpscap $FPS_CAP" >/dev/null
sleep 3
send_cmd "stat" >/dev/null
send_cmd "phys" >/dev/null

BASE_TREE="/root/BattleArena"
HD="$BASE_TREE/GameRoot/WorldChunkHost/Hd2dBattlefieldMap/HD2DWorld"
GROUND="$HD/Ground"
CARDS="$HD/Cards"
PROPS="$HD/Props"
LAMPS="$HD/Lamps"
BUCKETS="$HD/CharJoint3D"
CHAR_HOSTS="$HD/CharEntities"
RIG_HOSTS="$HD/JointRigHosts"
CLOUDS="$HD/Clouds"
RAIN="$HD/Rain"
POST="$HD/PostHD2D"
HUD="$BASE_TREE/ArenaHud"
ENTS="$BASE_TREE/GameRoot/WorldChunkHost/Hd2dBattlefieldMap/EntityHost"

echo "[proc-probe] 结构核查"
send_cmd "kids $HD" >/dev/null
send_cmd "kids $BASE_TREE" >/dev/null

# phase <名> <sysoff 目标...>（空 = 纯基线；结束后 syson 全部目标）
phase() {
  local name="$1"; shift
  echo "[proc-probe] 相位 $name 停: ${*:-(无)}"
  for t in "$@"; do send_cmd "sysoff $t" >/dev/null; done
  send_cmd "stat" >/dev/null
  send_cmd "mark $name" >/dev/null
  sleep "$PHASE_SECS"
  for t in "$@"; do send_cmd "syson $t" >/dev/null; done
  sleep 1
}

# ── 配对交替协议（共享机器负载漂移下唯一可信口径：相邻相位成对，比值免疫慢漂）──
# 本批目标：把「实体逻辑」与「视觉链」分开后逐段切开——判 rig 宿主链哪一段吃帧。
angle_off() { send_cmd "sysoff $BASE_TREE" >/dev/null; }

iso_ex() {  # iso_ex <名> "<开:用;分隔>" "<关:用;分隔>"
  local name="$1"; local ons="$2"; local offs="$3"
  local -a on_list=() off_list=()
  IFS=';' read -r -a on_list <<< "$ons"
  IFS=';' read -r -a off_list <<< "$offs"
  echo "[proc-probe] 隔离相位 $name"
  angle_off
  local t
  for t in "${on_list[@]}"; do [[ -n "$t" ]] && send_cmd "syson $t" >/dev/null; done
  for t in "${off_list[@]}"; do [[ -n "$t" ]] && send_cmd "sysoff $t" >/dev/null; done
  send_cmd "mark $name" >/dev/null
  sleep "$PHASE_SECS"
  for t in "${off_list[@]}"; do [[ -n "$t" ]] && send_cmd "syson $t" >/dev/null; done
  for t in "${on_list[@]}"; do [[ -n "$t" ]] && send_cmd "sysoff $t" >/dev/null; done
  send_cmd "syson $BASE_TREE" >/dev/null
  sleep 1
}

iso() { iso_ex "$1" "$2" ""; }

phase base
angle_off
send_cmd "mark all_off" >/dev/null
sleep "$PHASE_SECS"
send_cmd "syson $BASE_TREE" >/dev/null
sleep 1
# 角色视觉链可加性拆解（实体+3D世界常开，链内两段轮换停）
iso iso_e_ch        "$ENTS;$HD"  ""
iso iso_chain_off   "$ENTS;$HD"  "$CHAR_HOSTS;$RIG_HOSTS"
iso iso_hosts_only  "$ENTS;$HD"  "$RIG_HOSTS"
iso iso_rigs_only   "$ENTS;$HD"  "$CHAR_HOSTS"
iso iso_chain_off   "$ENTS;$HD"  "$CHAR_HOSTS;$RIG_HOSTS"
iso iso_e_ch        "$ENTS;$HD"  ""
phase base2

send_cmd_now "quit"
sleep 3
if kill -0 "$GAME_PID" 2>/dev/null; then kill -9 "$GAME_PID" 2>/dev/null || true; fi

cp "$CHAN_DIR"/audit_*.csv "$OUT_SUB/" 2>/dev/null || true
cp "$CHAN_DIR"/resp.txt "$OUT_SUB/" 2>/dev/null || true

# ── 汇总：按 mark 聚合帧时/proc/phys 中位（python3 读本目录 CSV）──
python - "$OUT_SUB" <<'EOF'
import csv, glob, os, statistics as st, sys
d = sys.argv[1]
rows = {}
for p in glob.glob(os.path.join(d, "audit_*.csv")):
    with open(p, newline="", encoding="utf-8") as f:
        for r in csv.DictReader(f):
            rows.setdefault(r["mark"], []).append(r)
def med(mark, key):
    v = [float(x[key]) for x in rows.get(mark, []) if x.get(key)]
    return st.median(v) if v else float("nan")
order = [m for m in rows]
print("\n[proc-probe] 每相位中位（frame_ms/proc_ms/phys_ms/fps/draws）")
base = med("base", "frame_ms_avg")
for m in order:
    fm, pr, ph = med(m, "frame_ms_avg"), med(m, "proc_ms"), med(m, "phys_ms")
    fp, dr = med(m, "fps"), med(m, "draw_calls")
    gain = (base - fm) if m != "base" else 0.0
    print("  %-12s n=%-3d frame=%6.2fms proc=%6.2f phys=%6.2f fps=%5.1f draws=%4.0f  停摆省=%6.2fms"
          % (m, len(rows[m]), fm, pr, ph, fp, dr, gain))
EOF

WIN_DIR="$(cygpath -w "$OUT_SUB" 2>/dev/null || echo "$OUT_SUB")"
echo "[proc-probe] 产物 → $WIN_DIR"

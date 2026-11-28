#!/usr/bin/env bash
# 世界地图「反复操作」显存 / 节点探针的连跑入口：选定场景各起一次（不可见桌面，经 shot.sh），
# 全部输出写进一份日志，再交 cycle_probe_chart.py 出图。
#
#   bash tools/dev/world_map_cycle_probe.sh [--out <目录>] [--only a,b] [--n 40] [--warmup 3]
#                                          [--leak nodes,tree,tex] [--timeout 900] [--no-chart] [--no-shots]
#                                          [--append]
#
# 默认五个场景全跑、每场景 40 轮、预热 3 轮，产物 temp/shots_w2/cycle_log.txt + cycles.png + shots/
# （各场景首轮截图，自证真渲染；--no-shots 不截）。整批重跑覆盖旧日志，--append 续写。
# 场景与判定口径见 tests/dev/world_map_cycle_probe.gd 头注。
# 自检——三种泄漏各只被一条判据抓到，判定都必须翻成 GROWING（本入口随之退出码 1）：
#   bash tools/dev/world_map_cycle_probe.sh --only l3toggle --n 8 --leak nodes,tree,tex --out temp/shots_w2/leakcheck
# --leak 给了逗号列表时，每个场景按列表逐种各起一次。
# 退出码：0 = 所跑场景全 FLAT；1 = 有 GROWING；2 = 有场景没出判定（起不来 / 超时 / 装配失败）。
set -uo pipefail

SCENE="res://tests/dev/world_map_cycle_probe.tscn"
ALL="l3toggle political drill l1 zoom"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"

out="temp/shots_w2"; only=""; n=40; warmup=3; leak=""; timeout_sec=900; do_chart=1; do_shots=1; append=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) out="$2"; shift 2 ;;
    --only) only="$2"; shift 2 ;;
    --n) n="$2"; shift 2 ;;
    --warmup) warmup="$2"; shift 2 ;;
    --leak) leak="$2"; shift 2 ;;
    --timeout) timeout_sec="$2"; shift 2 ;;
    --no-chart) do_chart=0; shift ;;
    --no-shots) do_shots=0; shift ;;
    --append) append=1; shift ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done
list="$ALL"
[[ -n "$only" ]] && list="${only//,/ }"
leaks="none"
[[ -n "$leak" ]] && leaks="${leak//,/ }"

mkdir -p "$out"
log="$out/cycle_log.txt"
[[ $append -eq 1 ]] || : > "$log"
export PROBE_N="$n" PROBE_WARMUP="$warmup"
if [[ $do_shots -eq 1 ]]; then export PROBE_SHOT_DIR="$(cygpath -m "$root/$out/shots")"; else unset PROBE_SHOT_DIR; fi

growing=0; broken=0; verdicts=()
for s in $list; do
  for lk in $leaks; do
    tag="场景 $s leak=$lk（n=$n warmup=$warmup）$(date '+%F %T')"
    echo "===== $tag =====" | tee -a "$log"
    before="$(wc -l < "$log")"
    if [[ "$lk" == "none" ]]; then unset PROBE_LEAK; else export PROBE_LEAK="$lk"; fi
    PROBE_CYCLE="$s" bash "$root/tools/dev/shot.sh" --timeout "$timeout_sec" "$SCENE" 2>&1 | tee -a "$log"
    code=${PIPESTATUS[0]}
    line="$(tail -n +"$((before + 1))" "$log" | grep "^CYCLE_SUMMARY $s " | tail -1)"
    case "$code" in
      0) verdicts+=("FLAT     $tag") ;;
      1) growing=$((growing + 1)); verdicts+=("GROWING  $tag") ;;
      *)
        broken=$((broken + 1)); verdicts+=("未出判定 $tag")
        echo "[cycle_probe] 场景 $s leak=$lk 没出判定（退出码 $code）" | tee -a "$log" >&2 ;;
    esac
  done
done

echo "----- 判定汇总（每次起跑一行）-----" | tee -a "$log"
for v in "${verdicts[@]}"; do echo "$v" | tee -a "$log"; done

chart_code=0
if [[ $do_chart -eq 1 ]]; then
  "${PYTHON:-python}" "$here/cycle_probe_chart.py" "$log" --out "$out/cycles.png" || chart_code=$?
fi
echo "[cycle_probe] 日志：$(cygpath -w "$root/$log")"
[[ $do_chart -eq 1 ]] && echo "[cycle_probe] 图：$(cygpath -w "$root/$out/cycles.png")"
[[ $do_shots -eq 1 ]] && echo "[cycle_probe] 截图目录：$(cygpath -w "$root/$out/shots")"
echo "[cycle_probe] GROWING=$growing 未出判定=$broken 出图失败=$chart_code"
if [[ $broken -gt 0 ]]; then exit 2; fi
if [[ $growing -gt 0 ]]; then exit 1; fi
exit 0

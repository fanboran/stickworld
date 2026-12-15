#!/usr/bin/env bash
# 每域性能预算采集入口（复用现有 battle_perf / world_perf / arena_renderperf / smap_first_open）。
#
# 用法：
#   bash tools/dev/perf_budget.sh list
#       打印每域探针命令与预算阈值（阈值唯一真相源：tools/dev/perf_budget_targets.json）
#   bash tools/dev/perf_budget.sh collect [域 ...] [--out <目录>] [--strict]
#       顺序跑指定域探针（缺省 = 全量），原始日志与 summary.csv / summary.md 落 <目录>；
#       缺省输出目录 <仓库根>/temp/perf/budget_<时间戳>/。
#       可用域：sim_tick battle_render world_render arena_breakdown smap_open
#       --strict：任一预算不过则退出码 1（默认只出报表、退出码跟随探针是否产出数据）
#   bash tools/dev/perf_budget.sh parse <目录> [域列表]
#       只解析已采集日志，重出 summary（不跑探针）
#
# 口径与禁止事项遵循 docs/技术/规范/性能量测规范.md：关声音、固定 1920x1080、同条件配对；
# 带渲染探针一律经 tools/dev/shot.sh 起在不可见桌面（不占屏/不抢焦点）。
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
# shellcheck source=env_detect.sh
source "$HERE/env_detect.sh"
TARGETS="$HERE/perf_budget_targets.json"
PARSER="$HERE/perf_budget_parse.py"

usage() {
	sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
}

find_python() {
	local p
	p="$(sw_find_python)"
	if [ -z "$p" ]; then
		for c in python3 python; do
			p="$(command -v "$c" 2>/dev/null || true)"
			[ -n "$p" ] && break
		done
	fi
	printf '%s' "$p"
}

PY="$(find_python)"
if [ -z "$PY" ]; then
	echo "[perf-budget] 未找到 Python（解析报表需要标准库 Python 3）" >&2
	exit 2
fi

MODE="${1:-list}"
[ $# -gt 0 ] && shift || true
OUT_DIR=""
STRICT=0
DOMAINS=()
if [ "$MODE" = "list" ]; then
	"$PY" - "$TARGETS" <<'PY'
import json, sys
cfg = json.load(open(sys.argv[1], encoding="utf-8"))
print("每域性能预算（阈值源：tools/dev/perf_budget_targets.json）")
print()
print("%-16s %-46s %s" % ("域", "预算门槛", "探针命令"))
print("-" * 120)
for name, d in cfg["domains"].items():
    rules = "; ".join("%s %s %s" % (m["key"], m["op"], m["value"]) for m in d.get("metrics", []))
    print("%-16s %-46s %s" % (name, rules, d.get("command", "")))
print()
print("StickProf 分域预算（arena_breakdown 最终窗口估算，%s 秒窗口）：" % cfg.get("arena_window_secs", 10))
for d in cfg.get("stick_prof_domains", []):
    print("  %-26s ≤ %.1f ms/%s" % (d["name"], d["budget_ms"], "帧" if d["basis"] == "frame" else "tick"))
PY
	exit 0
fi

if [ "$MODE" = "collect" ]; then
	while [ $# -gt 0 ]; do
		case "$1" in
			--out) OUT_DIR="$2"; shift 2 ;;
			--strict) STRICT=1; shift ;;
			--only) IFS=',' read -r -a _more <<< "$2"; DOMAINS+=("${_more[@]}"); shift 2 ;;
			-*) echo "[perf-budget] 未知选项：$1" >&2; exit 2 ;;
			*) IFS=',' read -r -a _more <<< "$1"; DOMAINS+=("${_more[@]}"); shift ;;
		esac
	done
elif [ "$MODE" = "parse" ]; then
	[ $# -ge 1 ] || { usage >&2; exit 2; }
	OUT_DIR="$1"; shift
	if [ $# -gt 0 ]; then
		IFS=',' read -r -a DOMAINS <<< "$1"
	fi
else
	echo "[perf-budget] 未知命令：$MODE" >&2
	usage >&2
	exit 2
fi

STAMP="$(date +%Y%m%d_%H%M%S)"
if [ -z "$OUT_DIR" ]; then
	OUT_DIR="$ROOT/temp/perf/budget_${STAMP}"
else
	case "$OUT_DIR" in
		/*|[A-Za-z]:*) ;;
		*) OUT_DIR="$ROOT/$OUT_DIR" ;;
	esac
fi
mkdir -p "$OUT_DIR" || exit 2
OUT_DIR="$(cd "$OUT_DIR" && pwd)"

if [ ${#DOMAINS[@]} -eq 0 ]; then
	DOMAINS=(sim_tick battle_render world_render arena_breakdown smap_open)
fi
# 若 parse 模式未指定域，取目录内已有日志名
if [ "$MODE" = "parse" ] && [ ${#DOMAINS[@]} -eq 0 ]; then
	DOMAINS=()
	for d in sim_tick battle_render world_render arena_breakdown smap_open; do
		[ -f "$OUT_DIR/$d.log" ] && DOMAINS+=("$d")
	done
fi
if [ ${#DOMAINS[@]} -eq 0 ]; then
	echo "[perf-budget] 无日志可解析：$OUT_DIR" >&2
	exit 2
fi

if [ "$MODE" = "collect" ]; then
	godot="$(sw_find_godot)"
	if [ -z "$godot" ]; then
		echo "[perf-budget] 未找到 Godot 4.x（设置 GODOT_BIN 或跑 bash tools/bootstrap.sh）" >&2
		exit 2
	fi
	export GODOT_BIN="$godot"
	export GODOT="$godot"
	export STICK_DEV_QUIET=1
	STICK_WORLD="$ROOT/stick-world"

	run_domain() {
		local dom="$1" log="$OUT_DIR/$1.log" rc=0
		echo "[perf-budget] ── $dom ──（日志 $log）"
		case "$dom" in
			sim_tick)
				"$godot" --headless --path "$STICK_WORLD" \
					res://tests/dev/battle_perf.tscn -- --preset=1 --headless-measure \
					> "$log" 2>&1 || rc=$?
				;;
			battle_render)
				bash "$ROOT/tools/dev/shot.sh" --project "$ROOT" --size 1920x1080 --timeout 300 \
					--godot "$godot" res://tests/dev/battle_perf.tscn -- --preset=1 \
					> "$log" 2>&1 || rc=$?
				;;
			world_render)
				bash "$ROOT/tools/dev/shot.sh" --project "$ROOT" --size 1920x1080 --timeout 300 \
					--godot "$godot" res://tests/dev/world_perf.tscn \
					> "$log" 2>&1 || rc=$?
				;;
			arena_breakdown)
				STICK_PROF=1 bash "$STICK_WORLD/tools/dev/arena_renderperf.sh" 1 20 10 budget \
					> "$log" 2>&1 || rc=$?
				;;
			smap_open)
				bash "$STICK_WORLD/tools/perf/smap_first_open.sh" 3 \
					> "$log" 2>&1 || rc=$?
				;;
			*)
				echo "[perf-budget] 未知域：$dom（list 查看可用域）" >&2
				return 2 ;;
		esac
		echo "[perf-budget] $dom 探针退出码=$rc"
		return 0
	}
	for d in "${DOMAINS[@]}"; do
		run_domain "$d" || exit 2
	done
fi

DOMAIN_CSV="$(IFS=,; echo "${DOMAINS[*]}")"
if [ "$STRICT" -eq 1 ]; then
	"$PY" "$PARSER" --out "$OUT_DIR" --targets "$TARGETS" --domains "$DOMAIN_CSV" --fail-on-budget
else
	"$PY" "$PARSER" --out "$OUT_DIR" --targets "$TARGETS" --domains "$DOMAIN_CSV"
fi

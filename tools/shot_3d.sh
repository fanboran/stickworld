#!/usr/bin/env bash
# 静默 3D 出图回归入口（不占屏、不抢焦点、静音；跨平台按平台选静默宿主）。
#
# 用法：
#   bash tools/shot_3d.sh [预设] [--out <目录>] [--size 宽x高] [--timeout 秒]
#                         [--scene <res://场景>] [--godot <exe>] [--list] [-- 透传场景参数...]
#
# 预设：
#   city_live   当前可跑的 HD-2D 3D 街景出图工装（旧街景；固定 seed=0 / zoom=1.0 / 冻结时噪），
#               产物 live_<档>_cam<i>.png。注意：这不是 M0 重启后的街景验收。
#   m0_street   M0 重启后街景验收预留位：要求工程内存在 res://tests/dev/m0_street_shots.tscn；
#               场景尚未落地时明确报错退出（不伪造街景验收）。
#   smoke3d     静默 3D 出图管线自检（不依赖业务模块/资产）：固定机位渲染几何体并校验 PNG 落盘。
#   任意场景：--scene <res://场景> [--out <目录>] [-- 场景参数]
#
# 默认输出目录：<仓库根>/temp/shots/<预设或场景名>_<时间戳>/；每次运行写 summary.txt
# （命令、退出码、分辨率、每张 png 的字节数与 sha256），同时更新 temp/shots/latest.txt。
# 平台静默方式：
#   Windows        → tools/dev/shot.sh（shot_host.ps1 创建不可见桌面，进程整个跑在隐藏桌面上）
#   Linux          → xvfb-run -a（无实屏/不抢焦点；缺 xvfb-run 且无 DISPLAY 时明确报错）
#   macOS          → 无不可见桌面包装，直接带窗但静音（--audio-driver Dummy）
# 退出码 = 场景退出码；无任何 png 落盘 = 1；预设不可用/参数错误 = 2；静默宿主缺失 = 125。
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
# shellcheck source=dev/env_detect.sh
source "$HERE/dev/env_detect.sh"

SIZE="1920x1080"
TIMEOUT=""
OUT_DIR=""
GODOT_ARG=""
SCENE_ARG=""
PRESET=""
EXTRA=()

usage() {
	sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'
}

list_presets() {
	cat <<'EOF'
可用预设：
  city_live   当前可跑 3D 街景工装：res://tests/dev/city_live_shot.tscn（固定 seed=0 zoom=1.0；旧街景，非 M0 验收）
  m0_street   M0 街景验收预留：res://tests/dev/m0_street_shots.tscn（当前工程内尚未落地）
  smoke3d     静默 3D 出图管线自检：res://tests/dev/shot_3d_smoke.tscn（固定机位，不依赖业务场景）
通用模式：
  bash tools/shot_3d.sh --scene res://tests/dev/<scene>.tscn --out <目录> [-- <场景参数>]
EOF
}

while [ $# -gt 0 ]; do
	case "$1" in
		--out) [ $# -ge 2 ] || { echo "[shot_3d] --out 缺参数" >&2; exit 2; }; OUT_DIR="$2"; shift 2 ;;
		--size) [ $# -ge 2 ] || { echo "[shot_3d] --size 缺参数" >&2; exit 2; }; SIZE="$2"; shift 2 ;;
		--timeout) [ $# -ge 2 ] || { echo "[shot_3d] --timeout 缺参数" >&2; exit 2; }; TIMEOUT="$2"; shift 2 ;;
		--scene) [ $# -ge 2 ] || { echo "[shot_3d] --scene 缺参数" >&2; exit 2; }; SCENE_ARG="$2"; shift 2 ;;
		--godot) [ $# -ge 2 ] || { echo "[shot_3d] --godot 缺参数" >&2; exit 2; }; GODOT_ARG="$2"; shift 2 ;;
		--list) list_presets; exit 0 ;;
		-h|--help) usage; exit 0 ;;
		--) shift; EXTRA=("$@"); break ;;
		-*) echo "[shot_3d] 未知选项：$1（--help 查看用法）" >&2; exit 2 ;;
		*)
			if [ -z "$PRESET" ] && [ -z "$SCENE_ARG" ]; then PRESET="$1"; shift
			else echo "[shot_3d] 多余参数：$1" >&2; exit 2; fi ;;
	esac
done
if [ -n "$PRESET" ] && [ -n "$SCENE_ARG" ]; then
	echo "[shot_3d] 预设与 --scene 只能二选一" >&2; exit 2
fi
if [ -z "$PRESET" ] && [ -z "$SCENE_ARG" ]; then
	PRESET="city_live"
fi
case "$SIZE" in
	*x*) WIDTH="${SIZE%x*}"; HEIGHT="${SIZE#*x}" ;;
	*) echo "[shot_3d] --size 格式应为 宽x高：$SIZE" >&2; exit 2 ;;
esac

# ── 预设定义（固定机位/场景参数）──
SCENE=""
PRESET_ARGS=()
EXPECT_GLOB="*.png"
if [ -n "$SCENE_ARG" ]; then
	PRESET_NAME="scene"
	SCENE="$SCENE_ARG"
	[ -n "$TIMEOUT" ] || TIMEOUT=600
else
	case "$PRESET" in
		city_live)
			PRESET_NAME="city_live"
			SCENE="res://tests/dev/city_live_shot.tscn"
			[ -n "$TIMEOUT" ] || TIMEOUT=900
			# 固定机位与场景参数：seed=0 与主街宿主同种子；zoom=1.0 进图档；冻结颗粒/云牌（默认开）
			PRESET_ARGS=("--seed=0" "--zoom=1.0")
			EXPECT_GLOB="live_*.png"
			;;
		m0_street)
			PRESET_NAME="m0_street"
			SCENE="res://tests/dev/m0_street_shots.tscn"
			[ -n "$TIMEOUT" ] || TIMEOUT=900
			if [ ! -f "$ROOT/stick-world/tests/dev/m0_street_shots.tscn" ]; then
				echo "[shot_3d] M0 街景场景尚未落地：$ROOT/stick-world/tests/dev/m0_street_shots.tscn" >&2
				echo "[shot_3d] 不伪造街景验收；当前可跑预设：city_live（旧街景工装）、smoke3d（管线自检）" >&2
				exit 2
			fi
			;;
		smoke3d)
			PRESET_NAME="smoke3d"
			SCENE="res://tests/dev/shot_3d_smoke.tscn"
			[ -n "$TIMEOUT" ] || TIMEOUT=120
			EXPECT_GLOB="shot3d_smoke.png"
			;;
		*)
			echo "[shot_3d] 未知预设：$PRESET（--list 查看可用预设）" >&2
			exit 2
			;;
	esac
fi

# ── Godot 路径 ──
if [ -n "$GODOT_ARG" ]; then
	GODOT_EXE="$GODOT_ARG"
elif [ -n "${GODOT_BIN:-}" ] && [ ! -f "$GODOT_BIN" ]; then
	echo "[shot_3d] GODOT_BIN 指向的文件不存在：$GODOT_BIN" >&2; exit 2
else
	GODOT_EXE="$(sw_find_godot)"
fi
if [ -z "$GODOT_EXE" ] || [ ! -f "$GODOT_EXE" ]; then
	echo "[shot_3d] 未找到 Godot 4.x（设置 GODOT_BIN 或跑 bash tools/bootstrap.sh）" >&2; exit 2
fi
if ! sw_godot_is_v4 "$GODOT_EXE"; then
	echo "[shot_3d] Godot 版本不是 4.x：$GODOT_EXE（$(sw_godot_version "$GODOT_EXE")）" >&2; exit 2
fi

# ── 输出目录（绝对路径，Godot 侧用本机原生分隔符）──
STAMP="$(date +%Y%m%d_%H%M%S)"
if [ -z "$OUT_DIR" ]; then
	OUT_DIR="$ROOT/temp/shots/${PRESET_NAME}_${STAMP}"
else
	case "$OUT_DIR" in
		/*|[A-Za-z]:*) ;;
		*) OUT_DIR="$ROOT/$OUT_DIR" ;;
	esac
fi
mkdir -p "$OUT_DIR" || { echo "[shot_3d] 无法创建输出目录：$OUT_DIR" >&2; exit 2; }
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
OUT_NATIVE="$OUT_DIR"
if sw_is_windows && command -v cygpath >/dev/null 2>&1; then
	OUT_NATIVE="$(cygpath -m "$OUT_DIR")"
fi

# 场景参数：预设固定参数 → --out → 用户透传（后者可覆盖前者）
ARGS=("${PRESET_ARGS[@]}" "--out=$OUT_NATIVE")
if [ ${#EXTRA[@]} -gt 0 ]; then
	ARGS+=("${EXTRA[@]}")
fi

# ── 平台静默宿主 ──
LOG="$OUT_DIR/console.log"
CMD_DESC=""
if sw_is_windows; then
	CMD_DESC="bash $ROOT/tools/dev/shot.sh --project $ROOT --size $SIZE --timeout $TIMEOUT --godot $GODOT_EXE $SCENE -- ${ARGS[*]}"
elif sw_is_macos; then
	CMD_DESC="$GODOT_EXE --path $ROOT/stick-world --audio-driver Dummy --resolution $SIZE $SCENE -- ${ARGS[*]}"
else
	CMD_DESC="$GODOT_EXE --path $ROOT/stick-world --audio-driver Dummy --resolution $SIZE $SCENE -- ${ARGS[*]}"
	if command -v xvfb-run >/dev/null 2>&1; then
		CMD_DESC="xvfb-run -a -s '-screen 0 ${WIDTH}x${HEIGHT}x24' $CMD_DESC"
	fi
fi

run_scene() {
	if sw_is_windows; then
		STICK_DEV_QUIET="${STICK_DEV_QUIET:-1}" bash "$ROOT/tools/dev/shot.sh" \
			--project "$ROOT" --size "$SIZE" --timeout "$TIMEOUT" --godot "$GODOT_EXE" \
			"$SCENE" -- "${ARGS[@]}"
	elif sw_is_macos; then
		echo "[shot_3d] 提示：macOS 无不可见桌面包装，将直接带窗但静音运行" >&2
		"$GODOT_EXE" --path "$ROOT/stick-world" --audio-driver Dummy --resolution "$SIZE" \
			"$SCENE" -- "${ARGS[@]}"
	else
		if command -v xvfb-run >/dev/null 2>&1; then
			xvfb-run -a -s "-screen 0 ${WIDTH}x${HEIGHT}x24" \
				"$GODOT_EXE" --path "$ROOT/stick-world" --audio-driver Dummy --resolution "$SIZE" \
				"$SCENE" -- "${ARGS[@]}"
		elif [ -n "${DISPLAY:-}" ]; then
			echo "[shot_3d] 未找到 xvfb-run，使用现有 DISPLAY 直接带窗但静音运行" >&2
			"$GODOT_EXE" --path "$ROOT/stick-world" --audio-driver Dummy --resolution "$SIZE" \
				"$SCENE" -- "${ARGS[@]}"
		else
			echo "[shot_3d] Linux 无头出图需要 xvfb-run（apt install xvfb），当前无 DISPLAY" >&2
			return 125
		fi
	fi
}

echo "[shot_3d] 预设=$PRESET_NAME 场景=$SCENE 分辨率=$SIZE 超时=${TIMEOUT}s"
echo "[shot_3d] 输出=$OUT_DIR"
run_scene 2>&1 | tee "$LOG"
rc=${PIPESTATUS[0]}

# ── 收集产物与汇总报告 ──
SHOTS=()
while IFS= read -r _png; do
	[ -n "$_png" ] && SHOTS+=("$_png")
done < <(find "$OUT_DIR" -maxdepth 2 -type f -name '*.png' 2>/dev/null | sort)
sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | awk '{print $1}'
	elif command -v shasum >/dev/null 2>&1; then
		shasum -a 256 "$1" | awk '{print $1}'
	else
		echo "-"
	fi
}
mkdir -p "$ROOT/temp/shots"
SUMMARY="$OUT_DIR/summary.txt"
{
	echo "preset: $PRESET_NAME"
	echo "scene: $SCENE"
	echo "resolution: $SIZE"
	echo "exit_code: $rc"
	echo "timestamp: $STAMP"
	echo "command: $CMD_DESC"
	echo "output_native: $OUT_NATIVE"
	echo "shots: ${#SHOTS[@]}"
	for p in "${SHOTS[@]}"; do
		printf '%s\t%s\t%s\n' "$(sha256_of "$p")" "$(wc -c < "$p" | tr -d ' ')" "${p#"$OUT_DIR"/}"
	done
} > "$SUMMARY"
printf '%s\n' "$OUT_DIR" > "$ROOT/temp/shots/latest.txt"

echo
echo "[shot_3d] 退出码=$rc  产物=${#SHOTS[@]} 张"
if [ ${#SHOTS[@]} -gt 0 ]; then
	for p in "${SHOTS[@]}"; do
		echo "  $(basename "$p")  $(wc -c < "$p" | tr -d ' ') bytes"
	done
fi
echo "[shot_3d] 汇总: $SUMMARY"

if [ "$rc" -ne 0 ]; then
	exit "$rc"
fi
if [ ${#SHOTS[@]} -eq 0 ]; then
	echo "[shot_3d] 回归失败：没有 png 落盘（期望 $EXPECT_GLOB）" >&2
	exit 1
fi
exit 0

#!/usr/bin/env bash
# 导出包内「完整六拍通关」验证（release 二进制 + 真测试套件）：
#   1) 临时放开 export_presets.cfg 的 tests/* 排除（备份后改、结束恢复）
#   2) 导出 Windows release 包到独立目录
#   3) 包内直接跑 res://tests/integration/test_full_campaign.tscn
#      （新游戏→立国→建军→出征→占领→终局，5 用例/111 断言）
#   4) 以测试汇总（5 / 5 通过）判定 PASS/FAIL；脚本退出码同步
#
# 用法：
#   tools/dev/export_full_campaign.sh                 # 导出 + 包内跑完整六拍
#   tools/dev/export_full_campaign.sh -SkipRun        # 只导出 QA 包
#   tools/dev/export_full_campaign.sh -OutDir <dir>   # 自定义产物根目录
#
# 产物：stick-world/temp/export-campaign/<时间戳>/
#   stick-world.exe / stick-world.pck / export.log / run.log / report.md
#
# 说明：这是 QA 专用包（包含 tests/ 脚本，体积略大）；正式发行包用
# tools/dev/export_full_flow.sh（tests 排除 + --smoke-campaign 最小链路）。

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
PROJECT_DIR_WIN="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
	PROJECT_DIR_WIN="$(cygpath -m "$PROJECT_DIR")"
fi
GODOT="${GODOT:-F:/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe}"
EXPORT_PRESET="${EXPORT_PRESET:-Windows Desktop}"
SKIP_RUN=0
OUT_ROOT=""
TS="$(date +%Y%m%d-%H%M%S)"

while [ $# -gt 0 ]; do
	case "$1" in
		-SkipRun) SKIP_RUN=1; shift ;;
		-OutDir) OUT_ROOT="$2"; shift 2 ;;
		-h|--help) sed -n '1,25p' "$0"; exit 0 ;;
		*) echo "[export-campaign] 未知参数: $1"; exit 2 ;;
	esac
done
[ -n "$OUT_ROOT" ] || OUT_ROOT="$PROJECT_DIR/temp/export-campaign"
OUT_DIR="$OUT_ROOT/$TS"
mkdir -p "$OUT_DIR"
EXE="$OUT_DIR/stick-world.exe"
PCK="$OUT_DIR/stick-world.pck"
REPORT="$OUT_DIR/report.md"
EXPORT_LOG="$OUT_DIR/export.log"
RUN_LOG="$OUT_DIR/run.log"
PRESET_CFG="$PROJECT_DIR/export_presets.cfg"
PRESET_BAK="$OUT_DIR/export_presets.cfg.bak"

win_path() { cygpath -w "$1" 2>/dev/null || echo "$1"; }

VERDICT="PASS"
REASONS=""
RUN_CODE="SKIP"
SUMMARY=""

fail() {
	VERDICT="FAIL"
	REASONS="${REASONS}- $1"$'\n'
}

restore_preset() {
	if [ -f "$PRESET_BAK" ]; then
		cp -f "$PRESET_BAK" "$PRESET_CFG"
		rm -f "$PRESET_BAK"
	fi
}
trap restore_preset EXIT

echo "[export-campaign] Godot : $GODOT"
echo "[export-campaign] 项目  : $PROJECT_DIR_WIN"
echo "[export-campaign] 产物  : $(win_path "$OUT_DIR")"

[ -f "$GODOT" ] || fail "Godot 可执行文件不存在：$GODOT"
[ -f "$PRESET_CFG" ] || fail "缺少 export_presets.cfg"
[ "$VERDICT" = "PASS" ] || { restore_preset; exit 1; }

# ── 1) 临时放开 tests/ 排除（QA 包需要测试套件随包）──
cp -f "$PRESET_CFG" "$PRESET_BAK"
python - "$PRESET_CFG" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
# 只动 Windows Desktop 预设行内的排除表：去掉 tests/* 与 tests/**/*
s = s.replace('tests/*,tests/**/*,', '').replace(',tests/*,tests/**/*', '').replace('tests/*,', '').replace('tests/**/*,', '')
open(p, 'w', encoding='utf-8').write(s)
PY
echo "[export-campaign] 临时放开 tests/* 排除（结束后恢复）"

# ── 2) 导出 QA 包 ──
set +e
"$GODOT" --headless --path "$PROJECT_DIR_WIN" --export-release "$EXPORT_PRESET" "$(win_path "$EXE")" 2>&1 | tee "$EXPORT_LOG"
EXPORT_CODE="${PIPESTATUS[0]}"
set -u
[ "$EXPORT_CODE" -eq 0 ] || fail "导出失败（exit ${EXPORT_CODE}），见 $(win_path "$EXPORT_LOG")"
[ -f "$EXE" ] || fail "未生成可执行文件"
[ -f "$PCK" ] || fail "未生成 pck"

# ── 3) 包内跑完整六拍 ──
if [ "$VERDICT" = "PASS" ] && [ "$SKIP_RUN" -eq 0 ]; then
	echo "[export-campaign] 包内运行 test_full_campaign（最长 600s）…"
	set +e
	timeout 600 "$EXE" --headless -- --qa-scene=res://tests/integration/test_full_campaign.tscn --fresh-start >"$RUN_LOG" 2>&1
	RUN_CODE="$?"
	set -u
	SUMMARY="$(grep -aE '测试汇总' "$RUN_LOG" | tail -1)"
	case "$RUN_CODE" in
		0) : ;;
		139) echo "[export-campaign] [WARN] 退出期段错误（exit 139），以测试汇总为准" ;;
		*) fail "包内测试进程退出码 ${RUN_CODE}（124=超时）" ;;
	esac
	if printf '%s' "$SUMMARY" | grep -q '5 / 5 通过'; then
		:
	else
		fail "包内测试未全绿：${SUMMARY:-无汇总行}"
	fi
fi

# ── 4) 报告 ──
{
	echo "# 导出包完整六拍通关报告（$TS）"
	echo ""
	echo "- 判定：**$VERDICT**"
	echo "- 导出预设：$EXPORT_PRESET（临时包含 tests/，QA 专用包）"
	echo "- 包内命令：\`timeout 600 \"$(win_path "$EXE")\" --headless -- --qa-scene=res://tests/integration/test_full_campaign.tscn --fresh-start\`"
	echo "- 包内退出码：$RUN_CODE"
	echo "- 测试汇总：${SUMMARY:-（未运行）}"
	echo ""
	echo "## 产物（绝对路径）"
	echo ""
	echo "- 可执行：\`$(win_path "$EXE")\`"
	echo "- 资源包：\`$(win_path "$PCK")\`"
	echo "- 导出日志：\`$(win_path "$EXPORT_LOG")\`"
	echo "- 运行日志：\`$(win_path "$RUN_LOG")\`"
	if [ -n "$REASONS" ]; then
		echo ""
		echo "## 失败原因"
		echo ""
		printf '%s' "$REASONS"
	fi
	echo ""
	echo "## 运行输出摘录（末 60 行）"
	echo ""
	if [ -f "$RUN_LOG" ]; then
		echo '```'
		tail -n 60 "$RUN_LOG"
		echo '```'
	fi
} > "$REPORT"

echo "[export-campaign] 报告: $(win_path "$REPORT")"
echo "[export-campaign] 判定: $VERDICT"
[ "$VERDICT" = "PASS" ] || exit 1
exit 0

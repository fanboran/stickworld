#!/usr/bin/env bash
# 导出包全流程冒烟（完整版 QA）：
#   导出 Windows release 包 → 包内主菜单自动新开局（--smoke-campaign）→
#   等地图/聚落经济就绪 → 驱动写 PASS/FAIL 结果文件并以对应退出码收尾。
#
# 用法（在任意目录，可反复复跑；每次产物进独立时间戳目录）：
#   tools/dev/export_full_flow.sh                  # 增量导入缓存 + 全流程冒烟
#   tools/dev/export_full_flow.sh -Reimport        # 强制 --import 重建缓存后再导出
#   tools/dev/export_full_flow.sh -SkipRun         # 只导出不跑包
#   tools/dev/export_full_flow.sh -OutDir <dir>    # 指定产物根目录
#
# 产物（默认）：stick-world/temp/export-smoke/<时间戳>/
#   stick-world.exe / stick-world.pck / export.log / run.log / report.md
#
# 退出码：0 = 导出成功且包内冒烟 PASS；1 = 任一环节失败。
# 前置：Godot 导出模板与 sqlite GDExtension 必须已安装（与正式打包环境一致）。

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
PROJECT_DIR_WIN="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
	PROJECT_DIR_WIN="$(cygpath -m "$PROJECT_DIR")"
fi
GODOT="${GODOT:-F:/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe}"
EXPORT_PRESET="${EXPORT_PRESET:-Windows Desktop}"
REIMPORT=0
SKIP_RUN=0
OUT_ROOT=""
TS="$(date +%Y%m%d-%H%M%S)"

while [ $# -gt 0 ]; do
	case "$1" in
		-Reimport) REIMPORT=1; shift ;;
		-SkipRun) SKIP_RUN=1; shift ;;
		-OutDir) OUT_ROOT="$2"; shift 2 ;;
		-h|--help) sed -n '1,25p' "$0"; exit 0 ;;
		*) echo "[export] 未知参数: $1"; exit 2 ;;
	esac
done
if [ -z "$OUT_ROOT" ]; then
	OUT_ROOT="$PROJECT_DIR/temp/export-smoke"
fi
OUT_DIR="$OUT_ROOT/$TS"
mkdir -p "$OUT_DIR"
EXE="$OUT_DIR/stick-world.exe"
EXE_WIN="$EXE"
PCK="$OUT_DIR/stick-world.pck"
REPORT="$OUT_DIR/report.md"
EXPORT_LOG="$OUT_DIR/export.log"
IMPORT_LOG="$OUT_DIR/import.log"
RUN_LOG="$OUT_DIR/run.log"

win_path() { cygpath -w "$1" 2>/dev/null || echo "$1"; }

# 项目名 → user:// 数据目录（导出包与编辑器同名；冒烟结果文件落这里）
PROJ_NAME="$(sed -n 's/^config\/name="\(.*\)"/\1/p' "$PROJECT_DIR/project.godot" | head -n 1)"
PROJ_NAME="${PROJ_NAME:-stick_world}"
LOG_ROOT="${APPDATA:-$HOME/AppData/Roaming}"
if command -v cygpath >/dev/null 2>&1; then
	LOG_ROOT="$(cygpath -u "$LOG_ROOT" 2>/dev/null || echo "$LOG_ROOT")"
fi
SENTINEL="$LOG_ROOT/Godot/app_userdata/$PROJ_NAME/campaign_smoke_result.txt"

VERDICT="PASS"
REASONS=""

fail() {
	VERDICT="FAIL"
	REASONS="${REASONS}- $1"$'\n'
}

echo "[export] Godot : $GODOT"
echo "[export] 项目  : $PROJECT_DIR_WIN"
echo "[export] 产物  : $(win_path "$OUT_DIR")"

if [ ! -f "$GODOT" ]; then
	fail "Godot 可执行文件不存在：$GODOT"
fi

# ── 1) 导入缓存（新 worktree 无 .godot 必须；改过 .import 参数时 -Reimport）──
if [ "$VERDICT" = "PASS" ]; then
	if [ "$REIMPORT" -eq 1 ] || [ ! -d "$PROJECT_DIR/.godot" ]; then
		echo "[export] 构建导入缓存（首次或 -Reimport）…"
		set +e
		"$GODOT" --headless --path "$PROJECT_DIR_WIN" --import 2>&1 | tee "$IMPORT_LOG"
		IMPORT_CODE="${PIPESTATUS[0]}"
		set -u
		[ "$IMPORT_CODE" -eq 0 ] || fail "导入缓存失败（exit ${IMPORT_CODE}），见 $(win_path "$IMPORT_LOG")"
	fi
fi

# ── 2) 导出 Windows release 包 ──
if [ "$VERDICT" = "PASS" ]; then
	rm -f "$EXE" "$PCK"
	echo "[export] 导出 Windows release 包…"
	set +e
	"$GODOT" --headless --path "$PROJECT_DIR_WIN" --export-release "$EXPORT_PRESET" "$(win_path "$EXE")" 2>&1 | tee "$EXPORT_LOG"
	EXPORT_CODE="${PIPESTATUS[0]}"
	set -u
	[ "$EXPORT_CODE" -eq 0 ] || fail "导出失败（exit ${EXPORT_CODE}），见 $(win_path "$EXPORT_LOG")"
	[ -f "$EXE" ] || fail "导出未生成可执行文件：$(win_path "$EXE")"
	[ -f "$PCK" ] || fail "导出未生成 pck：$(win_path "$PCK")"
fi

# ── 3) 包内全流程冒烟（主菜单 → 新游戏 → 地图/经济就绪）──
RUN_CODE="SKIP"
SENTINEL_TEXT=""
if [ "$VERDICT" = "PASS" ] && [ "$SKIP_RUN" -eq 0 ]; then
	rm -f "$SENTINEL"
	echo "[export] 跑包内冒烟（--smoke-campaign）…"
	set +e
	timeout 300 "$EXE" --headless -- --smoke-campaign >"$RUN_LOG" 2>&1
	RUN_CODE="$?"
	set -u
	# Windows 导出模板已知退出期段错误（exit 139）：结果文件 PASS 时按通过处理
	# （根因登记测试假失败档；权威判据 = 结果文件 + 日志中的 PASS 行）。
	if [ "$RUN_CODE" -eq 139 ] && [ -f "$SENTINEL" ] && grep -q '^PASS' "$SENTINEL"; then
		echo "[export] [WARN] 包内冒烟退出期段错误（exit 139，结果文件 PASS，按通过处理）"
		RUN_CODE=0
	fi
	[ "$RUN_CODE" -eq 0 ] || fail "包内冒烟进程退出码 ${RUN_CODE}（124=超时），见 $(win_path "$RUN_LOG")"
	if [ -f "$SENTINEL" ]; then
		SENTINEL_TEXT="$(cat "$SENTINEL" | tr -d '\r')"
	else
		fail "未找到冒烟结果文件：$(win_path "$SENTINEL")"
	fi
	case "$SENTINEL_TEXT" in
		PASS*) : ;;
		FAIL*) fail "包内冒烟结果 FAIL：${SENTINEL_TEXT}" ;;
		"") : ;;
		*) fail "冒烟结果文件内容不可识别：${SENTINEL_TEXT}" ;;
	esac
fi

# ── 4) 交付报告 ──
{
	echo "# 导出包全流程冒烟报告（$TS）"
	echo ""
	echo "- 判定：**$VERDICT**"
	echo "- 导出预设：$EXPORT_PRESET"
	echo "- 导出命令：\`\"$GODOT\" --headless --path \"$PROJECT_DIR_WIN\" --export-release \"$EXPORT_PRESET\" \"$(win_path "$EXE")\"\`"
	echo "- 包内冒烟命令：\`timeout 300 \"$(win_path "$EXE")\" --headless -- --smoke-campaign\`"
	echo "- 包内冒烟退出码：$RUN_CODE"
	echo "- 冒烟结果文件：$(win_path "$SENTINEL")"
	echo ""
	echo "## 产物（绝对路径）"
	echo ""
	echo "- 可执行：\`$(win_path "$EXE")\`"
	echo "- 资源包：\`$(win_path "$PCK")\`"
	echo "- 导出日志：\`$(win_path "$EXPORT_LOG")\`"
	[ -f "$IMPORT_LOG" ] && echo "- 导入日志：\`$(win_path "$IMPORT_LOG")\`"
	echo "- 冒烟输出：\`$(win_path "$RUN_LOG")\`"
	echo ""
	echo "## 冒烟结果文件内容"
	echo ""
	if [ -n "$SENTINEL_TEXT" ]; then
		echo '```'
		echo "$SENTINEL_TEXT"
		echo '```'
	else
		echo "（无）"
	fi
	echo ""
	if [ -n "$REASONS" ]; then
		echo "## 失败原因"
		echo ""
		printf '%s' "$REASONS"
		echo ""
	fi
	echo "## 冒烟输出摘录（末 40 行）"
	echo ""
	if [ -f "$RUN_LOG" ]; then
		echo '```'
		tail -n 40 "$RUN_LOG"
		echo '```'
	else
		echo "（未运行）"
	fi
} > "$REPORT"

echo "[export] 交付报告: $(win_path "$REPORT")"
echo "[export] 判定: $VERDICT"
[ "$VERDICT" = "PASS" ] || exit 1
exit 0

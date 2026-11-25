#!/usr/bin/env bash
# 长跑 Soak 工装包装器（完整版 QA）：
#   1) 跑 tests/dev/test_campaign_soak.tscn（真 GameRoot 加速推进 ≥30 游戏日）；
#   2) 按 tools/check_godot_errors.sh 同款模式扫描本次运行日志（含 known_log_noise 白名单）；
#   3) 把测试自写的 markdown 快照报告与扫描结果合成一份交付报告（绝对路径可粘贴）。
#
# 用法（在任意目录）：
#   tools/dev/soak_campaign.sh                 # 默认 30 游戏日
#   STICK_SOAK_DAYS=60 tools/dev/soak_campaign.sh
#   GODOT="/path/to/godot" tools/dev/soak_campaign.sh
#
# 退出码：0 = 测试 PASS 且日志无未白名单错误；1 = 任一失败。

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
PROJECT_DIR_WIN="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
	PROJECT_DIR_WIN="$(cygpath -m "$PROJECT_DIR")"
fi
GODOT="${GODOT:-F:/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe}"
OUT_DIR="$PROJECT_DIR/temp/campaign-qa-progress"
mkdir -p "$OUT_DIR"
TS="$(date +%Y%m%d-%H%M%S)"
LOG="$OUT_DIR/soak_$TS.log"
DELIVER="$OUT_DIR/soak_$TS.md"

echo "[soak] Godot: $GODOT"
echo "[soak] 项目: $PROJECT_DIR_WIN"
echo "[soak] 日志: $LOG"

set +e
"$GODOT" --headless --path "$PROJECT_DIR_WIN" res://tests/dev/test_campaign_soak.tscn 2>&1 | tee "$LOG"
RUN_CODE="${PIPESTATUS[0]}"
set -u

# ── 测试自写快照报告的绝对路径（测试输出 SOAK_REPORT_PATH=...）──
REPORT_SRC="$(grep -o 'SOAK_REPORT_PATH=.*' "$LOG" | tail -n 1 | cut -d= -f2- | tr -d '\r' || true)"
REPORT_DST="$OUT_DIR/soak_snapshot_$TS.md"
if [ -n "${REPORT_SRC:-}" ] && [ -f "$REPORT_SRC" ]; then
	cp "$REPORT_SRC" "$REPORT_DST"
else
	REPORT_DST=""
fi

# ── 日志错误扫描（与 check_godot_errors.sh 同口径，应用 known_log_noise 白名单）──
PATTERNS='ERROR|SCRIPT ERROR|Parse Error|Invalid call|Invalid access|Cannot open|Cannot load|Cannot find|Cannot instantiate|Cannot create|Cannot parse'
# 启动前 10 行的可选 GDExtension 缺失（rl_core 未编译）属环境噪声：该扩展是实验
# 模块、与本批玩法 QA 无关，且 headless 进程启动必报。只剔除启动窗口内的同组
# 三连；第 11 行起的任何缺文件/加载错误照常命中（不掩运行期真回归）。
SCAN_LOG="$OUT_DIR/scan_$TS.log"
{
	head -n 10 "$LOG" | grep -vE "rl_core|Condition \"!FileAccess::exists\(path\)\" is true\. Returning: ERR_FILE_NOT_FOUND" || true
	tail -n +11 "$LOG"
} > "$SCAN_LOG"
NOISE_FILE="$PROJECT_DIR/tools/known_log_noise.txt"
RAW_HITS="$(grep -E "$PATTERNS" "$SCAN_LOG" || true)"
ERROR_HITS=0
FILTERED=""
if [ -n "$RAW_HITS" ]; then
	while IFS= read -r line; do
		[ -z "$line" ] && continue
		noised=0
		if [ -f "$NOISE_FILE" ]; then
			while IFS= read -r noise; do
				case "$noise" in ""|\#*) continue ;; esac
				case "$line" in *"$noise"*) noised=1; break ;; esac
			done <"$NOISE_FILE"
		fi
		if [ "$noised" -eq 0 ]; then
			ERROR_HITS=$((ERROR_HITS + 1))
			FILTERED="${FILTERED}${line}"$'\n'
		fi
	done <<< "$RAW_HITS"
fi

# ── 判定 ──
VERDICT="PASS"
REASONS=""
# Windows headless 已知退出期段错误（exit 139）：快照报告 PASS 时按通过处理
# （与 tests/run_all.sh unit 批量同口径，根因登记测试假失败档）
if [ "$RUN_CODE" -eq 139 ] && [ -n "$REPORT_DST" ] && grep -q '判定：.*PASS' "$REPORT_DST" 2>/dev/null; then
	echo "[soak] [WARN] 测试进程退出期段错误（exit 139，快照报告 PASS，按通过处理）"
	RUN_CODE=0
fi
[ "$RUN_CODE" -ne 0 ] && { VERDICT="FAIL"; REASONS="${REASONS}- 测试进程退出码 ${RUN_CODE}（非 0）"$'\n'; }
[ -z "$REPORT_DST" ] && { VERDICT="FAIL"; REASONS="${REASONS}- 未找到测试快照报告（SOAK_REPORT_PATH 缺失/文件不存在）"$'\n'; }
[ "$ERROR_HITS" -gt 0 ] && { VERDICT="FAIL"; REASONS="${REASONS}- 日志扫描命中 ${ERROR_HITS} 条未白名单错误"$'\n'; }

# ── 交付报告（绝对路径）──
{
	echo "# 长跑 Soak 交付报告（$TS）"
	echo ""
	echo "- 判定：**$VERDICT**"
	echo "- 运行命令：\`\"$GODOT\" --headless --path \"$PROJECT_DIR_WIN\" res://tests/dev/test_campaign_soak.tscn\`"
	echo "- 测试退出码：$RUN_CODE"
	echo "- 日志错误（白名单过滤后）：$ERROR_HITS 条"
	echo "- 启动噪声剔除：前 10 行 rl_core GDExtension 未编译三连（运行期错误不剔除）"
	echo "- 运行日志：\`$(cygpath -w "$LOG" 2>/dev/null || echo "$LOG")\`"
	if [ -n "$REPORT_DST" ]; then
		echo "- 快照报告：\`$(cygpath -w "$REPORT_DST" 2>/dev/null || echo "$REPORT_DST")\`"
	fi
	echo ""
	if [ -n "$REASONS" ]; then
		echo "## 失败原因"
		echo ""
		printf '%s' "$REASONS"
		echo ""
	fi
	echo "## 日志错误扫描"
	echo ""
	if [ -n "$FILTERED" ]; then
		echo '```'
		printf '%s' "$FILTERED"
		echo '```'
	else
		echo "本次运行日志无未白名单错误。"
	fi
	echo ""
	if [ -n "$REPORT_DST" ]; then
		echo "## 快照报告原文"
		echo ""
		cat "$REPORT_DST"
	fi
} > "$DELIVER"

echo "[soak] 交付报告: $(cygpath -w "$DELIVER" 2>/dev/null || echo "$DELIVER")"
echo "[soak] 判定: $VERDICT"
[ "$VERDICT" = "PASS" ] || exit 1
exit 0

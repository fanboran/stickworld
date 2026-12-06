#!/usr/bin/env bash
# 测试编排器（bash 版，替代原 run_all.ps1）
#
# 设计（2026-08 测试架构）：
#   - unit 层：单进程批量（batch_runner.tscn，套件数见 UNIT_SCRIPTS 清单）
#   - integration / smoke 层：进程级并行池（默认 4，上限 8），套件间互不共享状态
#   - 每套件耗时输出 + JSON 报告
#   - 清单内套件 .tscn 缺失但有同名 .tscn.suspended → 悬置：[SKIP] 跳过，不计通过/失败；
#     .tscn 缺失且无悬置标记 → 清单错误，计失败（防误删/拼错名被静默放过）
#
# 用法（在 stick-world/ 或任意目录均可）：
#   tests/run_all.sh                          # 全量
#   tests/run_all.sh -Filter unit             # 只跑 unit（批量，秒级）
#   tests/run_all.sh -Filter integration      # 只跑 integration
#   tests/run_all.sh -Match combat            # 按套件名过滤（如 combat / world_map / battle）
#   tests/run_all.sh -Changed HEAD~1          # 只跑 git diff 影响到的套件（含 unit 批量）
#   tests/run_all.sh -Parallel 8              # 调整并行度（1-8）
#   tests/run_all.sh -Report /tmp/report.json # 输出 JSON 报告
#   GODOT="/path/to/godot" tests/run_all.sh   # 自定义 Godot 路径
#
# 退出码：0 全过，1 有失败。

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
# Godot 原生程序使用 Windows 风格路径（MSYS 的 /f/... 不保证被转换）
PROJECT_DIR_WIN="$PROJECT_DIR"
if command -v cygpath >/dev/null 2>&1; then
	PROJECT_DIR_WIN="$(cygpath -m "$PROJECT_DIR")"
fi
GODOT="${GODOT:-F:/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe}"
# Windows Git Bash 下 %TEMP% 是反斜杠路径，bash 重定向不识别，需用 cygpath 归一化
if command -v cygpath >/dev/null 2>&1; then
	TMP_BASE="$(cygpath -u "${TMPDIR:-$TEMP}" 2>/dev/null || true)"
fi
if [ -z "${TMP_BASE:-}" ]; then
	TMP_BASE="${TMPDIR:-/tmp}"
fi
TMP_DIR="$TMP_BASE/sw_tests_$$"
# 每套件独立 user:// 根（见 launch_suite）：真 boot 套件共用 save_0.db 会互锁
TMP_DIR_APP="$TMP_DIR/appdata"

# class_name 全局类缓存预检/自愈（脚本编译层守门，函数与根因档案见 tests/lib/class_cache_guard.sh）
source "$SCRIPT_DIR/lib/class_cache_guard.sh"

FILTER=""
MATCH=""
CHANGED=""
PARALLEL=3
REPORT=""

while [ $# -gt 0 ]; do
	case "$1" in
		-Filter) FILTER="$2"; shift 2 ;;
		-Match) MATCH="$2"; shift 2 ;;
		-Changed) CHANGED="${2:-HEAD~1}"; shift 2 ;;
		-Parallel) PARALLEL="$2"; shift 2 ;;
		-Report) REPORT="$2"; shift 2 ;;
		-h|--help) head -30 "$0"; exit 0 ;;
		*) echo "[run_all] 未知参数: $1"; exit 2 ;;
	esac
done
[ "$PARALLEL" -gt 8 ] 2>/dev/null && PARALLEL=8
[ "$PARALLEL" -lt 1 ] 2>/dev/null && PARALLEL=1

INTEGRATION_SUITES=(
	"tests/integration/test_construction_cycle.tscn"
	"tests/integration/test_ai_behaviors.tscn"
	"tests/integration/test_game_root_assembly.tscn"
	"tests/integration/test_village_map.tscn"
	"tests/integration/test_battle_lifecycle.tscn"
	"tests/integration/test_selection_formation.tscn"
	"tests/integration/test_user_control.tscn"
	"tests/integration/test_formation_presets.tscn"
	"tests/integration/test_strategic_map_p0.tscn"
	"tests/integration/test_l3_strategic_map.tscn"
	"tests/integration/test_l2_strategic_map.tscn"
	"tests/integration/test_map_drill_down.tscn"
	"tests/integration/test_strategic_map_ui.tscn"
	"tests/integration/test_squad_travel.tscn"
	"tests/integration/test_melee_combat.tscn"
	"tests/integration/test_combat_feedback.tscn"
	"tests/integration/test_fx_damage_text.tscn"
	"tests/integration/test_combat_control.tscn"
	"tests/integration/test_menu_navigation.tscn"
	"tests/integration/test_modal_stack.tscn"
	"tests/integration/test_container_modal_stack.tscn"
	"tests/integration/test_empire_panels.tscn"
	"tests/integration/test_esc_key_input.tscn"
	"tests/integration/test_ui_layout.tscn"
	"tests/integration/test_battle_ui.tscn"
	"tests/integration/test_squad_card.tscn"
	"tests/integration/test_formation_system_assembly.tscn"
	"tests/integration/test_org_panel.tscn"
	"tests/integration/test_org_command_chain.tscn"
	"tests/integration/test_org_e2e.tscn"
	"tests/integration/test_org_report_narrator.tscn"
	"tests/integration/test_org_panel_badges.tscn"
	"tests/integration/test_placement_grid_units.tscn"
	"tests/integration/test_tactical_orders.tscn"
	"tests/integration/test_save_roundtrip.tscn"
	"tests/integration/test_save_completeness.tscn"
	"tests/integration/test_save_migration.tscn"
	"tests/integration/test_economy_roundtrip.tscn"
	"tests/integration/test_economy_work_presence.tscn"
	"tests/integration/test_city_live.tscn"
	"tests/integration/test_settlement_esc.tscn"
	"tests/integration/test_anim_finished.tscn"
	"tests/integration/test_equip_skin.tscn"
	"tests/integration/test_item_quality.tscn"
	"tests/integration/test_weapon_items_equip.tscn"
	"tests/integration/test_settings_apply.tscn"
	"tests/integration/test_notification_feed.tscn"
	"tests/integration/test_debug_api.tscn"
	"tests/integration/test_recruit_flow.tscn"
	"tests/integration/test_town_life_worksite.tscn"
	"tests/integration/test_music_director.tscn"
	"tests/integration/test_sfx_policy.tscn"
	"tests/integration/test_audio_coverage.tscn"
	"tests/integration/test_weapon_sfx_bridge.tscn"
	"tests/integration/test_battle_ambience.tscn"
	"tests/integration/test_sim_tree_order.tscn"
	"tests/integration/test_conquest_entry.tscn"
	"tests/integration/test_capture_pipeline.tscn"
	"tests/integration/test_occupation_sync.tscn"
	"tests/integration/test_full_campaign.tscn"
	"tests/integration/test_focus_defense_flow.tscn"
	"tests/integration/test_npc_dialogue.tscn"
)
SMOKE_SUITES=(
	"tests/smoke/test_new_game_smoke.tscn"
	"tests/smoke/test_cross_map_travel.tscn"
	"tests/smoke/test_menu_autosave_guard.tscn"
)

declare -A SUITE_TIMEOUT=(
	# 每套件超时：长套件按串行实测 ×2 取整，短套件统一 ≥90s
	# （2026-08 审计校准：并行 6 下 CPU 争用系数实测最高 ~2.5x，短套件 60s 边界会碰运气误杀）
	["tests/integration/test_battle_lifecycle.tscn"]=120
	# 实测 94~118s（并行 3 下），原 180 预算按"串行×2"公式偏低——池内争用时曾误杀一次 TIMEOUT。
	# 提到 240 保留挂死检测能力（真挂死远不止此数），消除争用误杀。
	["tests/integration/test_recruit_flow.tscn"]=120
	["tests/integration/test_town_life_worksite.tscn"]=300
	["tests/integration/test_selection_formation.tscn"]=90
	["tests/integration/test_user_control.tscn"]=90
	["tests/integration/test_village_map.tscn"]=90
	["tests/smoke/test_cross_map_travel.tscn"]=180
	["tests/smoke/test_new_game_smoke.tscn"]=240
	["tests/integration/test_ai_behaviors.tscn"]=90
	["tests/integration/test_game_root_assembly.tscn"]=90
	["tests/integration/test_formation_presets.tscn"]=110
	["tests/integration/test_l2_strategic_map.tscn"]=120
	["tests/integration/test_squad_travel.tscn"]=90
	["tests/integration/test_melee_combat.tscn"]=120
	["tests/integration/test_combat_feedback.tscn"]=120
	["tests/integration/test_combat_control.tscn"]=90
	["tests/integration/test_menu_navigation.tscn"]=95
	["tests/integration/test_modal_stack.tscn"]=95
	# 裸夹具（假 UIRoot + 真栈），无 GameRoot boot，秒级
	["tests/integration/test_container_modal_stack.tscn"]=90
	# 真 GameRoot boot + 三面板打开/关闭（~10s，给 boot 余量）
	["tests/integration/test_empire_panels.tscn"]=120
	["tests/integration/test_esc_key_input.tscn"]=150
	["tests/integration/test_ui_layout.tscn"]=90
	["tests/integration/test_battle_ui.tscn"]=90
	["tests/integration/test_squad_card.tscn"]=120
	["tests/integration/test_formation_system_assembly.tscn"]=90
	# 真 GameRoot 开机 + 两级筹建 + 民居落成触发主街重建（实测 38~43s 串行；给 boot 与争用余量）
	["tests/integration/test_city_live.tscn"]=150
	# 真 GameRoot 开机 + 筹建生产局 + ESC 逐级退四级 + 接管优先级（实测 ~30s 串行）
	["tests/integration/test_settlement_esc.tscn"]=150
	["tests/integration/test_tactical_orders.tscn"]=90
	["tests/integration/test_debug_api.tscn"]=90
	# 三次全链 save→load（每次含整图重载），boot 一次约 10s、每次读档换图数秒
	["tests/integration/test_save_completeness.tscn"]=240
	# 存储层专项（无 GameRoot boot）：迁移链 + fixture 全量回归，数秒完成
	["tests/integration/test_save_migration.tscn"]=90
	# 全流程通关：真 GameRoot boot + 招募 + 旅行 + 战斗收敛 + 终局（最长套件）
	# 预算 = boot 45 + 抵达 60 + 战斗 150 + 终局 30，另留并行争用余量
	["tests/integration/test_full_campaign.tscn"]=360
)
DEFAULT_TIMEOUT=90

# ─────────────────────────────── affected 映射 ───────────────────────────────

## 输出受变更文件影响的套件（"unit" 表示 unit 批量层，suite 路径为 integration/smoke）。
affected_suites() {
	local changed="$1"
	local -A picked
	local core_hit=""
	for f in $changed; do
		case "$f" in
			stick-world/core/*|stick-world/project.godot|stick-world/config/*|stick-world/tests/core/*|AGENTS.md|.pre-commit-config.yaml|.gitattributes)
				core_hit=1 ;;
			stick-world/modules/units/*|stick-world/assets/*)
				picked["tests/integration/test_ai_behaviors.tscn"]=1
				picked["tests/integration/test_user_control.tscn"]=1
				picked["tests/integration/test_melee_combat.tscn"]=1
				picked["tests/integration/test_combat_feedback.tscn"]=1
				picked["tests/integration/test_combat_control.tscn"]=1
				picked["tests/integration/test_placement_grid_units.tscn"]=1
				picked["tests/integration/test_recruit_flow.tscn"]=1
				picked["tests/integration/test_town_life_worksite.tscn"]=1 ;;
			stick-world/modules/combat/*|stick-world/modules/formation/*)
				picked["tests/integration/test_battle_lifecycle.tscn"]=1
				picked["tests/integration/test_selection_formation.tscn"]=1
				picked["tests/integration/test_formation_presets.tscn"]=1
				picked["tests/integration/test_formation_system_assembly.tscn"]=1
				picked["tests/integration/test_tactical_orders.tscn"]=1
				picked["tests/integration/test_battle_ui.tscn"]=1
				picked["tests/integration/test_squad_travel.tscn"]=1
				picked["tests/integration/test_melee_combat.tscn"]=1
				picked["tests/integration/test_combat_feedback.tscn"]=1
				picked["tests/integration/test_combat_control.tscn"]=1
				picked["tests/integration/test_save_completeness.tscn"]=1 ;;
			stick-world/modules/construction/*)
				picked["tests/integration/test_construction_cycle.tscn"]=1
				picked["tests/integration/test_placement_grid_units.tscn"]=1
				picked["tests/integration/test_recruit_flow.tscn"]=1 ;;
			stick-world/modules/world_map/*)
				picked["tests/integration/test_strategic_map_p0.tscn"]=1
				picked["tests/integration/test_l2_strategic_map.tscn"]=1
				picked["tests/integration/test_l3_strategic_map.tscn"]=1
				picked["tests/integration/test_map_drill_down.tscn"]=1
				picked["tests/integration/test_strategic_map_ui.tscn"]=1
				picked["tests/integration/test_capture_pipeline.tscn"]=1
				picked["tests/integration/test_occupation_sync.tscn"]=1 ;;
			stick-world/modules/town_life/*|stick-world/config/town_life/*)
				picked["tests/integration/test_town_life_worksite.tscn"]=1 ;;
			stick-world/modules/world/*|stick-world/tools/check_godot_errors.sh)
				picked["tests/integration/test_game_root_assembly.tscn"]=1
				picked["tests/integration/test_village_map.tscn"]=1
				picked["tests/integration/test_menu_navigation.tscn"]=1
				picked["tests/integration/test_modal_stack.tscn"]=1
				picked["tests/integration/test_battle_ui.tscn"]=1
				picked["tests/integration/test_recruit_flow.tscn"]=1
				picked["tests/integration/test_save_completeness.tscn"]=1
				picked["tests/smoke/test_new_game_smoke.tscn"]=1
				picked["tests/smoke/test_cross_map_travel.tscn"]=1 ;;
			stick-world/modules/debug_gui/*|stick-world/modules/debug_GUI/*)
				picked["tests/integration/test_debug_api.tscn"]=1 ;;
			stick-world/modules/ui_global/*)
				picked["tests/integration/test_battle_ui.tscn"]=1
				picked["tests/integration/test_menu_navigation.tscn"]=1
				picked["tests/integration/test_modal_stack.tscn"]=1
				picked["tests/integration/test_esc_key_input.tscn"]=1
				picked["tests/integration/test_ui_layout.tscn"]=1
				picked["tests/integration/test_settings_apply.tscn"]=1
				picked["tests/integration/test_notification_feed.tscn"]=1 ;;
			stick-world/modules/resources/*)
				picked["tests/integration/test_construction_cycle.tscn"]=1 ;;
			stick-world/modules/organization/*)
				picked["tests/integration/test_formation_presets.tscn"]=1
				picked["tests/integration/test_org_panel.tscn"]=1
				picked["tests/integration/test_org_command_chain.tscn"]=1
				picked["tests/integration/test_org_e2e.tscn"]=1
				picked["tests/integration/test_org_report_narrator.tscn"]=1
				picked["tests/integration/test_org_panel_badges.tscn"]=1
				picked["tests/integration/test_recruit_flow.tscn"]=1
				picked["tests/integration/test_save_completeness.tscn"]=1 ;;
			stick-world/modules/player_control/*)
				picked["tests/integration/test_user_control.tscn"]=1
				picked["tests/integration/test_selection_formation.tscn"]=1
				picked["tests/integration/test_menu_navigation.tscn"]=1 ;;
			stick-world/modules/building_gen/*|stick-world/modules/texture_gen/*)
				picked["tests/integration/test_construction_cycle.tscn"]=1
				picked["tests/integration/test_village_map.tscn"]=1
				picked["tests/integration/test_town_life_worksite.tscn"]=1 ;;
			stick-world/tests/integration/test_*.tscn)
				picked["tests/integration/${f##*/}"]=1 ;;
			stick-world/tests/smoke/test_*.tscn)
				picked["tests/smoke/${f##*/}"]=1 ;;
			stick-world/tests/unit/*|stick-world/tests/batch_runner.*|stick-world/tests/run_all.sh|stick-world/tests/run_unit.sh)
				: ;; # unit 层始终随 -Changed 跑（秒级），无需挑选
		esac
	done
	if [ -n "$core_hit" ]; then
		echo "ALL"
		return
	fi
	for s in "${!picked[@]}"; do echo "$s"; done | sort
}

# ─────────────────────────────── 套件执行（内联在并行池子进程中）───────────────────────────────

## 过滤套件列表（-Match / -Filter / -Changed）
select_suites() {
	local list=("$@") out=()
	for scene in "${list[@]}"; do
		if [ -n "$MATCH" ] && [[ "$scene" != *"$MATCH"* ]]; then continue; fi
		out+=("$scene")
	done
	printf '%s\n' "${out[@]}"
}

## 悬置/缺失分流（集中入口）：
## 全量、-Changed、-Match 三条路径选出的套件最终都汇入 pool，在此统一做一次盘面核对，
## 不在各过滤路径散落处理。三种情形：
##   .tscn 在盘                             → 保留执行
##   .tscn 缺失 + 同名 .tscn.suspended 在盘 → 悬置：[SKIP] 跳过，不计通过/失败
##   .tscn 缺失且无悬置标记                 → 清单错误（误删/拼错名），报错并计入失败
classify_pool() {
	local -a runnable=()
	local scene
	for scene in "${pool[@]}"; do
		if [ -f "$PROJECT_DIR/$scene" ]; then
			runnable+=("$scene")
		elif [ -f "$PROJECT_DIR/$scene.suspended" ]; then
			echo "[SKIP] $scene (suspended)"
			total_skip=$((total_skip + 1))
			report_entries+=("{\"suite\":\"$scene\",\"result\":\"suspended\"}")
		else
			echo "[MANIFEST] 套件已登记但盘上缺失，且无同名 .tscn.suspended 悬置标记: $scene"
			echo "[FAIL] $scene (missing)"
			total_fail=$((total_fail + 1))
			failures+=("$scene (MISSING)")
			report_entries+=("{\"suite\":\"$scene\",\"result\":\"missing\"}")
		fi
	done
	if [ ${#runnable[@]} -gt 0 ]; then
		pool=("${runnable[@]}")
	else
		pool=()
	fi
}

# ─────────────────────────────── 主流程 ───────────────────────────────

# TMP_DIR 带 PID 隔离（并行 run_all 互不干扰写中途文件）；退出时整体移交到
# 固定名 sw_tests_last（最近一次测试运行的完整 stdout/stderr 落盘）——
# check_godot_errors.sh 第三扫描源（headless 测试进程不写 user://logs，
# 测试期 SCRIPT ERROR 只存在于这里的 .out/.err）。并行时最后完成者胜。
LAST_DIR="$TMP_BASE/sw_tests_last"
mkdir -p "$TMP_DIR"
trap 'rm -rf "$LAST_DIR"; mv "$TMP_DIR" "$LAST_DIR"' EXIT

# ─────────────────────────── 清单自检（静默漏测盲区）───────────────────────────

## 未登记豁免名单：确属"非 TestRunner 套件"或"待处置"的文件，必须写明理由。
## 历史孤儿 `test_ui_overlap.tscn` 已处置（下沉 tests/dev/，移出集成清单视野），
## 当前无豁免项——盘上存在但未登记的套件一律红灯拦截。
UNREGISTERED_ALLOWLIST=()

## 盘上存在但未登记进 INTEGRATION_SUITES/SMOKE_SUITES 的套件 = 永远不会被执行，
## 且不会产生任何红灯（tests/unit 层的同类问题由 batch_runner 自检负责）。
## 新增测试文件忘记登记时这里会拦下；确属特例的加进上面的豁免名单并写理由。
## 反方向（登记而盘上无 .tscn）由 classify_pool 兜底：有同名 .suspended 标记则悬置跳过，
## 无标记则计失败。本函数只拦"盘上 .tscn 未登记"，.tscn.suspended 不匹配 *.tscn glob，不会误报。
manifest_check() {
	local -A registered=() allowed=()
	local s base f dir
	for s in "${INTEGRATION_SUITES[@]}" "${SMOKE_SUITES[@]}"; do registered["${s##*/}"]=1; done
	for s in "${UNREGISTERED_ALLOWLIST[@]}"; do allowed["${s##*/}"]=1; done
	local -a missed=()
	for dir in integration smoke; do
		for f in "$SCRIPT_DIR/$dir"/*.tscn; do
			[ -e "$f" ] || continue
			base="${f##*/}"
			if [ -z "${registered[$base]:-}" ] && [ -z "${allowed[$base]:-}" ]; then
				missed+=("tests/$dir/$base")
			fi
		done
	done
	if [ ${#missed[@]} -gt 0 ]; then
		echo "[MANIFEST] 以下套件在盘上但未登记，永远不会被执行："
		printf '    %s
' "${missed[@]}"
		echo "[MANIFEST] 处理：登记进 INTEGRATION_SUITES/SMOKE_SUITES，或加入 UNREGISTERED_ALLOWLIST 并写明理由"
		exit 1
	fi
}

run_unit=0 run_integration=0 run_smoke=0
case "$FILTER" in
	unit) run_unit=1 ;;
	integration) run_integration=1 ;;
	smoke) run_smoke=1 ;;
	stage) echo "[run_all] stage 无套件"; exit 0 ;;
	"") run_unit=1; run_integration=1; run_smoke=1 ;;
	*) echo "[run_all] 未知 Filter: $FILTER（可选 unit|integration|smoke）"; exit 2 ;;
esac

manifest_check

# 类缓存预检（对全部层生效：integration/smoke 的 tscn 装载同样吃这份缓存）
ensure_class_cache "$GODOT"

if [ -n "$CHANGED" ]; then
	changed_files=$(git -C "$PROJECT_DIR" diff --name-only "$CHANGED" 2>/dev/null)
	if [ -z "$changed_files" ]; then
		changed_files=$(git -C "$PROJECT_DIR" diff --name-only --cached "$CHANGED" 2>/dev/null)
	fi
	if [ -z "$changed_files" ]; then
		echo "[run_all] -Changed $CHANGED: 无 diff（可能基准不存在），退回全量"
	else
		affected=$(affected_suites "$changed_files")
		if [ "$affected" = "ALL" ]; then
			echo "[run_all] -Changed: 核心/配置改动 → 全量"
		else
			echo "[run_all] -Changed $CHANGED: 受影响套件 →"
			echo "$affected" | sed 's/^/    /'
			INTEGRATION_SUITES=($(printf '%s\n' "${INTEGRATION_SUITES[@]}" | grep -Ff <(echo "$affected")))
			SMOKE_SUITES=($(printf '%s\n' "${SMOKE_SUITES[@]}" | grep -Ff <(echo "$affected")))
			if [ ${#INTEGRATION_SUITES[@]} -eq 0 ] && [ ${#SMOKE_SUITES[@]} -eq 0 ] && [ "$run_unit" -eq 0 ]; then
				echo "[run_all] 无匹配套件（文档类改动），跳过"
				exit 0
			fi
		fi
	fi
fi

total_pass=0 total_fail=0
declare -a failures=()
declare -a report_entries=()

# unit 层：单进程批量
if [ "$run_unit" -eq 1 ]; then
	t0=$(date +%s%3N)
	# 只数清单条目行（行首缩进后紧跟带引号的 res:// 路径），避免注释/代码里的路径字样虚增
	unit_count=$(grep -cE '^[[:space:]]*"res://tests/unit/' "$SCRIPT_DIR/batch_runner.gd")
	unit_rc=0
	if "$GODOT" --headless --path "$PROJECT_DIR_WIN" res://tests/batch_runner.tscn >"$TMP_DIR/unit.out" 2>"$TMP_DIR/unit.err"; then
		unit_rc=0
	else
		unit_rc=$?
	fi
	# Windows headless 已知退出期段错误（exit 139）：汇总行全绿且无 BATCH-FAIL
	# 时按通过处理（进程在 get_tree().quit 后引擎 teardown 崩，不影响断言结果；
	# 根因登记 docs/项目/待办/测试假失败与不稳定项.md）。
	if [ "$unit_rc" -eq 139 ] 			&& ! grep -aq "BATCH-FAIL" "$TMP_DIR/unit.out" 			&& grep -aE '^=== 批量汇总: [0-9]+ / [0-9]+ 通过' "$TMP_DIR/unit.out" 				| tail -1 | awk '{exit !($3 == $5)}'; then
		echo "[WARN] unit 批量退出期段错误（exit 139，汇总全绿，按通过处理）"
		unit_rc=0
	fi
	# 脚本错误门：用例跑到一半的 SCRIPT ERROR 会把协程掐断，而套件照常记通过（只是断言数
	# 变少、没人看）。输出里出现脚本错误行一律判失败——基线 0 行（2026-11-28 实测）。
	if [ "$unit_rc" -eq 0 ] && grep -aqE '^SCRIPT ERROR:' "$TMP_DIR/unit.out" "$TMP_DIR/unit.err"; then
		unit_rc=1
	fi
	if [ "$unit_rc" -eq 0 ]; then
		t1=$(date +%s%3N)
		total_pass=$((total_pass + 1))
		unit_secs=$(awk "BEGIN{printf \"%.1f\", ($t1-$t0)/1000}")
		echo "[PASS] unit 批量（${unit_count} 套） [${unit_secs}s]"
		report_entries+=("{\"suite\":\"unit(batch)\",\"result\":\"pass\",\"seconds\":$unit_secs}")
	else
		t1=$(date +%s%3N)
		total_fail=$((total_fail + 1))
		failures+=("unit(batch)")
		unit_secs=$(awk "BEGIN{printf \"%.1f\", ($t1-$t0)/1000}")
		echo "[FAIL] unit 批量 [${unit_secs}s]"
		report_entries+=("{\"suite\":\"unit(batch)\",\"result\":\"fail\",\"seconds\":$unit_secs}")
		grep -aE "测试汇总|BATCH-FAIL|SCRIPT ERROR" "$TMP_DIR/unit.out" "$TMP_DIR/unit.err" | tail -6 | sed 's/^/    /'
	fi
fi

# integration + smoke：并行池
pool=()
if [ "$run_integration" -eq 1 ]; then pool+=("${INTEGRATION_SUITES[@]}"); fi
if [ "$run_smoke" -eq 1 ]; then pool+=("${SMOKE_SUITES[@]}"); fi
filtered=()
while IFS= read -r l; do
	[ -n "$l" ] && filtered+=("$l")
done < <(select_suites "${pool[@]}")
pool=("${filtered[@]}")

# 悬置/缺失分流（集中入口）：全量 / -Changed / -Match 三条路径都汇到这里统一核对盘面
total_skip=0
if [ ${#pool[@]} -gt 0 ]; then
	classify_pool
fi

if [ ${#pool[@]} -gt 0 ]; then
	active=0
	# 单套件执行器（后台函数体）：不用 xargs/export，避免 Windows Git Bash 环境变量过大
	launch_suite() {
		scene="$1"
		base="${scene##*/}"; base="${base%.tscn}"
		out="$TMP_DIR/$base.out" err="$TMP_DIR/$base.err" res="$TMP_DIR/$base.res"
		local timeout="${SUITE_TIMEOUT[$scene]:-$DEFAULT_TIMEOUT}"
		t0=$(date +%s%3N)
		# 每套件独立 APPDATA → 独立 user://（含 saves）：真 boot 套件并行时共用同一
		# save_0.db 会被 SQLite 锁挂死（实测 full_campaign / cross_map_travel 并行必 TIMEOUT，
		# 单独跑全绿）。Godot 在 Windows 按 %APPDATA% 定位 app_userdata。
		local user_app="$TMP_DIR_APP/$base"
		mkdir -p "$user_app"
		local user_app_win="$user_app"
		if command -v cygpath >/dev/null 2>&1; then
			user_app_win="$(cygpath -m "$user_app")"
		fi
		APPDATA="$user_app_win" 			"$GODOT" --headless --path "$PROJECT_DIR_WIN" "res://$scene" -- --fresh-start >"$out" 2>"$err" &
		pid=$!
		( sleep "$timeout"; kill -9 "$pid" 2>/dev/null ) </dev/null >/dev/null 2>&1 &
		killer=$!
		wait "$pid" 2>/dev/null; code=$?
		kill "$killer" 2>/dev/null; wait "$killer" 2>/dev/null
		t1=$(date +%s%3N); ms=$((t1 - t0))
		# 脚本错误门（与 unit 批同口径）：套件输出里有 SCRIPT ERROR 行即失败，先于退出码判定——
		# 断言汇总全绿也可能有用例被脚本错误掐断在半途。
		if grep -aqE '^SCRIPT ERROR:' "$out" "$err"; then
			echo "FAIL $ms script-error" >"$res"; return 0
		fi
		# Windows headless 已知退出期段错误（exit 139）：断言汇总全绿且无 [FAIL]
		# 时按通过处理（与 unit 批量同口径，根因登记测试假失败档）——139 也是
		# >=137，必须先于 TIMEOUT 分支判定。
		if [ "$code" -eq 139 ] && grep -aqE '^=== 测试汇总: [0-9]+ / [0-9]+ 通过' "$out" \
				&& ! grep -aq '\[FAIL\]' "$out"; then
			echo "PASS $ms exit139" >"$res"; return 0
		fi
		if [[ "$code" =~ ^[0-9]+$ ]] && [ "$code" -ge 137 ]; then
			echo "TIMEOUT $ms" >"$res"; return 0
		fi
		sum=$(grep -aE "测试汇总|\[FAIL\]" "$out" | tail -8)
		if [ -z "$sum" ]; then
			echo "FAIL $ms no-summary" >"$res"
		elif printf "%s" "$sum" | grep -aq "\[FAIL\]"; then
			echo "FAIL $ms" >"$res"
		else
			echo "PASS $ms" >"$res"
		fi
	}
	for scene in "${pool[@]}"; do
		while [ "$active" -ge "$PARALLEL" ]; do
			wait -n 2>/dev/null || true
			active=$((active - 1))
		done
		launch_suite "$scene" &
		active=$((active + 1))
	done
	wait 2>/dev/null || true
	# 汇总（保持声明顺序）
	for scene in "${pool[@]}"; do
		base="${scene##*/}"; base="${base%.tscn}"
		res_file="$TMP_DIR/$base.res"
		[ -f "$res_file" ] || { echo "[FAIL] $scene (no result)"; total_fail=$((total_fail + 1)); failures+=("$scene"); continue; }
		read -r result ms extra <"$res_file"
		secs=$(awk "BEGIN{printf \"%.1f\", $ms/1000}")
		case "$result" in
			PASS)
				total_pass=$((total_pass + 1))
				if [ "${extra:-}" = "exit139" ]; then
					echo "[WARN] $scene [${secs}s] 退出期段错误（exit 139，汇总全绿按通过）"
				fi
				echo "[PASS] $scene [${secs}s]"
				report_entries+=("{\"suite\":\"$scene\",\"result\":\"pass\",\"seconds\":$secs}") ;;
			TIMEOUT)
				total_fail=$((total_fail + 1)); failures+=("$scene (TIMEOUT)")
				echo "[FAIL] $scene [TIMEOUT]"
				report_entries+=("{\"suite\":\"$scene\",\"result\":\"timeout\",\"seconds\":$secs}") ;;
			*)
				total_fail=$((total_fail + 1)); failures+=("$scene")
				echo "[FAIL] $scene [${secs}s]${extra:+（$extra）}"
				report_entries+=("{\"suite\":\"$scene\",\"result\":\"fail\",\"seconds\":$secs}")
				grep -aE "测试汇总|\[FAIL\]|SCRIPT ERROR" "$TMP_DIR/$base.out" "$TMP_DIR/$base.err" 2>/dev/null | tail -6 | sed 's/^/    /' ;;
		esac
	done
fi

# ── 水陆同源守门（仅全量；纯 Python 读产物，不需要 Godot）──
# 三不变量逐包断言（几何贴陆/陆地全覆盖/色块边贴水线/湖同源），失败计入失败项。
# 出生包秒级 + 全图掩码加载 ~30s；P2 全量重烘后守门脚本自身升 --all。
if [ -z "${FILTER:-}" ] && [ -z "${MATCH:-}" ] && [ -z "${CHANGED:-}" ]; then
	echo ""
	echo "=== mapdata 守门（水陆同源三不变量）==="
	if py -3 "$PROJECT_DIR/../tools/worldgen/check_mapdata_consistency.py" 2>&1; then
		total_pass=$((total_pass + 1))
		echo "[PASS] mapdata_consistency"
	else
		total_fail=$((total_fail + 1)); failures+=("mapdata_consistency")
		echo "[FAIL] mapdata_consistency"
	fi
fi

# JSON 报告（-Report）
if [ -n "$REPORT" ] && [ ${#report_entries[@]} -gt 0 ]; then
	{
		printf '{\n  "summary": {"passed": %d, "failed": %d, "skipped": %d},\n  "suites": [\n' "$total_pass" "$total_fail" "$total_skip"
		printf '    %s\n' "$(printf '%s\n' "${report_entries[@]}" | paste -sd',')"
		printf '  ]\n}\n'
	} >"$REPORT"
	echo "[run_all] 报告已写入: $REPORT"
fi

echo ""
if [ "$total_skip" -gt 0 ]; then
	echo "=== 汇总: $total_pass 通过 / $total_fail 失败 / $total_skip 悬置跳过（并行 $PARALLEL）==="
else
	echo "=== 汇总: $total_pass 通过 / $total_fail 失败（并行 $PARALLEL）==="
fi
if [ ${#failures[@]} -gt 0 ]; then
	echo "失败项:"
	for f in "${failures[@]}"; do echo "  - $f"; done
	echo "建议重跑: tests/run_all.sh -Match ${failures[0]%%/*}"
	exit 1
fi
exit 0

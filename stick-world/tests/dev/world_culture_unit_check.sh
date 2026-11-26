#!/usr/bin/env bash
# 单元层批量跑 + 完整性对账（tests/dev 工装）：批量运行器对「解析失败的套件」不出结果行、
# 不计失败、汇总仍报全通过（盲区，已上报）——这里补一道对账：结果行数必须等于登记套件数，
# 且日志里不得有任何套件加载 / 解析失败。任一不符即非零退出。
# 用法：bash tests/dev/world_culture_unit_check.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT="$(cd "$HERE/../.." && pwd)"
GODOT="${GODOT:-F:/SteamLibrary/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe}"
LOG="${1:-$PROJECT/temp/world-culture/unit_check.log}"
mkdir -p "$(dirname "$LOG")"
"$GODOT" --headless --path "$PROJECT" res://tests/batch_runner.tscn >"$LOG" 2>&1
REGISTERED=$(grep -c '^\s*"res://tests/unit/test_' "$PROJECT/tests/batch_runner.gd")
RESULTS=$(grep -cE '^\s+\[(OK|FAIL)' "$LOG")
BROKEN=$(grep -E 'Failed to load script|Nonexistent function .new. in base .GDScript' "$LOG" | grep -c 'res://tests/unit/' || true)
grep -E '^\s+\[FAIL' "$LOG" | head -20
echo "UNIT_CHECK registered=$REGISTERED results=$RESULTS broken_suite_loads=$BROKEN"
grep -E '=== 批量汇总' "$LOG" | tail -1
if [ "$REGISTERED" != "$RESULTS" ] || [ "$BROKEN" != "0" ] || grep -qE '^\s+\[FAIL' "$LOG"; then
  echo "UNIT_CHECK FAILED（结果行数与登记数不符 / 有套件加载失败 / 有失败用例）"; exit 1
fi
echo "UNIT_CHECK OK"

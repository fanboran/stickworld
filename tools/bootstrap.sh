#!/usr/bin/env bash
# 跨设备环境自举与校验（Git Bash / Linux / macOS；Windows PowerShell 等价入口见 tools/bootstrap.ps1）。
#
# 用法：
#   bash tools/bootstrap.sh              # 完整自举：探测工具链 → 建 .venv/装依赖 → Godot --headless --import
#   bash tools/bootstrap.sh --check      # 只校验（不改任何文件）：Godot/Python/venv 依赖/类缓存/子模块/静默出图依赖
#   bash tools/bootstrap.sh --dry-run    # 只探测并打印将执行的动作（不建 venv、不装依赖、不 import）
#
# 选项：
#   --check       只校验，不写盘
#   --dry-run     打印计划，不写盘
#   --skip-venv   跳过 Python 虚拟环境创建/依赖安装
#   --skip-import 跳过 Godot --headless --import
#   -h, --help    显示本帮助
#
# 约定（docs/项目/交接/架构升级与M0.md §三）：
#   - Godot 读 GODOT_BIN（兼容 GODOT），未设时探测 PATH 与各平台常见安装位；
#   - Blender 读 BLENDER_BIN（可选，仅产 3D 构件时需要）；
#   - Python 读 PYTHON_BIN 或探测，要求 3.10+ 且带 pip；虚拟环境固定在仓库根 .venv/；
#   - 不写死任何单机盘符；Windows 按本机盘符与 Steam 库配置动态查找。
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
# shellcheck source=dev/env_detect.sh
source "$HERE/dev/env_detect.sh"

MODE="run"
SKIP_VENV=0
SKIP_IMPORT=0
while [ $# -gt 0 ]; do
	case "$1" in
		--check) MODE="check"; shift ;;
		--dry-run) MODE="dry-run"; shift ;;
		--skip-venv) SKIP_VENV=1; shift ;;
		--skip-import) SKIP_IMPORT=1; shift ;;
		-h|--help) sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
		*) echo "[bootstrap] 未知参数：$1（--help 查看用法）" >&2; exit 2 ;;
	esac
done

fails=0
warns=0
pass() { echo "  [PASS] $*"; }
warn() { warns=$((warns + 1)); echo "  [WARN] $*"; }
fail() { fails=$((fails + 1)); echo "  [FAIL] $*"; }
step() { echo; echo "== $* =="; }

echo "[bootstrap] 仓库根: $ROOT"
echo "[bootstrap] 模式: $MODE"

# ─────────────────────────── 1. Godot ───────────────────────────
step "1/6 Godot 4.x"
if [ -n "${GODOT_BIN:-}" ] && [ ! -f "$GODOT_BIN" ]; then
	fail "GODOT_BIN 指向的文件不存在：$GODOT_BIN"
	godot=""
else
	godot="$(sw_find_godot)"
	if [ -z "$godot" ]; then
		fail "未找到 Godot 4.x。请安装后设置 GODOT_BIN（或确认已加入 PATH），再重跑本脚本。"
	else
		gver="$(sw_godot_version "$godot")"
		if sw_godot_is_v4 "$godot"; then
			pass "Godot: $godot（$gver）"
		else
			fail "Godot 版本不是 4.x：$godot（$gver）"
		fi
		[ -z "${GODOT_BIN:-}" ] && echo "  提示：当前 shell 可执行 export GODOT_BIN=\"$godot\""
	fi
fi

# ─────────────────────────── 2. Blender（可选） ───────────────────────────
step "2/6 Blender（可选，仅产 3D 构件时需要）"
if [ -n "${BLENDER_BIN:-}" ] && [ ! -f "$BLENDER_BIN" ]; then
	fail "BLENDER_BIN 指向的文件不存在：$BLENDER_BIN"
	blender=""
else
	blender="$(sw_find_blender)"
	if [ -n "$blender" ]; then
		bver="$("$blender" --version 2>/dev/null | head -1 | sw_trim_cr)"
		pass "Blender: $blender${bver:+（$bver）}"
	else
		warn "未找到 Blender（可选；需要产出 .glb/3D 构件时再设置 BLENDER_BIN）"
	fi
fi

# ─────────────────────────── 3. Python ───────────────────────────
step "3/6 Python 3.10+"
python_bin=""
if [ -n "${PYTHON_BIN:-}" ] && ! sw_python_ok "$PYTHON_BIN"; then
	fail "PYTHON_BIN 不可用（需 >=3.10 且带 pip/venv）：$PYTHON_BIN"
else
	python_bin="$(sw_find_python)"
	if [ -z "$python_bin" ]; then
		fail "未找到可用的 Python 3.10+（需带 pip）；可设置 PYTHON_BIN 指定解释器。"
	else
		pass "Python: $python_bin（$(sw_python_version "$python_bin")）"
	fi
fi

# ─────────────────────────── 4. Python 虚拟环境与依赖 ───────────────────────────
step "4/6 Python 虚拟环境（.venv）"
venv_py="$ROOT/.venv/Scripts/python.exe"
if ! sw_is_windows; then venv_py="$ROOT/.venv/bin/python"; fi
venv_ready=0
if [ -f "$venv_py" ]; then
	pass "虚拟环境已存在：$venv_py"
	venv_ready=1
else
	if [ "$MODE" = "dry-run" ]; then
		echo "  [计划] $python_bin -m venv \"$ROOT/.venv\""
	elif [ "$MODE" = "check" ]; then
		:   # 下方统一报缺失，不写盘
	elif [ "$SKIP_VENV" -eq 1 ]; then
		warn "跳过虚拟环境创建（--skip-venv）"
	else
		if [ -z "$python_bin" ]; then
			fail "无 Python 解释器，无法创建虚拟环境"
		else
			echo "  创建虚拟环境：$python_bin -m venv \"$ROOT/.venv\""
			if "$python_bin" -m venv "$ROOT/.venv"; then
				if [ -f "$venv_py" ]; then
					pass "已创建虚拟环境：$venv_py"
					venv_ready=1
				else
					fail "venv 命令返回成功但未找到解释器：$venv_py"
				fi
			else
				fail "创建虚拟环境失败：$python_bin -m venv \"$ROOT/.venv\""
			fi
		fi
	fi
fi

# 依赖：有正式锁文件则用锁文件；缺失时回落最小依赖（Pillow/numpy）并提示补齐锁文件
req_file="$ROOT/tools/assets_pipeline/requirements.txt"
deps_ok=0
if [ "$venv_ready" -eq 1 ]; then
	if "$venv_py" -c 'import PIL, numpy' >/dev/null 2>&1; then
		deps_ok=1
	fi
	if [ "$MODE" = "check" ]; then
		if [ "$deps_ok" -eq 1 ]; then
			pass "Python 依赖就绪（PIL/numpy）"
		else
			fail "虚拟环境缺依赖（Pillow/numpy）；运行 bash tools/bootstrap.sh 安装"
		fi
	elif [ "$MODE" = "dry-run" ]; then
		if [ "$deps_ok" -eq 1 ]; then
			pass "Python 依赖就绪（PIL/numpy）"
		elif [ -f "$req_file" ]; then
			echo "  [计划] \"$venv_py\" -m pip install -r \"$req_file\""
		else
			echo "  [计划] \"$venv_py\" -m pip install \"Pillow>=10.0\" \"numpy>=2.0\"（tools/assets_pipeline/requirements.txt 缺失，使用最小依赖回退）"
		fi
	elif [ "$SKIP_VENV" -eq 0 ]; then
		if [ -f "$req_file" ]; then
			echo "  安装依赖：$venv_py -m pip install -r \"$req_file\""
			if "$venv_py" -m pip install --disable-pip-version-check -q -r "$req_file"; then
				deps_ok=1
			else
				deps_ok=0
			fi
		else
			warn "未找到 $req_file，改用最小依赖（Pillow>=10.0 / numpy>=2.0）"
			if "$venv_py" -m pip install --disable-pip-version-check -q "Pillow>=10.0" "numpy>=2.0"; then
				deps_ok=1
			else
				deps_ok=0
			fi
		fi
		if [ "$deps_ok" -eq 1 ] && "$venv_py" -c 'import PIL, numpy' >/dev/null 2>&1; then
			pass "Python 依赖就绪（PIL/numpy）"
		else
			fail "Python 依赖安装失败（请检查网络或预置离线轮子后重试）"
		fi
	else
		warn "跳过依赖检查（--skip-venv）"
	fi
	if [ "$deps_ok" -eq 1 ] && [ ! -f "$req_file" ]; then
		warn "缺少规范依赖锁文件 tools/assets_pipeline/requirements.txt（当前使用最小依赖回退）"
	fi
else
	if [ "$MODE" = "check" ]; then
		fail "虚拟环境不存在：$venv_py（先运行 bash tools/bootstrap.sh）"
	else
		[ "$SKIP_VENV" -eq 1 ] && warn "跳过 Python 环境（--skip-venv）" || true
	fi
fi

# ─────────────────────────── 5. Godot 导入 / 类缓存 ───────────────────────────
step "5/6 Godot 工程导入与类缓存"
project_dir="$ROOT/stick-world"
class_cache="$project_dir/.godot/global_script_class_cache.cfg"
if [ ! -f "$project_dir/project.godot" ]; then
	fail "未找到 Godot 工程：$project_dir/project.godot"
elif [ "$MODE" = "dry-run" ]; then
	if [ "$SKIP_IMPORT" -eq 1 ]; then
		echo "  [计划] 跳过 --import（--skip-import）"
	else
		echo "  [计划] \"$godot\" --headless --import --path \"$project_dir\""
	fi
	[ -f "$class_cache" ] && pass "类缓存已存在：$class_cache" || warn "类缓存尚未生成（首次 import 后出现）"
elif [ "$MODE" = "check" ]; then
	if [ -f "$class_cache" ]; then
		pass "类缓存存在：$class_cache"
	else
		fail "类缓存缺失：$class_cache（先运行 bash tools/bootstrap.sh 或 --import）"
	fi
else
	if [ "$SKIP_IMPORT" -eq 1 ]; then
		warn "跳过 Godot --import（--skip-import）"
	elif [ -z "$godot" ]; then
		fail "无可用 Godot，跳过 --import"
	else
		echo "  运行：\"$godot\" --headless --import --path \"$project_dir\""
		import_rc=0
		"$godot" --headless --import --path "$project_dir" >"${TMPDIR:-/tmp}/stick_bootstrap_import_$$.log" 2>&1 || import_rc=$?
		if [ "$import_rc" -eq 0 ] || [ "$import_rc" -eq 139 ]; then
			# 139 = Windows headless 退出期已知段错误，看类缓存是否落盘为准
			if [ -f "$class_cache" ]; then
				pass "Godot --import 完成（exit=$import_rc）"
			else
				fail "Godot --import 结束但类缓存缺失（exit=$import_rc）"
			fi
		else
			fail "Godot --import 失败（exit=$import_rc），日志见 ${TMPDIR:-/tmp}/stick_bootstrap_import_$$.log"
		fi
		rm -f "${TMPDIR:-/tmp}/stick_bootstrap_import_$$.log"
	fi
fi

# ─────────────────────────── 6. 子模块与静默出图依赖 ───────────────────────────
step "6/6 子模块与静默出图依赖"
for sub in stick-world/config/strategic_map stick-world/modules/hd2d/assets/tex/proto25d/composed; do
	if [ -e "$ROOT/$sub/.git" ]; then
		pass "子模块已初始化：$sub"
	else
		warn "子模块未初始化：$sub（git submodule update --init -- $sub）"
	fi
done
if sw_is_windows; then
	if command -v powershell >/dev/null 2>&1 || command -v powershell.exe >/dev/null 2>&1; then
		pass "静默出图宿主：powershell + tools/dev/shot.sh（不可见桌面）"
	else
		fail "未找到 powershell，无法运行 tools/dev/shot.sh 的不可见桌面宿主"
	fi
elif sw_is_macos; then
	warn "macOS 无不可见桌面包装，tools/shot_3d.sh 会直接带窗运行（静音）"
else
	if command -v xvfb-run >/dev/null 2>&1; then
		pass "静默出图宿主：xvfb-run + tools/shot_3d.sh"
	else
		if [ -n "${DISPLAY:-}" ]; then
			warn "未找到 xvfb-run；有 DISPLAY 时 shot_3d.sh 会直接带窗运行"
		else
			fail "未找到 xvfb-run 且无 DISPLAY：Linux 无头出图请安装 xvfb（apt install xvfb）"
		fi
	fi
fi

echo
if [ "$fails" -gt 0 ]; then
	echo "[bootstrap] 结果：FAIL（$fails 项失败，$warns 项警告）"
	exit 1
fi
echo "[bootstrap] 结果：OK（$warns 项警告）"
if [ "$MODE" = "run" ]; then
	echo "常用验证："
	echo "  bash stick-world/tests/run_all.sh -Filter unit"
	echo "  bash tools/shot_3d.sh city_live"
	echo "  bash tools/dev/perf_budget.sh list"
fi

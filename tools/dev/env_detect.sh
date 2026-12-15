#!/usr/bin/env bash
# 跨设备环境探测库（被 tools/bootstrap.sh、tools/shot_3d.sh、tools/dev/perf_budget.sh source）。
#
# 约定（docs/项目/交接/架构升级与M0.md §三）：
#   - Godot 优先读环境变量 GODOT_BIN（兼容旧变量 GODOT），再查 PATH，再按平台查常见安装位；
#   - Blender 优先读 BLENDER_BIN，再查 PATH 与常见安装位；
#   - Python 优先 PYTHON_BIN，再查 PATH / Windows py -3，要求 3.10+ 且带 pip；
#   - 全脚本不写死单机盘符：Windows 按本机实际盘符 + Steam 库配置（libraryfolders.vdf）动态查找。
#
# 只提供函数与少量只读查询，不修改任何文件。

sw_repo_root() {
	local here
	here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
	(cd "$here/../.." && pwd)
}

sw_is_windows() {
	case "$(uname -s 2>/dev/null)" in
		MINGW*|MSYS*|CYGWIN*|Windows_NT*) return 0 ;;
		*) return 1 ;;
	esac
}

sw_is_macos() {
	[ "$(uname -s 2>/dev/null)" = "Darwin" ]
}

sw_trim_cr() {
	tr -d '\r'
}

## 把 Windows 风格路径（F:/x 或 F:\x）转成当前 shell 可用路径
sw_to_unix_path() {
	local p="$1"
	if command -v cygpath >/dev/null 2>&1; then
		cygpath -u "$p" 2>/dev/null || printf '%s' "$p"
	else
		printf '%s' "$p"
	fi
}

## 在目录下找匹配文件（深度限制，静默）
sw_find_file_glob() {
	local dir="$1"; shift
	[ -d "$dir" ] || return 0
	find "$dir" -maxdepth "${SW_FIND_DEPTH:-3}" -type f \( "$@" \) 2>/dev/null | head -1
}

## Windows 固定盘符列表（按本机实际挂载动态生成，不硬编码单机盘符）
sw_windows_drives() {
	local letter
	for letter in c d e f g h i j k l m n o p q r s t u v w x y z; do
		[ -d "/$letter" ] && printf '%s\n' "/$letter"
	done
}

## Steam 库根目录（解析 registry SteamPath 与各盘常见 Steam 安装位下的 libraryfolders.vdf）
sw_steam_library_roots() {
	sw_is_windows || return 0
	local seen="" steam_paths="" vdf lib
	steam_paths="$steam_paths
$HOME/.local/share/Steam"
	# 注册表 SteamPath（找不到就跳过，不视为错误）
	if command -v reg >/dev/null 2>&1; then
		local sp
		sp="$(reg query 'HKCU\Software\Valve\Steam' //v SteamPath 2>/dev/null | sw_trim_cr | sed -n 's/.*SteamPath[[:space:]]*REG_SZ[[:space:]]*//p')"
		[ -n "$sp" ] && steam_paths="$steam_paths
$(sw_to_unix_path "$sp")"
	fi
	local d
	while IFS= read -r d; do
		[ -n "$d" ] || continue
		steam_paths="$steam_paths
$d/Steam
$d/SteamLibrary
$d/steam
$d/windows_steam"
	done < <(sw_windows_drives)
	# 输出所有库根（含 libraryfolders.vdf 里登记的路径）
	local out=""
	while IFS= read -r sp; do
		[ -n "$sp" ] && [ -d "$sp" ] || continue
		for vdf in "$sp/steamapps/libraryfolders.vdf" "$sp/libraryfolders.vdf"; do
			[ -f "$vdf" ] || continue
			while IFS= read -r lib; do
				[ -n "$lib" ] || continue
				lib="$(sw_to_unix_path "$lib")"
				case "$seen" in
					*"|$lib|"*) ;;
					*) seen="$seen|$lib|"; out="$out$lib
" ;;
				esac
			done < <(sed -n 's/.*"path"[[:space:]]*"\([^"]*\)".*/\1/p' "$vdf")
		done
		case "$seen" in
			*"|$sp|"*) ;;
			*) seen="$seen|$sp|"; out="$out$sp
" ;;
		esac
	done <<< "$steam_paths"
	printf '%s' "$out" | sed '/^$/d' | sort -u
}

## Godot 可执行文件探测；输出路径，未找到输出空。
sw_find_godot() {
	if [ -n "${GODOT_BIN:-}" ]; then
		[ -f "$GODOT_BIN" ] && printf '%s\n' "$GODOT_BIN"
		return 0
	fi
	if [ -n "${GODOT:-}" ]; then
		[ -f "$GODOT" ] && printf '%s\n' "$GODOT"
		return 0
	fi
	# PATH
	local cand
	for cand in godot4 godot godot4.exe godot.exe; do
		if command -v "$cand" >/dev/null 2>&1; then
			command -v "$cand"
			return 0
		fi
	done
	local found=""
	if sw_is_windows; then
		local pf pf86 local_app
		pf="${PROGRAMFILES:-}"
		pf86="$(printenv 'ProgramFiles(x86)' 2>/dev/null || true)"
		local_app="${LOCALAPPDATA:-}"
		local dir
		for dir in \
			"$pf/Godot" "$pf/Godot Engine" "$pf86/Godot" "$pf86/Godot Engine" \
			"$local_app/Programs/Godot" "$local_app/Microsoft/WinGet/Links" \
			"$HOME/scoop/shims" "$HOME/Applications"; do
			[ -d "$dir" ] || continue
			found="$(sw_find_file_glob "$dir" -iname 'godot*.exe')"
			[ -n "$found" ] && { printf '%s\n' "$found"; return 0; }
		done
		# Steam 库（常见目录 + libraryfolders.vdf）
		local lib
		while IFS= read -r lib; do
			[ -n "$lib" ] || continue
			for dir in \
				"$lib/steamapps/common/Godot Engine" \
				"$lib/steamapps/common/Godot" \
				"$lib/SteamLibrary/steamapps/common/Godot Engine"; do
				found="$(sw_find_file_glob "$dir" -iname 'godot*.exe')"
				[ -n "$found" ] && { printf '%s\n' "$found"; return 0; }
			done
		done < <(sw_steam_library_roots)
		# 兜底：逐盘查常见 Godot / SteamLibrary 位
		local drive
		while IFS= read -r drive; do
			[ -n "$drive" ] || continue
			for dir in \
				"$drive/SteamLibrary/steamapps/common/Godot Engine" \
				"$drive/Steam/steamapps/common/Godot Engine" \
				"$drive/Program Files/Godot" "$drive/Godot"; do
				found="$(sw_find_file_glob "$dir" -iname 'godot*.exe')"
				[ -n "$found" ] && { printf '%s\n' "$found"; return 0; }
			done
		done < <(sw_windows_drives)
	elif sw_is_macos; then
		local dir
		for dir in /Applications "$HOME/Applications"; do
			[ -d "$dir" ] || continue
			found="$(find "$dir" -maxdepth 4 -type f -path '*Godot*.app/Contents/MacOS/Godot' 2>/dev/null | sort | tail -1)"
			[ -n "$found" ] && { printf '%s\n' "$found"; return 0; }
		done
	else
		local dir
		for dir in /opt /usr/local/bin /usr/bin "$HOME/.local/bin" "$HOME/Applications" /var/lib/flatpak/exports/bin "$HOME/.local/share/flatpak/exports/bin"; do
			[ -d "$dir" ] || continue
			found="$(find "$dir" -maxdepth 2 -type f \( -iname 'godot4*' -o -iname 'godot' -o -iname 'org.godotengine.godot' -o -iname 'Godot_v4*' \) 2>/dev/null | head -1)"
			[ -n "$found" ] && { printf '%s\n' "$found"; return 0; }
		done
	fi
	return 0
}

## Blender 可执行文件探测（可选依赖）；输出路径，未找到输出空。
sw_find_blender() {
	if [ -n "${BLENDER_BIN:-}" ]; then
		[ -f "$BLENDER_BIN" ] && printf '%s\n' "$BLENDER_BIN"
		return 0
	fi
	local cand
	if command -v blender >/dev/null 2>&1; then
		command -v blender
		return 0
	fi
	local found=""
	if sw_is_windows; then
		local pf pf86
		pf="${PROGRAMFILES:-}"
		pf86="$(printenv 'ProgramFiles(x86)' 2>/dev/null || true)"
		local dir
		for dir in "$pf/Blender Foundation" "$pf86/Blender Foundation" "$HOME/Applications"; do
			[ -d "$dir" ] || continue
			found="$(sw_find_file_glob "$dir" -iname 'blender.exe')"
			[ -n "$found" ] && { printf '%s\n' "$found"; return 0; }
		done
		local lib
		while IFS= read -r lib; do
			[ -n "$lib" ] || continue
			for dir in "$lib/steamapps/common/Blender" "$lib/SteamLibrary/steamapps/common/Blender"; do
				found="$(sw_find_file_glob "$dir" -iname 'blender.exe')"
				[ -n "$found" ] && { printf '%s\n' "$found"; return 0; }
			done
		done < <(sw_steam_library_roots)
		local drive
		while IFS= read -r drive; do
			[ -n "$drive" ] || continue
			for dir in "$drive/SteamLibrary/steamapps/common/Blender" "$drive/Program Files/Blender Foundation"; do
				found="$(sw_find_file_glob "$dir" -iname 'blender.exe')"
				[ -n "$found" ] && { printf '%s\n' "$found"; return 0; }
			done
		done < <(sw_windows_drives)
	elif sw_is_macos; then
		[ -x "/Applications/Blender.app/Contents/MacOS/Blender" ] && { printf '%s\n' "/Applications/Blender.app/Contents/MacOS/Blender"; return 0; }
		[ -x "$HOME/Applications/Blender.app/Contents/MacOS/Blender" ] && { printf '%s\n' "$HOME/Applications/Blender.app/Contents/MacOS/Blender"; return 0; }
	else
		local dir
		for dir in /usr/bin /usr/local/bin /opt "$HOME/.local/bin" /snap/bin /var/lib/flatpak/exports/bin; do
			[ -d "$dir" ] || continue
			found="$(find "$dir" -maxdepth 3 -type f -iname 'blender' 2>/dev/null | head -1)"
			[ -n "$found" ] && { printf '%s\n' "$found"; return 0; }
		done
	fi
	return 0
}

## 判断 Python 候选是否满足：3.10+ 且带 pip（建 venv/装依赖必须有 pip）
sw_python_ok() {
	local p="$1"
	[ -n "$p" ] && [ -f "$p" ] || return 1
	"$p" -c 'import sys, venv, pip; sys.exit(0 if sys.version_info >= (3, 10) else 1)' >/dev/null 2>&1 || return 1
	return 0
}

## Python 解释器探测；优先选带 pip 的候选（避开系统里无 pip 的发行版解释器）
sw_find_python() {
	if [ -n "${PYTHON_BIN:-}" ]; then
		if sw_python_ok "$PYTHON_BIN"; then
			printf '%s\n' "$PYTHON_BIN"
			return 0
		fi
		return 0
	fi
	local cand p
	for cand in python3 python; do
		p="$(command -v "$cand" 2>/dev/null || true)"
		if sw_python_ok "$p"; then
			printf '%s\n' "$p"
			return 0
		fi
	done
	if command -v py >/dev/null 2>&1; then
		p="$(py -3 -c 'import sys; print(sys.executable)' 2>/dev/null | sw_trim_cr)"
		if command -v cygpath >/dev/null 2>&1 && [ -n "$p" ]; then
			p="$(cygpath -u "$p" 2>/dev/null || printf '%s' "$p")"
		fi
		if sw_python_ok "$p"; then
			printf '%s\n' "$p"
			return 0
		fi
	fi
	return 0
}

sw_python_version() {
	"$1" -c 'import sys; print(".".join(str(x) for x in sys.version_info[:3]))' 2>/dev/null | sw_trim_cr
}

sw_godot_version() {
	"$1" --version 2>/dev/null | head -1 | sw_trim_cr
}

sw_godot_is_v4() {
	case "$(sw_godot_version "$1")" in
		4.*) return 0 ;;
		*) return 1 ;;
	esac
}

## 虚拟环境解释器路径（不存在时输出该应处路径，由调用方判断是否存在）
sw_venv_python() {
	local root="$1"
	if [ -f "$root/.venv/Scripts/python.exe" ]; then
		printf '%s\n' "$root/.venv/Scripts/python.exe"
	elif [ -f "$root/.venv/bin/python" ]; then
		printf '%s\n' "$root/.venv/bin/python"
	elif sw_is_windows; then
		printf '%s\n' "$root/.venv/Scripts/python.exe"
	else
		printf '%s\n' "$root/.venv/bin/python"
	fi
}

## 项目根下记录一次解析出的工具路径（供当前 shell 后续命令复用；不写文件）
sw_print_env_hints() {
	local godot="$1" blender="$2"
	echo "  export GODOT_BIN=\"$godot\""
	if [ -n "$blender" ]; then
		echo "  export BLENDER_BIN=\"$blender\""
	fi
}

#!/usr/bin/env python3
"""生产代码文件行数棘轮：单文件物理行数只减不增。

用法: python tools/file_size_ratchet.py [--regen]

扫描域（生产口径，天然不含 tests/tools/addons）：
  · stick-world/core/**/*.gd + stick-world/modules/**/*.gd   正片 GDScript
  · stick-minigame/src/**/*.ts                                放置小游戏 TypeScript
退出码即红线：

  R1 新文件硬顶：物理行数 ≥400 且不在对应基线 → exit 1
     （拆子域助手，或入册基线并带理由）
  R2 在册只减不增：物理行数 > 基线登记值 → exit 1
     （拆子域助手，注释随码迁移；基线不许上调）

观察段（打印不 fail）：
  I1 超线文件 物理行/净代码行 并排——净代码行 = 去空行+注释后的行数，
     防「删注释凑行数」可见化（删注释物理行不降，净行会露馅）。
  I2 最长函数 Top10——按缩进回退估算函数体（缩进 ≤ 函数定义行即结束），
     只报代码行 >120 的，纯观察不设硬线。TS 侧另认 const 箭头函数与类方法。
  I3 基线收缩提示：文件现值低于登记值时列出「可收缩至 X」（已 <400 可除名），
     对齐 audit_deps 的债务收缩提示；已删除文件提示除名。

基线维护：`--regen` 打印当前全量字典（≥400 行文件 → 行数，按路径排序），
可直接粘贴替换脚本头部 SIZE_BASELINE / TS_SIZE_BASELINE。棘轮语义与
audit_deps.py 的 KNOWN_CYCLES 等基线一致：登记当前在册债务，只降不升，
修复后回填收缩。

阈值依据：
  400 = 实测中位数 158（2026-10-23 全量 401 个生产 .gd）的 2.5 倍，与行数
  审计现役口径一致；低于它的文件不加管束，避免正常小改动被误报。
  不设全仓总行数基线：总行数随功能增长自然上涨，「加功能」不是症状，
  棘轮只该盯「单文件失控增长」这一个症状（拆分滞后）。
  不设函数长度硬线：缩进回退估算有误差（连续缩进块/嵌套结构），做红线会
  制造假阳性；先经 I2 观察段曝光，确有规律性垃圾再考虑升格。
"""
import os, re, sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(SCRIPT_DIR, "..", "stick-world")
SCAN_DIRS = ("core", "modules")   # 生产口径：只扫 core/ + modules/
MINIGAME_ROOT = os.path.join(SCRIPT_DIR, "..", "stick-minigame")
MINIGAME_SCAN_DIRS = ("src",)     # 放置小游戏生产口径：只扫 src/（tests/scripts 不扫）
SIZE_LIMIT = 400                  # 新文件硬顶（依据见头注释）
FUNC_OBS_LIMIT = 120              # 函数长度观察线（只曝光不 fail）

# ── 棘轮基线（在册超线债务，只降不升；拆分后回填收缩，不许上调）─────────────
# 路径相对 stick-world/（正斜杠）→ 当前物理行数。2026-10-23 首次采集。
SIZE_BASELINE = {
    # 注：formation_system / hd2d_world / organization_manager 三条按 HEAD 已提交值
    # 登记（工作树有其进行中的未提交拆分，现值更低——提交后跑 --regen 回填收缩）。
    "core/autoload/save_manager.gd": 573,
    "core/autoload/world_state.gd": 455,
    # 入册理由：战争账本本体（W7 开战判定 + W8 离屏拉锯 + FOCUS 真实守城
    # 状态机与广播收口）。纯算法已拆 world_war_ledger_combat（战力/损耗）与
    # world_war_ledger_focus（FOCUS 判定/投影/收场规则）两子域；本体只剩状态表
    # 读写与 EventBus/休战/灭国次序——这些次序必须在一处收口，再拆会变成跨文件
    # 隐形契约。后续增行须先拆战争生命周期（capture/end/elimination）子域。
    "core/entities/world_war_ledger.gd": 486,
    "core/services/audio_manager.gd": 893,
    "core/services/music_director.gd": 947,
    "modules/building_gen/buildings/building_exterior.gd": 783,
    "modules/building_gen/buildings/interior_props.gd": 724,
    "modules/building_gen/scripts/building.gd": 485,
    "modules/combat/scripts/battle/battle_instance.gd": 634,
    "modules/combat/scripts/battle/battle_sim.gd": 411,
    "modules/combat/scripts/battle/team_ai.gd": 633,
    "modules/combat/scripts/battle/utility_scorer.gd": 540,
    "modules/combat/scripts/command/selection_system.gd": 439,
    "modules/construction/scripts/construction_manager.gd": 832,
    "modules/construction/scripts/construction_project.gd": 466,
    "modules/construction/ui/build_menu.gd": 560,
    "modules/debug_gui/scripts/ai_viz_snapshot.gd": 464,
    "modules/debug_gui/scripts/ai_viz_window.gd": 467,
    "modules/debug_gui/scripts/debug_drawers.gd": 578,
    "modules/debug_gui/scripts/debug_tools_panel.gd": 442,
    "modules/formation/scripts/battle_line.gd": 403,
    "modules/formation/scripts/formation_system.gd": 1200,
    "modules/formation/scripts/squad_phase_plan.gd": 506,
    "modules/formation/ui/formation_panel.gd": 424,
    "modules/formation/ui/squad_card.gd": 633,
    "modules/fx/scripts/crystal_sparkles.gd": 519,
    "modules/hd2d/scripts/char_rig_3d.gd": 762,
    "modules/hd2d/scripts/hd2d_world.gd": 911,
    # 入册理由：后景排布域本体（布局/手摆三排落位、地标槽、补缝、墙前留白夹紧）——
    # 选卡/落位/补缝口径必须在一处收口；墙前留白判据与整卡宽度夹紧同批入册。
    # 后续增行须先拆"选池适配"或"落位记账"子域，不许继续往本文件堆。
    "modules/hd2d/scripts/placer/hd2d_backdrop_layout.gd": 445,
    "modules/hd2d/scripts/hd2d_world.gd": 911,
    "modules/organization/api.gd": 419,
    "modules/organization/scripts/organization_manager.gd": 734,
    "modules/organization/ui/command_chain_board.gd": 676,
    "modules/organization/ui/command_chain_view.gd": 559,
    "modules/organization/ui/org_panel.gd": 552,
    "modules/organization/ui/strategic_overview_panel.gd": 789,
    "modules/stick_rig/scripts/crowd_renderer.gd": 579,
    "modules/stick_rig/scripts/crowd_renderer_buckets.gd": 460,
    "modules/stick_rig/scripts/stickman_anims.gd": 566,
    "modules/stick_rig/scripts/stickman_batch_rig.gd": 667,
    "modules/stick_rig/scripts/stickman_rig.gd": 946,
    "modules/stick_rig/scripts/stickman_skeleton.gd": 430,
    "modules/tactics/scripts/capture/squad_intent_planner.gd": 576,
    "modules/texture_gen/scripts/debug/capture_in_game.gd": 426,
    "modules/ui_global/scripts/menus/main_menu.gd": 519,
    "modules/ui_global/scripts/menus/soundtrack_player.gd": 532,
    "modules/ui_global/scripts/panels/settings_menu_panel.gd": 511,
    "modules/ui_global/scripts/sketch/sketch_cloud.gd": 453,
    "modules/units/scripts/ai/ai_controller.gd": 791,
    "modules/units/scripts/ai/behavior_attack.gd": 837,
    "modules/units/scripts/ai/behavior_move.gd": 490,
    "modules/units/scripts/entity/interaction_controller.gd": 420,
    "modules/units/scripts/entity/visual_controller.gd": 503,
    "modules/units/scripts/entity/weapon_mount.gd": 926,
    "modules/units/scripts/stickman_entity.gd": 1323,
    "modules/world/scripts/camera/camera_rig.gd": 673,
    "modules/world/scripts/game_root.gd": 786,
    # 入册理由：档位选池数据表属主（TIERS/ZONE_POOLS/FLOAT_DEFS/TALL2_*/GAP_*，
    # 8 档 × 6 分区名单 + 壳体卡一换一替换位）——表为主体、逻辑薄，拆走表会让
    # 选池真相源离开排布编排文件，增行须以「新档位/新分区条目」为单位显式进来
    "modules/world/scripts/map/hd2d_map_base.gd": 951,
    "modules/world/scripts/setup/save_handler.gd": 515,
    "modules/world/scripts/setup/system_setup.gd": 474,
    # 入册理由：装配助手域合并承重（战斗/资源/组织/编队/战术/指挥/征伏/上报九域 +
    # 指挥传输辅助），长期贴 400 线运行——入册冻结现值，后续增行须显式拆子域
    "modules/world/scripts/setup/system_setup_core_systems.gd": 397,
    "modules/world/scripts/setup/system_setup_strategic_map.gd": 402,
    "modules/world_map/api.gd": 626,
    "modules/world_map/data/l2_world_data.gd": 399,
    "modules/world_map/scripts/l2_map_renderer.gd": 396,
    "modules/world_map/scripts/l3_map_renderer.gd": 761,
    # 入册理由：三视图控制器之一的编排壳（M 键开关/下钻 L2/缩放与粒度指示器/
    # 覆染层与战争标记同步/模态栈接线）——全是薄编排，无独立可命名子域；
    # 交互/开图/关图共享同一份可见性与层状态，再拆会变成跨文件隐形契约。
    # 后续增行须先拆"下钻/返回"或"指示器编排"子域，不许继续往本文件堆。
    "modules/world_map/scripts/l3_map_controller.gd": 409,
    "modules/world_map/scripts/map_label_layer.gd": 471,
    "modules/world_map/scripts/map_renderer.gd": 764,
    "modules/world_map/scripts/map_renderer_geo.gd": 433,
    "modules/world_map/scripts/strategic_map_controller.gd": 738,
    # 入册理由：完整版聚落经济内核首版——sim.js（1500 行活体草案）逐条回铸，
    # 组织/生产/施工/物流/人口按域分文件后仍略超 400（跨域共享状态与调用链
    # 使边界不可再切）；本批冻结现值，下一轮内容扩容前按域再拆。
    "modules/economy/scripts/settlement_sim.gd": 404,
    "modules/economy/scripts/sim/sim_orgs.gd": 463,
}

# 放置小游戏 TS 基线：路径相对仓库根（stick-minigame/…）。新工程自零起，入册须带理由。
TS_SIZE_BASELINE = {
    # 引导阶段表：十余个阶段按序求值，判据、文案、进度挤在一张表里，拆开会让阶段顺序散到多处。
    "stick-minigame/src/core/guide/advisor.ts": 412,
}


def strip_comments(code: str, keep_strings: bool = False) -> str:
    """去掉 # 行注释。keep_strings=False 时字符串内容一并剔除，
    keep_strings=True 时保留字符串（算净代码行/函数体行数用——字符串字面量
    也是代码）。跨行三引号全程跟踪。与 audit_deps.py 同源。"""
    out, in_str, i, n = [], None, 0, len(code)
    while i < n:
        c = code[i]
        if in_str:
            triple = in_str.startswith('"""') or in_str.startswith("'''")
            if triple:
                if code[i:i + 3] == in_str:
                    in_str = None
                    if keep_strings:
                        out.append(code[i:i + 3])
                    i += 3
                    continue
                if keep_strings:
                    out.append(c)
                i += 1
                continue
            if c == "\\":
                if keep_strings:
                    out.append(code[i:i + 2])
                i += 2
                continue
            if c == in_str:
                in_str = None
            if keep_strings:
                out.append(c)
            i += 1
            continue
        if code[i:i + 3] in ('"""', "'''"):
            in_str = code[i:i + 3]
            if keep_strings:
                out.append(code[i:i + 3])
            i += 3
            continue
        if c in ('"', "'"):
            in_str = c
            if keep_strings:
                out.append(c)
            i += 1
            continue
        if c == "#":
            while i < n and code[i] != "\n":
                i += 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


def strip_comments_ts(code: str, keep_strings: bool = False) -> str:
    """去掉 TS 的 // 行注释与 /* */ 块注释；字符串与模板字符串全程跟踪
    （模板字符串可跨行）。正则字面量里的引号不识别——只用于净行估算，够用。"""
    out, i, n = [], 0, len(code)
    quote = None
    while i < n:
        c = code[i]
        if quote:
            if c == "\\":
                if keep_strings:
                    out.append(code[i:i + 2])
                i += 2
                continue
            if c == quote:
                quote = None
            if keep_strings:
                out.append(c)
            i += 1
            continue
        if c in ('"', "'", "`"):
            quote = c
            if keep_strings:
                out.append(c)
            i += 1
            continue
        if code.startswith("//", i):
            while i < n and code[i] != "\n":
                i += 1
            continue
        if code.startswith("/*", i):
            j = code.find("*/", i + 2)
            i = n if j < 0 else j + 2
            continue
        out.append(c)
        i += 1
    return "".join(out)


def read(path: str) -> str:
    try:
        return open(path, encoding="utf-8", errors="replace").read()
    except Exception:
        return ""


def indent_of(line: str) -> int:
    """缩进宽度（tab 按 4 算），用于函数体缩进回退判定。"""
    expanded = line.expandtabs(4)
    return len(expanded) - len(expanded.lstrip())


def scan_domain(root: str, dirs, ext: str, prefix: str = ""):
    """收集一个扫描域内全部同扩展名文件 → [(rel_path, 绝对路径)]，rel 正斜杠有序稳定。"""
    files = []
    for sub in dirs:
        base = os.path.join(root, sub)
        if not os.path.isdir(base):
            continue
        for dirpath, dirnames, files_ in os.walk(base):
            dirnames[:] = [d for d in dirnames if d not in (".godot", "node_modules")]
            for f in files_:
                if not f.endswith(ext):
                    continue
                p = os.path.join(dirpath, f)
                rel = prefix + os.path.relpath(p, root).replace("\\", "/")
                files.append((rel, p))
    files.sort()
    return files


def scan_files():
    """正片 GDScript 扫描域（保留原名，兼容既有调用口径）。"""
    return scan_domain(ROOT, SCAN_DIRS, ".gd")


def _bodies(lines, funcs, rel):
    """缩进回退估算函数体：从定义行起，到首个缩进 ≤ 定义行缩进的非空行（不含）止，
    计非空行数。funcs = [(name, 行下标, 缩进)]。返回 [(代码行数, '路径:行号 name()')]。"""
    out = []
    for name, start, ind in funcs:
        end = len(lines)
        for j in range(start + 1, len(lines)):
            if lines[j].strip() and indent_of(lines[j]) <= ind:
                end = j
                break
        body = sum(1 for l in lines[start:end] if l.strip())
        out.append((body, f"{rel}:{start + 1} {name}()"))
    return out


def longest_functions(rel: str, raw: str):
    """GDScript：func 定义行为函数起点。"""
    lines = strip_comments(raw, keep_strings=True).split("\n")
    funcs = []
    for i, l in enumerate(lines):
        m = re.match(r"^(\s*)(?:static\s+)?func\s+(\w+)\s*\(", l)
        if m:
            funcs.append((m.group(2), i, indent_of(l)))
    return _bodies(lines, funcs, rel)


# TS 三种函数形态：function 声明 / const 箭头函数 / 类方法与对象方法简写
TS_FUNC_RE = re.compile(r"^(\s*)(?:export\s+)?(?:default\s+)?(?:async\s+)?function\s+(\w+)\s*\(")
TS_ARROW_RE = re.compile(
    r"^(\s*)(?:export\s+)?(?:const|let|var)\s+(\w+)\s*(?::[^=]+)?=\s*(?:async\s*)?"
    r"(?:\([^)]*\)|[A-Za-z_$][\w$]*)\s*(?::\s*[^=;]+)?=>")
TS_METHOD_RE = re.compile(
    r"^(\s*)((?:(?:public|private|protected|static|readonly|async|get|set)\s+)*)"
    r"([A-Za-z_$][\w$]*)\s*\([^)]*\)\s*(?::\s*[^={;]+)?\{")
TS_NOT_FUNC = {"if", "for", "while", "switch", "catch", "return", "else", "do", "try",
               "with", "function", "await", "new", "typeof", "yield"}


def longest_functions_ts(rel: str, raw: str):
    lines = strip_comments_ts(raw, keep_strings=True).split("\n")
    funcs = []
    seen = set()
    for i, l in enumerate(lines):
        m = TS_FUNC_RE.match(l) or TS_ARROW_RE.match(l)
        if m:
            name, ind = m.group(2), indent_of(l)
        else:
            m = TS_METHOD_RE.match(l)
            if not m or m.group(3) in TS_NOT_FUNC:
                continue
            name, ind = m.group(3), indent_of(l)
        key = (i, name)
        if key in seen:
            continue
        seen.add(key)
        funcs.append((name, i, ind))
    return _bodies(lines, funcs, rel)


def collect(files, stripper, funcer):
    """采集一个扫描域：物理行 / 净代码行 / 最长函数（缩进回退估算）。"""
    physical, net_code, long_funcs = {}, {}, []
    for rel, p in files:
        raw = read(p)
        physical[rel] = len(raw.splitlines())
        stripped = stripper(raw, keep_strings=True)
        net_code[rel] = sum(1 for l in stripped.split("\n") if l.strip())
        long_funcs.extend(funcer(rel, raw))
    return physical, net_code, long_funcs


GD_FILES = scan_files()
TS_FILES = scan_domain(MINIGAME_ROOT, MINIGAME_SCAN_DIRS, ".ts", "stick-minigame/")

# (名称, 文件表, 注释剥离器, 函数估算器, 基线字典)
DOMAINS = [
    ("GDScript", GD_FILES, strip_comments, longest_functions, SIZE_BASELINE),
    ("TypeScript", TS_FILES, strip_comments_ts, longest_functions_ts, TS_SIZE_BASELINE),
]

# ── --regen：打印当前全量基线字典（可直接粘贴替换脚本头部）────────────────────
if "--regen" in sys.argv[1:]:
    for title, files, _, _, _ in DOMAINS:
        rows = []
        for rel, p in files:
            n = len(read(p).splitlines())
            if n >= SIZE_LIMIT:
                rows.append(f'    "{rel}": {n},')
        print(f"{'TS_' if title == 'TypeScript' else ''}SIZE_BASELINE = {{")
        print("\n".join(rows))
        print("}")
        print(f"// {title} 共 {len(rows)} 条（≥{SIZE_LIMIT} 行），按路径排序", file=sys.stderr)
    sys.exit(0)

# ── 1. 采集 ────────────────────────────────────────────────────────────────
STATS = [(title, *collect(files, stripper, funcer), baseline)
         for title, files, stripper, funcer, baseline in DOMAINS]

# ── 2. I1 超线文件并排展示（物理行 / 净代码行）─────────────────────────────
print(f"=== 超线文件（≥{SIZE_LIMIT} 行，物理行/净代码行）===")
overs = []
for title, physical, net_code, _, _ in STATS:
    over = sorted((rel for rel in physical if physical[rel] >= SIZE_LIMIT),
                  key=lambda r: -physical[r])
    overs.append(over)
    print(f"  [{title}]")
    if not over:
        print("    无")
    for rel in over:
        print(f"    {physical[rel]:5d} / {net_code[rel]:5d}  {rel}")
print(f"共 {sum(len(o) for o in overs)} 个")

# ── 3. I2 最长函数 Top10（纯观察）───────────────────────────────────────────
print(f"\n=== 最长函数 Top10（缩进回退估算，代码行 >{FUNC_OBS_LIMIT}，仅观察）===")
for title, _, _, long_funcs, _ in STATS:
    obs = [x for x in long_funcs if x[0] > FUNC_OBS_LIMIT]
    obs.sort(key=lambda x: -x[0])
    print(f"  [{title}]")
    if not obs:
        print("    无")
    for n, loc in obs[:10]:
        print(f"    {n:4d} 行  {loc}")

# ── 4. 棘轮红线：R1 新文件硬顶 / R2 在册只减不增 ───────────────────────────
failures = []
for (title, physical, _, _, baseline), over in zip(STATS, overs):
    for rel in over:
        if rel not in baseline:
            failures.append(
                f"[{title}] 新文件 {rel} 达 {physical[rel]} 行（≥{SIZE_LIMIT}）未入册"
                "——拆子域助手，或入册基线带理由（在册后只许降不许升）")
    for rel, base in sorted(baseline.items()):
        if rel not in physical:
            continue   # 已删除：走下方除名提示，不算违规
        if physical[rel] > base:
            failures.append(
                f"[{title}] {rel} {physical[rel]} 行超基线 {base}（+{physical[rel] - base}）"
                "——拆子域助手，注释随码迁移；基线不许上调")
print("\n=== 棘轮红线 ===")
if failures:
    for msg in failures:
        print(f"  [FAIL] {msg}")
    sys.exit(1)
print("  [PASS] 无未入册新超线文件，在册文件均未超基线")

# ── 5. I3 基线收缩提示（债务只降不升的另一半：降了要回填）───────────────────
for title, physical, _, _, baseline in STATS:
    shrink = [(rel, base, physical[rel]) for rel, base in sorted(baseline.items())
              if rel in physical and physical[rel] < base]
    missing = [rel for rel in sorted(baseline) if rel not in physical]
    if shrink or missing:
        print(f"  [提示·{title}] 债务低于基线，可收缩脚本头部的基线：")
        for rel, base, cur in shrink:
            note = "（已低于 400，可直接除名）" if cur < SIZE_LIMIT else ""
            print(f"    {rel} 现值 {cur} < 登记 {base}，可收缩至 {cur}{note}")
        for rel in missing:
            print(f"    {rel} 已删除，可除名")
sys.exit(0)

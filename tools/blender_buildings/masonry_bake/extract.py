# -*- coding: utf-8 -*-
"""extract.py —— 从砖石材质样例 HTML 里**逐字**重抽 PBR 生成器，写成同目录的 `pbr_stone.js`。

样例是创始人给的单文件页面（`<script type="module">` 里一段纯 CPU 的程序化砖石 PBR 引擎，
外加 Three.js 实景）。管线只取生成部分：噪声与哈希函数、`DEFAULT_MATS`（材质 A / B 的全部参数与
调色板）、`buildHorizontalAshlarLayout`、`generateStonePBR`。实景、灯光、UI 一概不要。

用法（仓库根下执行；HTML 路径按机器实际位置给）::

    python tools/blender_buildings/masonry_bake/extract.py F:/Downloads/pbr.html           # 重抽
    python tools/blender_buildings/masonry_bake/extract.py F:/Downloads/pbr.html --check   # 只核对

为什么要一个抽取脚本而不是手抄：正文必须与 HTML **一字不改**（算法、参数、调色板以样例为准，
换样子改 HTML 再重抽）。按锚点整段切片、文件头尾另写，`--check` 把仓库里的 `pbr_stone.js`
与 HTML 现抽的结果逐字比对——「没被手改过」是能跑出来的结论，不是口头保证。

切片按三段 banner 的标题行定位（标题行上面一行是 `// ====` 分隔线）：第 1、3 段到下一段 banner 顶
为止，第 2 段只到 `DEFAULT_MATS` 收尾的 `};`（其后的页面状态不抽）——HTML 以后在段后追加内容不影响
抽取，段内的任何改动都会被重抽带走。
"""

import io
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
TARGET = os.path.join(HERE, "pbr_stone.js")

#: 三段的标题行（与 HTML 逐字相同；用于定位 banner：标题行的上一行是 `// ====` 分隔线）
TITLES = (
    "// 1. DETERMINISTIC PRNG & 100% SEAMLESS 4D PERIODIC TOROIDAL NOISE",
    "// 2. UNIFIED MATERIAL CONFIGURATIONS (SAME ALGORITHM FOR A & B!)",
    "// 3. CORE PROCEDURAL SEAMLESS PBR ENGINE: `generateStonePBR(params, size)`",
)
#: 第 3 段之后那一段的标题（Three.js 实景渲染器）：第 3 段到它的 banner 顶为止
NEXT_TITLE = "// 4. THREE.JS r160 STUDIO RENDERER, PMREM ROOM ENVIRONMENT & MATERIAL SYNC"
#: 第 2 段只要 `DEFAULT_MATS`：从这一行起到它收尾的 `    };`（后面的 matConfigs / appState 是页面状态，不抽）
MATS_OPEN = "const DEFAULT_MATS = {"
MATS_CLOSE = "};"            # 锚点行都按「缩进 4 格 + 这段文字」比对（`_find`）

INDENT = "    "          # HTML 里模块脚本的缩进（4 格）：正文连缩进一起原样保留


def _read_lines(html_path):
    with io.open(html_path, "r", encoding="utf-8") as f:
        return f.read().replace("\r\n", "\n").split("\n")


def _find(lines, text, start=0):
    for i in range(start, len(lines)):
        if lines[i] == INDENT + text:
            return i
    raise SystemExit("样例 HTML 里找不到锚点行：%r（HTML 改过标题？按新标题改 extract.py 的锚点）"
                     % text)


def _trim_blank(lines):
    """去掉段尾的空行（段与段之间留几个空行不进正文）。"""
    while lines and not lines[-1].strip():
        lines.pop()
    return lines


def slice_body(html_path):
    """HTML → 生成部分正文（list[str]）。

    第 1、3 段：从 banner 分隔线起，到下一段 banner 的分隔线之前；第 2 段：从 banner 分隔线起到
    `DEFAULT_MATS` 收尾的 `};`。"""
    lines = _read_lines(html_path)
    t1, t2, t3 = (_find(lines, t) for t in TITLES)
    t4 = _find(lines, NEXT_TITLE)
    if not (t1 < t2 < t3 < t4):
        raise SystemExit("样例 HTML 的段次序不对（1→2→3→4 应递增）")
    mats_open = _find(lines, MATS_OPEN, t2)
    mats_close = _find(lines, MATS_CLOSE, mats_open + 1)
    out = []
    out.extend(_trim_blank(lines[t1 - 1:t2 - 1]))
    out.append("")
    out.extend(lines[t2 - 1:mats_close + 1])
    out.append("")
    out.extend(_trim_blank(lines[t3 - 1:t4 - 1]))
    return out


def header(html_path):
    """文件头注（非 HTML 内容）：来源与不许改的规矩。"""
    src = html_path.replace("\\", "/")
    return [
        "// -*- coding: utf-8 -*-",
        "/**",
        " * pbr_stone.js —— 砖石 PBR 生成器（从创始人给的材质样例逐字抽出）。",
        " *",
        " * 来源：%s（程序化写实砖石 PBR 材质实验室）的 `<script type=\"module\">` 生成部分：" % src,
        " *   噪声与哈希函数（mulberry32 / clamp / lerp / smoothstep / wrap01 / hexToRGB / hash4 /",
        " *   valueNoise4D / buildPeriodic4DField / sampleFieldToroidal / hash2 / tileNoise2D）、",
        " *   DEFAULT_MATS（材质 A 暖米白石灰岩 = 主墙、材质 B 蓝灰挑檐扁石 = 腰线的全部参数与调色板）、",
        " *   buildHorizontalAshlarLayout、generateStonePBR(params, size) → 五通道（albedo / normal /",
        " *   height / roughness / ao）。",
        " *",
        " * 规矩：算法、参数、调色板**不许改**；要换样子改 HTML 再重抽",
        " *   （python tools/blender_buildings/masonry_bake/extract.py <HTML 路径>，--check 只核对）。",
        " *   本头注与文件尾的 module.exports 之外，正文与 HTML 逐字相同——别在这里手改数值或调色。",
        " *",
        " * 运行环境：Node（同目录 bake.js 调用）。生成器用到的浏览器 API 只有",
        " *   document.createElement('canvas') → getContext('2d') → createImageData / putImageData，",
        " *   以及 performance.now()；canvas 由 bake.js 的最小垫片提供。",
        " *   坐标约定：行 0（图顶）对应 v≈1、行末（图底）v≈0——即 V 向上的标准 UV（Blender / Three.js",
        " *   的 Image Texture 都按 V=0 在图底读）；法线贴图是 OpenGL 约定（+Y = +V），Blender 同约定。",
        " */",
        "",
    ]


FOOTER = [
    "",
    "// ---- 文件尾（非 HTML 内容）：CommonJS 导出，给 bake.js 用 ----",
    "module.exports = {",
    "  mulberry32, clamp, lerp, smoothstep, wrap01, hexToRGB, hash4, valueNoise4D,",
    "  buildPeriodic4DField, sampleFieldToroidal, hash2, tileNoise2D, DEFAULT_MATS,",
    "  buildHorizontalAshlarLayout, generateStonePBR,",
    "};",
]


def render(html_path):
    """完整的 pbr_stone.js 文本。"""
    lines = header(html_path) + slice_body(html_path) + FOOTER
    return "\n".join(lines) + "\n"


def _tail(path):
    """仓库里现有 pbr_stone.js 的正文 + 文件尾（去掉文件头注：头注里带来源路径，可随机器不同）。"""
    with io.open(path, "r", encoding="utf-8") as f:
        lines = f.read().replace("\r\n", "\n").split("\n")
    if lines and lines[-1] == "":                  # 文件以换行收尾：末尾那个空串不是一行
        lines.pop()
    i = _find(lines, TITLES[0])                 # 头注之后的第一行就是第一段 banner 的分隔线
    return lines[i - 1:]


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("-")]
    check = "--check" in sys.argv[1:]
    if len(args) != 1 or not os.path.isfile(args[0]):
        print(__doc__)
        return 2
    html = args[0]
    text = render(html)
    if check:
        have = _tail(TARGET)
        want = slice_body(html) + FOOTER
        if have == want:
            print("[extract] OK  %s 的正文与 %s 逐字一致（%d 行）" % (
                os.path.basename(TARGET), html.replace("\\", "/"), len(want)))
            return 0
        bad = next((i for i, (a, b) in enumerate(zip(have, want)) if a != b), min(len(have), len(want)))
        print("[extract] FAIL  %s 与 %s 不一致：首次不同在第 %d 行（正文行数 %d vs %d）"
              % (os.path.basename(TARGET), html.replace("\\", "/"), bad + 1, len(have), len(want)))
        return 1
    with io.open(TARGET, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    print("[extract] 写出 %s（%d 行；正文取自 %s）"
          % (TARGET.replace("\\", "/"), text.count("\n"), html.replace("\\", "/")))
    return 0


if __name__ == "__main__":
    sys.exit(main())

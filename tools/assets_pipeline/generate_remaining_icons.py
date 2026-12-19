#!/usr/bin/env python3
"""剩余 111 枚 UI 图标（78 存量 + 33 缺口）AI 批量生成、入库与切图一体脚本。

按 docs/技术/UI/图标生成名单.md 与 docs/技术/教程/概念设计工作流.md 分成 28 组 2×2 网格，
以已采用的 34 枚 AI 图标（assets/icons/ai/）作固定风格锚定垫图，生成原图经
tools/assets_pipeline/ingest_batch.py 入库到 _raw/视觉/UI图标/<批次>/originals/，
再用 slice_icon_grid.py 切成 128×128 RGBA 透明底成品到 stick-world/assets/icons/ai/。

用法：
    # 1) 盘点缺口（无需 Key）
    python tools/assets_pipeline/generate_remaining_icons.py --status

    # 2) 用 Gemini API（Nano Banana 3）一键补齐全部缺口
    GEMINI_API_KEY=xxx python tools/assets_pipeline/generate_remaining_icons.py --provider gemini --apply

    # 3) 用火山引擎 Ark（Seedream）一键补齐全部缺口
    ARK_API_KEY=xxx python tools/assets_pipeline/generate_remaining_icons.py --provider ark --apply
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import pathlib
import shutil
import subprocess
import sys
import urllib.request
from typing import Any

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[2]
AI_DIR = ROOT / "stick-world" / "assets" / "icons" / "ai"
PIPELINE_DIR = ROOT / "tools" / "assets_pipeline"
TEMP_WORK = ROOT / "temp" / "imagegen" / "remaining_111_api"

STYLE_ANCHORS = [
    "试管架_128.png",
    "齿轮_128.png",
    "医疗箱_128.png",
    "羽毛笔_128.png",
    "账本_128.png",
    "锻造锤_128.png",
]

STYLE_HEADER = (
    "Create a clean 2x2 grid of 4 stylized medieval fantasy game UI icons strictly matching "
    "the exact art style, uniform dark charcoal-brown outer ink outline, finer inner linework, "
    "hand-painted cel-shaded gradients, beveled specular highlights, warm muted palette, and "
    "3/4 isometric perspective of the reference anchor sheet. "
    "Use a completely uniform pure flat solid white (#FFFFFF) background with generous empty "
    "whitespace between all 4 icons and edges. Strictly NO grid lines, NO borders, NO frames, "
    "NO text, NO numbers, NO labels, NO ground cast shadows."
)

# 28 组 2×2 网格覆盖剩余 111 枚（最后 1 组补 1 枚风格复检锚点，切图时只取前 3 枚新图标）
BATCHES: list[dict[str, Any]] = [
    # ── 存量·工具武器（22 枚剩余）──
    {"id": "01", "group": "工具武器", "items": [
        ("短剑", "medieval forged iron short sword angled diagonally, beveled steel blade, iron crossguard, leather grip, brass pommel"),
        ("圆盾", "round wooden medieval shield angled 3/4, warm oak planks bound with riveted steel rim and central iron boss"),
        ("弓箭", "curved wooden recurve bow crossed with a fletched arrow, taut string, steel arrowhead and cream feathers"),
        ("斧头", "single-bladed forged steel battle axe angled diagonally, beveled steel head on warm wood handle"),
    ]},
    {"id": "02", "group": "工具武器", "items": [
        ("长矛", "medieval iron-tipped spear angled diagonally, leaf-shaped steel spearhead on long polished ash shaft"),
        ("长戟", "steel medieval halberd angled diagonally, axe blade + spike + rear hook on sturdy dark wood pole"),
        ("弩", "compact medieval wooden crossbow angled 3/4, dark oak stock, steel prod bow limbs, bolt groove and trigger lever"),
        ("箭矢", "bundle of 3 medieval arrows angled diagonally, iron tips, slim wooden shafts, warm cream and crimson feather fletching"),
    ]},
    {"id": "03", "group": "工具武器", "items": [
        ("法杖", "fantasy wooden mage staff angled diagonally, carved gnarled oak cradling a glowing sapphire crystal orb in brass prongs"),
        ("弹弓", "wooden Y-shaped slingshot angled 3/4, smooth carved hardwood fork, tan leather pouch and elastic bands"),
        ("小炮", "miniature iron medieval cannon angled 3/4, dark cast-iron barrel mounted on heavy spoked oak carriage wheels"),
        ("十字镐", "mining pickaxe angled diagonally, curved dark forged iron dual-point head on sturdy warm wooden handle"),
    ]},
    {"id": "04", "group": "工具武器", "items": [
        ("铁砧", "blacksmith iron anvil angled 3/4, heavy dark blue-gray forged steel horn and flat face with beveled specular edge"),
        ("木锯", "carpenter hand saw angled diagonally, serrated gleaming steel blade with warm sculpted wooden grip"),
        ("铁锹", "iron digging shovel angled diagonally, pointed steel spade blade with bevel glint on wooden T-handle"),
        ("木杆", "sturdy turned wooden pole/staff angled diagonally, warm oak grain with leather wrap at center"),
    ]},
    {"id": "05", "group": "工具武器", "items": [
        ("放大镜", "brass-rimmed magnifying glass angled diagonally, translucent cyan-tinted convex lens with white glint and dark wood handle"),
        ("望远镜", "collapsible antique brass spyglass telescope angled diagonally, tiered golden-brass tubes with glass front lens"),
        ("罗盘", "open antique brass pocket compass angled 3/4, ivory dial face, red-and-steel magnetic needle, hinged brass lid"),
        ("哨子", "metallic brass/silver signal whistle angled 3/4, curved pea-whistle chamber with lanyard ring"),
    ]},
    {"id": "06", "group": "工具武器", "items": [
        ("路牌", "wooden crossroads signpost angled 3/4, vertical timber post with two angled weathered directional arrow boards"),
        ("锚", "heavy forged dark-iron ship anchor angled 3/4, thick curved flukes, top ring and wooden stock crossbar"),
        ("头盔", "medieval steel knight helmet angled 3/4, rounded riveted plate dome with visor slit and bevel highlights"),
        ("布头巾", "folded warm linen peasant headscarf/hood angled 3/4, soft muted beige-tan draped cloth folds"),
    ]},
    # ── 存量·防具衣物（剩余 8 枚）──
    {"id": "07", "group": "防具衣物", "items": [
        ("布衣", "simple medieval linen tunic angled 3/4, muted warm oatmeal cloth shirt with brown leather waist belt"),
        ("布腿带", "pair of wrapped medieval cloth leg bindings/puttees angled 3/4, neat layered linen wraps with tie straps"),
        ("皮盔", "stitched hardened brown leather skullcap helmet angled 3/4, warm saddle leather panels with brass studs"),
        ("皮甲", "medieval studded leather jerkin cuirass angled 3/4, layered warm brown leather plates with buckle straps"),
    ]},
    {"id": "08", "group": "防具衣物", "items": [
        ("皮护胫", "pair of medieval brown leather shin greaves angled 3/4, curved stitched leather armor with iron buckles"),
        ("锁子头罩", "medieval iron chainmail coif hood angled 3/4, textured metallic steel link pattern draping over shoulders"),
        ("锁子甲", "medieval iron chainmail hauberk shirt angled 3/4, woven steel ring texture with leather belt"),
        ("锁子护腿", "pair of medieval chainmail chausses leg armor angled 3/4, linked steel mesh with leather knee straps"),
    ]},
    # ── 存量·建筑设施（14 枚）──
    {"id": "09", "group": "建筑设施", "items": [
        ("房屋", "cozy medieval half-timbered cottage house angled 3/4, warm terracotta shingled roof, plaster-and-oak walls, tiny glowing window"),
        ("帐篷", "medieval canvas camp tent angled 3/4, warm cream triangular cloth walls, wooden ridge poles and ropes"),
        ("瞭望塔", "medieval timber and stone watchtower angled 3/4, stone base, wooden lookout deck with pitched roof and tiny pennant"),
        ("传送门", "mystical carved stone archway portal angled 3/4, mossy runic stone arch framing swirling luminous cyan-blue energy"),
    ]},
    {"id": "10", "group": "建筑设施", "items": [
        ("手推车", "wooden medieval handcart wheelbarrow angled 3/4, warm plank cargo bed, front spoked wheel and twin handles"),
        ("货运板车", "sturdy four-wheeled wooden flatbed cargo wagon angled 3/4, timber slats, iron-rimmed spoked wheels and pull shafts"),
        ("小木船", "small wooden medieval rowboat angled 3/4, curved oak hull planks, bench seat and tucked wooden oars"),
        ("木桶", "round oak medieval barrel angled 3/4, curved wooden staves bound with two dark riveted iron hoops"),
    ]},
    {"id": "11", "group": "建筑设施", "items": [
        ("板条箱", "square wooden shipping crate angled 3/4, warm pine planks with diagonal brace boards and tiny iron nails"),
        ("木门", "arched medieval heavy oak door angled 3/4, vertical planks with forged iron strap hinges and brass ring handle"),
        ("窗扇", "medieval leaded-glass casement window frame angled 3/4, dark oak sash with warm translucent glass panes"),
        ("高背椅", "carved oak medieval high-back wooden chair angled 3/4, upright slotted backrest and sturdy four legs"),
    ]},
    {"id": "12", "group": "建筑设施", "items": [
        ("篝火", "crackling medieval campfire angled 3/4, crossed charred logs ringed by pebbles with vibrant layered orange-amber flames"),
        ("科技树", "stylized golden-brass branching tech tree emblem angled slightly 3/4, glowing amber nodes linked by clean metallic branches"),
        ("苹果", "crisp glossy red orchard apple angled 3/4, vibrant coral-red skin with specular highlight, short stem and green leaf"),
        ("面包", "freshly baked golden crusty artisan bread loaf angled 3/4, warm scored golden-brown crust with flour dusting"),
    ]},
    # ── 存量·食物自然（剩余 6 枚）──
    {"id": "13", "group": "食物自然", "items": [
        ("团子串", "three-color skewered dumplings dango on bamboo stick angled diagonally, soft pastel pink, cream and sage-green mochi spheres"),
        ("橄榄枝", "graceful green olive branch angled diagonally, curved woody stem with muted sage-green leaves and dark olives"),
        ("狗尾巴草", "tuft of golden-green foxtail grass stalks angled diagonally, soft fuzzy sunlit seed heads and slender blades"),
        ("狗骨头", "classic cream-white cartoon bone angled diagonally, smooth rounded knuckle ends with soft warm shading"),
    ]},
    {"id": "14", "group": "食物自然", "items": [
        ("爱心", "glossy 3D coral-red heart emblem angled slightly 3/4, plump beveled silhouette with crisp white specular highlight"),
        ("心形气球", "floating glossy coral-red heart-shaped balloon angled slightly 3/4, tied knot and curling pale string"),
        ("两本书", "stack of two thick medieval leather-bound books angled 3/4, coral-red and slate-blue covers with cream pages and gold bookmark"),
        ("卷轴", "partially unrolled cream parchment scroll angled 3/4, wooden end rollers tied with crimson wax-sealed ribbon"),
    ]},
    # ── 存量·文书界面组织（16 枚剩余）──
    {"id": "15", "group": "文书界面组织", "items": [
        ("卷地图", "rolled-up medieval cartographer map tube angled diagonally, peeking parchment edge with faint compass rose and leather strap"),
        ("信封", "sealed cream parchment envelope angled 3/4, crisp triangular flap closed with a glossy crimson wax seal"),
        ("天平", "antique brass balance scales angled 3/4, ornate central pillar with two suspended golden weighing pans"),
        ("王冠", "royal medieval golden crown angled 3/4, sculpted amber-gold circlet with 5 fleur peaks and tiny crimson/sapphire gems"),
    ]},
    {"id": "16", "group": "文书界面组织", "items": [
        ("旗帜", "waving crimson medieval banner flag on wooden staff angled 3/4, golden finial ball and warm shaded fabric folds"),
        ("战鼓", "medieval military war drum angled 3/4, crimson cylinder body with cream drumhead, criss-cross rope tension cords and wooden drumsticks"),
        ("奖章", "prestigious golden award medal angled 3/4, embossed gold coin hanging from a folded coral-red ribbon"),
        ("星章", "beveled five-pointed golden heraldic star badge angled slightly 3/4, faceted warm amber-gold metal surfaces"),
    ]},
    {"id": "17", "group": "文书界面组织", "items": [
        ("金币", "small neat stack of gleaming golden medieval coins angled 3/4, embossed rim detail and bright amber-gold luster"),
        ("钱袋", "plump cinched brown leather coin pouch angled 3/4, tied neck rope with a couple of gold coins peeking at rim"),
        ("背包", "sturdy medieval traveler leather backpack angled 3/4, warm saddle-brown body, buckled front pocket and rolled bedroll on top"),
        ("提灯", "medieval iron hanging lantern angled 3/4, dark forged metal cage framing a warm glowing amber-yellow glass candle core"),
    ]},
    {"id": "18", "group": "文书界面组织", "items": [
        ("人口", "stylized trio of clean minimal charcoal stick-figure citizens grouped 3/4, warm slate-charcoal bodies with subtle rim highlight"),
        ("火柴人", "single iconic charming stickman figure standing in crisp 3/4 heroic pose, smooth dark charcoal-ink capsule limbs with subtle rim sheen"),
        ("水壶", "medieval copper-and-iron tea kettle angled 3/4, rounded burnished metal belly, curved spout and arched handle"),
        ("茶杯", "warm cream ceramic teacup on matching saucer angled 3/4, delicate sage-green herbal tea inside with subtle highlight"),
    ]},
    # ── 存量·器皿炼金 + 几何基元（剩余 6 枚）──
    {"id": "19", "group": "器皿与几何", "items": [
        ("药瓶", "round glass alchemist healing potion flask angled 3/4, glowing ruby-red liquid inside translucent cyan-rimmed bottle with cork stopper"),
        ("锥形瓶", "glass laboratory Erlenmeyer conical flask angled 3/4, bubbling emerald-green liquid with glassy specular highlight"),
        ("立方体", "clean isometric beveled slate-gray stone/metal cube angled 3/4, crisp faceted edges matching gear metal material"),
        ("正球", "clean 3D glossy steel-slate sphere angled 3/4, smooth specular highlight and crisp dark outline"),
    ]},
    {"id": "20", "group": "几何与技能", "items": [
        ("圆柱", "clean isometric beveled slate-gray cylinder angled 3/4, matching metallic gear shading"),
        ("圆锥", "clean isometric beveled slate-gray cone angled 3/4, crisp smooth side gradient and outline"),
        ("技能-近战", "dynamic melee combat skill icon: gleaming steel sword crossed over round oak-and-iron shield with warm amber slash arc"),
        ("技能-射击", "archery skill icon: drawn wooden recurve bow with nocked steel arrow aiming diagonally with crisp target glint"),
    ]},
    # ── 新增缺口·技能（剩余 7 枚）──
    {"id": "21", "group": "技能", "items": [
        ("技能-建造", "construction skill icon: carpenter hammer resting across notched timber beams and stacked stone bricks"),
        ("技能-锻造", "smithing skill icon: forging hammer striking an iron anvil with two bright warm amber sparks"),
        ("技能-木工", "woodworking skill icon: steel hand saw cutting cleanly across warm wooden planks with tiny wood curls"),
        ("技能-采掘", "mining skill icon: steel pickaxe striking a faceted rock ore chunk with gleaming metal veins"),
    ]},
    {"id": "22", "group": "技能与特质", "items": [
        ("技能-研发", "research skill icon: open cream leather book with a gleaming steel gear and glowing golden spark floating above"),
        ("技能-统筹", "command & coordination skill icon: crimson heraldic banner crossed with an unrolled parchment scroll and brass horn"),
        ("技能-法术", "arcana magic skill icon: carved wooden wand/staff tip radiating a clean luminous sapphire-blue rune glow"),
        ("特质-健壮", "trait strong/robust icon: sturdy clenched armored/iron bicep or heavy iron dumbbell with warm amber strength aura"),
    ]},
    # ── 新增缺口·特质（剩余 9 枚）──
    {"id": "23", "group": "特质", "items": [
        ("特质-手巧", "trait nimble/crafty icon: precision brass calipers and fine sewing needle with golden thread loop"),
        ("特质-敏捷", "trait agile/swift icon: lightweight winged leather boot angled 3/4 with sleek golden feather wings and wind streak"),
        ("特质-急性子", "trait impatient/hasty icon: tilted brass hourglass paired with a sharp gleaming golden lightning bolt"),
        ("特质-夜猫子", "trait night-owl icon: charming perched bronze-brown owl silhouetted against a glowing warm crescent moon"),
    ]},
    {"id": "24", "group": "特质", "items": [
        ("特质-怕火", "trait pyrophobia icon: bright flickering orange flame blocked by a tilted defensive shield plate"),
        ("特质-统帅天赋", "trait born-commander icon: radiant golden crown set above a crimson pennant and bright five-point star"),
        ("特质-贪财", "trait greedy icon: overflowing brown leather coin sack spilling gleaming golden coins with sparkle glints"),
        ("特质-好斗", "trait pugnacious/combative icon: pair of crossed gleaming steel short swords with warm fiery red hilt accents"),
    ]},
    # ── 新增缺口·特质(1) + 属性(5) + 地标(5) + 组织界面(4) ──
    {"id": "25", "group": "特质与属性", "items": [
        ("特质-博学", "trait erudite/scholarly icon: thick open leather tome paired with round brass spectacles and quill tip"),
        ("属性-力量", "attribute Strength icon: forged heavy iron gauntlet fist clenched upright with warm amber edge sheen"),
        ("属性-敏捷", "attribute Agility icon: sleek stylized feathered wing curving diagonally in sky-teal and ivory"),
        ("属性-体质", "attribute Constitution icon: glossy crimson heart nested cleanly inside a solid brass-rimmed oak shield"),
    ]},
    {"id": "26", "group": "属性与地标", "items": [
        ("属性-智力", "attribute Intelligence icon: glowing luminous amber-blue crystal prism flanked by miniature brass gears"),
        ("属性-意志", "attribute Willpower icon: upright glowing golden flame burning steadily atop a carved dark stone obelisk"),
        ("地标-矿坑", "landmark Mine icon: timber-braced dark mountain mine tunnel entrance with iron rails and ore cart"),
        ("地标-魔力泉", "landmark Mana Spring icon: mossy stone basin bubbling with radiant sapphire-cyan water and glowing crystals"),
    ]},
    {"id": "27", "group": "地标与组织界面", "items": [
        ("地标-港口", "landmark Harbor Port icon: wooden pier dock beside blue water with a small rigged medieval wooden sailboat"),
        ("地标-要塞", "landmark Fortress icon: imposing medieval stone castle keep with crenelated twin towers and crimson banner"),
        ("地标-遗迹", "landmark Ancient Ruins icon: weathered broken marble columns and crumbling mossy stone archway"),
        ("组织界面-指挥链", "org UI Command Chain icon: three interlocking golden-brass chain links connecting a top banner crest to two nodes"),
    ]},
    {"id": "28", "group": "组织界面", "items": [
        ("组织界面-补位", "org UI Backfill/Replacement icon: recessed dotted slot badge with a crisp amber curved arrow pointing into it"),
        ("组织界面-在途命令", "org UI Order In-Transit icon: sealed cream dispatch scroll carried swiftly by a stylized messenger dove/arrow trail"),
        ("组织界面-权威值", "org UI Authority icon: ornate golden-amber seal medallion combining a tiny crown and balanced scale"),
        ("印章", "red wooden-handle wax seal stamp (padding 4th slot, skipped if already adopted)"),
    ]},
]


def make_anchor_sheet(out_path: pathlib.Path) -> pathlib.Path:
    cell = 256
    canvas = Image.new("RGBA", (3 * cell, 2 * cell), (255, 255, 255, 255))
    for i, fname in enumerate(STYLE_ANCHORS):
        src = AI_DIR / fname
        if not src.exists():
            continue
        im = Image.open(src).convert("RGBA").resize((220, 220), Image.LANCZOS)
        r, c = divmod(i, 3)
        canvas.alpha_composite(im, (c * cell + 18, r * cell + 18))
    out_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.convert("RGB").save(out_path)
    return out_path


def batch_prompt(batch: dict[str, Any]) -> str:
    quads = ["Top-left", "Top-right", "Bottom-left", "Bottom-right"]
    lines = [STYLE_HEADER, "The 4 items arranged in 2x2 quadrants are:"]
    for q, (name, desc) in zip(quads, batch["items"]):
        lines.append(f"{q} ({name}): {desc}.")
    return "\n".join(lines)


def batch_filename(batch: dict[str, Any]) -> str:
    names = "_".join(name for name, _ in batch["items"])
    return f"{batch['id']}_{names}_2x2.png"


def target_name(raw_name: str) -> str:
    return raw_name.replace("-", "_")


def missing_batches() -> list[dict[str, Any]]:
    todo = []
    for b in BATCHES:
        needed = [
            target_name(n) for n, _ in b["items"]
            if not (AI_DIR / f"{target_name(n)}_128.png").exists()
        ]
        if needed:
            todo.append({**b, "needed": needed})
    return todo


def call_gemini(prompt: str, anchor_path: pathlib.Path, out_png: pathlib.Path, model: str) -> None:
    api_key = os.environ.get("GEMINI_API_KEY", "").strip()
    if not api_key:
        raise SystemExit("缺少环境变量 GEMINI_API_KEY")
    img_b64 = base64.b64encode(anchor_path.read_bytes()).decode("ascii")
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent?key={api_key}"
    payload = {
        "contents": [{
            "parts": [
                {"inline_data": {"mime_type": "image/png", "data": img_b64}},
                {"text": prompt},
            ]
        }],
        "generationConfig": {"responseModalities": ["IMAGE"]},
    }
    req = urllib.request.Request(
        url,
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=180) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    for cand in data.get("candidates", []):
        for part in cand.get("content", {}).get("parts", []):
            inline = part.get("inlineData") or part.get("inline_data")
            if inline and inline.get("data"):
                out_png.write_bytes(base64.b64decode(inline["data"]))
                return
    raise RuntimeError(f"Gemini 未返回图片：{json.dumps(data, ensure_ascii=False)[:400]}")


def call_ark(prompt: str, anchor_path: pathlib.Path, out_png: pathlib.Path, model: str) -> None:
    api_key = os.environ.get("ARK_API_KEY", "").strip()
    if not api_key:
        raise SystemExit("缺少环境变量 ARK_API_KEY")
    img_b64 = base64.b64encode(anchor_path.read_bytes()).decode("ascii")
    url = "https://ark.cn-beijing.volces.com/api/v3/images/generations"
    payload = {
        "model": model,
        "prompt": prompt,
        "image": f"data:image/png;base64,{img_b64}",
        "size": "2K",
        "response_format": "b64_json",
    }
    req = urllib.request.Request(
        url,
        data=json.dumps(payload).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "Authorization": f"Bearer {api_key}",
        },
    )
    with urllib.request.urlopen(req, timeout=180) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    item = (data.get("data") or [{}])[0]
    if item.get("b64_json"):
        out_png.write_bytes(base64.b64decode(item["b64_json"]))
        return
    if item.get("url"):
        with urllib.request.urlopen(item["url"], timeout=120) as r2:
            out_png.write_bytes(r2.read())
        return
    raise RuntimeError(f"Ark 未返回图片：{json.dumps(data, ensure_ascii=False)[:400]}")


def main() -> int:
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description="剩余 111 枚 AI UI 图标批产管线")
    ap.add_argument("--status", action="store_true", help="只输出当前 AI 图标缺口统计")
    ap.add_argument("--provider", choices=("gemini", "ark"), default="gemini")
    ap.add_argument("--model", default="", help="覆盖默认模型名")
    ap.add_argument("--batch-name", default="全量补齐_111枚_2x2原图", help="ingest_batch 批次名")
    ap.add_argument("--apply", action="store_true", help="切图后自动拷贝新图标到 assets/icons/ai/")
    args = ap.parse_args()

    todo = missing_batches()
    total_missing = sum(len(b["needed"]) for b in todo)
    existing = len(list(AI_DIR.glob("*_128.png")))
    print(f"AI 图标现状：已有 {existing} 枚，待生成 {total_missing} 枚（{len(todo)} 组 2×2 网格）")
    if args.status:
        for b in todo:
            print(f"  [{b['id']}] {b['group']}: {', '.join(b['needed'])}")
        return 0
    if not todo:
        print("全部 145 枚 AI 图标已就位，无需补产。")
        return 0

    TEMP_WORK.mkdir(parents=True, exist_ok=True)
    grids_dir = TEMP_WORK / "grids"
    sliced_dir = TEMP_WORK / "sliced_128"
    grids_dir.mkdir(exist_ok=True)
    sliced_dir.mkdir(exist_ok=True)
    anchor_png = make_anchor_sheet(TEMP_WORK / "_style_anchor_6.png")

    model = args.model or ("gemini-3-pro-image-preview" if args.provider == "gemini" else "doubao-seedream-5-0-pro-260628")
    for b in todo:
        out_png = grids_dir / batch_filename(b)
        if out_png.exists():
            print("cached", out_png.name)
            continue
        prompt = batch_prompt(b)
        print(f"generating [{b['id']}] {out_png.name} via {args.provider}/{model} ...")
        if args.provider == "gemini":
            call_gemini(prompt, anchor_png, out_png, model)
        else:
            call_ark(prompt, anchor_png, out_png, model)

    # 1. 原始版入库
    ingest_cmd = [
        sys.executable, str(PIPELINE_DIR / "ingest_batch.py"),
        "--source", str(grids_dir), "--type", "UI图标",
        "--batch", args.batch_name, "--via", "api",
        "--note", f"全量补齐剩余 UI 图标（{args.provider}/{model}）",
    ]
    for a in STYLE_ANCHORS:
        ingest_cmd += ["--ref", f"stick-world/assets/icons/ai/{a}"]
    subprocess.run(ingest_cmd, check=True)

    # 2. 切图 + 自动去纯色底 + 双底审阅拼图
    slice_cmd = [
        sys.executable, str(PIPELINE_DIR / "slice_icon_grid.py"),
        "--source", str(grids_dir), "--out", str(sliced_dir),
        "--remove-bg", "--preview", str(TEMP_WORK / "_qa_sheet.png"),
    ]
    subprocess.run(slice_cmd, check=True)

    if args.apply:
        copied = 0
        for p in sorted(sliced_dir.glob("*_128.png")):
            dst = AI_DIR / p.name
            if not dst.exists():
                shutil.copy2(p, dst)
                copied += 1
        print(f"APPLIED {copied} new AI icons -> {AI_DIR}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

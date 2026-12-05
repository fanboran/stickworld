# -*- coding: utf-8 -*-
"""把 character_v2_showcase 的逐帧 PNG 拼成各行为 GIF + 同屏画廊。

用途：这是**交给创始人验收**的动图，不是 AI 自检用的帧条。
  python tools/animation/make_action_gifs.py --root <绝对路径/temp/anim_review/v2>
产物：<root>/gif_out/<action>.gif 与 <root>/动作验收画廊.html
"""
import argparse
import glob
import html
import json
import os

from PIL import Image

FAMILY_LABEL = {
    "idle": "待机", "walk": "行走", "run": "奔跑", "locomotion": "移动",
    "attack": "攻击", "hit": "受击", "dead": "死亡", "block": "招架",
    "work": "生产 / 工作",
}
LABELS = {
    "idle": "待机 · 呼吸", "idle_v2": "待机变体",
    "walk": "走路 · 足底锁定", "run": "跑步 · 步频匹配",
    "walk_carry": "负重行走", "attack": "挥剑 · Hit@1.0s",
    "attack_2": "挥剑第二段", "attack_spear": "矛刺",
    "attack_pickaxe": "镐击", "attack_staff": "法杖",
    "attack_bow_hold": "拉弓 · 蓄力", "attack_bow_release": "放箭 · Hit@0.533s",
    "block": "举盾招架", "hit_front": "正面受击", "hit_back": "背面受击",
    "dead": "倒地", "dead_headshot": "爆头倒地", "build": "建造敲击",
    "arrive": "到达收步", "work_hammer": "打铁 · 上下敲",
    "work_shake": "摇晃药瓶 · 高频", "work_stir": "搅拌锅 · 圆周",
    "v2_walk": "AI 手 K 走路", "v2_attack": "AI 手 K 攻击",
}


def build(root: str) -> None:
    manifest_path = os.path.join(root, "manifest.json")
    with open(manifest_path, "r", encoding="utf-8") as f:
        manifest = json.load(f)
    out_dir = os.path.join(root, "gif_out")
    os.makedirs(out_dir, exist_ok=True)
    made = []
    for action, info in manifest["actions"].items():
        src = info.get("frames_dir") or os.path.join(root, "gifs", action, "frames")
        files = sorted(glob.glob(os.path.join(src, "*.png")))
        if len(files) < 2:
            print("SKIP", action, "frames=", len(files))
            continue
        imgs = [Image.open(p).convert("RGB") for p in files]
        # 单次动作末尾定格，便于看清收招 / 倒地终态
        imgs += [imgs[-1]] * 6
        dst = os.path.join(out_dir, action + ".gif")
        imgs[0].save(dst, save_all=True, append_images=imgs[1:],
                     duration=50, loop=0, optimize=True, disposal=2)
        made.append((action, info, os.path.getsize(dst)))
        print("GIF %-20s frames=%-3d %6.1f KB" % (
            action, len(imgs), os.path.getsize(dst) / 1024.0))

    cards = []
    for action, info, size in made:
        label = LABELS.get(action, action)
        events = ", ".join("%s@%.3fs" % (e.get("name", "?"),
                                        float(e.get("time", 0.0)))
                           for e in info.get("events", [])) or "—"
        src = html.escape(str(info.get("source", "")))
        cards.append(
            '<div class="card"><img src="gif_out/%s.gif" alt="%s">'
            '<div class="meta"><b>%s</b><span>%s</span>'
            '<span class="sub">%.2fs · %d 帧 · 事件 %s</span>'
            '<span class="sub src">%s</span></div></div>' % (
                html.escape(action), html.escape(action), html.escape(label),
                html.escape(action), float(info.get("length", 0.0)),
                int(info.get("frames", 0)), html.escape(events), src))
    crowd = manifest.get("crowd", {})
    perf = (
        "196 单位：内核 %.2f ms/固定步，绘制命令 %d，单一 CanvasItem；"
        "1024 单位纯内核 %.2f ms/固定步。" % (
            float(crowd.get("kernel_us_per_tick", 0)) / 1000.0,
            int(crowd.get("draw_commands_per_frame", 0)),
            float(crowd.get("scale_1024_us_per_tick", 0)) / 1000.0))
    page = """<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
<title>角色 V2 · 全行为动作验收画廊</title>
<style>
:root{color-scheme:dark}
*{box-sizing:border-box}
body{margin:0;padding:28px 32px 60px;background:#0d1016;color:#e8ecf3;
font-family:"Microsoft YaHei","PingFang SC",system-ui,sans-serif}
h1{font-size:24px;margin:0 0 6px}
p.lead{color:#9aa7bd;margin:0 0 8px;font-size:14px;line-height:1.7}
p.perf{color:#8fd3a8;margin:0 0 22px;font-size:13px}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(230px,1fr));gap:16px}
.card{background:#161c27;border:1px solid #26304a;border-radius:10px;overflow:hidden;
display:flex;flex-direction:column}
.card img{width:100%;display:block;background:#131820}
.meta{padding:10px 12px 12px;display:flex;flex-direction:column;gap:3px}
.meta b{font-size:14px;color:#e8ecf3}
.meta span{font-size:11px;color:#7d8ba4;font-family:ui-monospace,Consolas,monospace}
.meta .sub{color:#93a2bb}
.meta .src{color:#5f7d9c;margin-top:4px}
</style></head><body>
<h1>角色 V2 · 全行为动作验收画廊</h1>
<p class="lead">每个动图都是新运行时实际播放的逐帧渲染，20fps、循环播放、末尾定格。
姿态由语义基元 + 两骨 IK 离线生成；旧 K 帧只提供动画名 / 时长 / 事件时刻，未搬运任何旧姿势。
火柴人白色外描边、脚掌按踏面法线水平贴地、武器挂在主手骨。</p>
<p class="perf">__PERF__</p>
<div class="grid">__CARDS__</div>
</body></html>"""
    page = page.replace("__PERF__", html.escape(perf))
    page = page.replace("__CARDS__", "\n".join(cards))
    page_path = os.path.join(root, "动作验收画廊.html")
    with open(page_path, "w", encoding="utf-8") as f:
        f.write(page)
    print("DONE gifs=%d gallery=%s" % (len(made), page_path))


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    build(ap.parse_args().root)

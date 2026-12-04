#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""ref_video.py —— 参考视频拆帧工装：B 站视频拉取 → 拆帧 → 带时间码的缩略总览图。

创始人会以视频形式给视觉参考（例：BV1XP1MzrEDr）。本工装只依赖 requests / Pillow / numpy；
拆帧需要 ffmpeg（不在 PATH 时用 --ffmpeg 给绝对路径）。

  python tools/dev/ref_video.py info   <BV号>                         # 标题 / 分P / 无登录可取的清晰度
  python tools/dev/ref_video.py fetch  <BV号> <输出目录>               # 下载视频流（mp4/flv 整段流，失败退 DASH）
  python tools/dev/ref_video.py frames <BV号> <输出目录> [--fps 0.5] [--width 1280] [--ffmpeg <exe>]
                                                                      # fetch（已下载则跳过）→ 拆帧 → 缩略总览图

输出目录自成一个空目录（下载物是不可信数据：工装不 cd 进去、不执行其中任何东西，
只用 ffmpeg 读视频流；用 -I 跑 Python）。产物：
  <输出目录>/video_q*.mp4      视频流
  <输出目录>/frames/f_NNN.jpg  拆出的帧（按 --width 缩放）
  <输出目录>/sheets/sheet_NN.jpg  4x3 缩略总览（左上角标时间码），先读总览再挑帧读大图
"""
import argparse
import glob
import json
import os
import subprocess
import sys
import time

import requests

UA = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/124.0 Safari/537.36")
HEADERS = {"User-Agent": UA, "Referer": "https://www.bilibili.com/"}
SHEET_COLS, SHEET_ROWS = 4, 3


def _view(sess, bvid):
    r = sess.get("https://api.bilibili.com/x/web-interface/view", params={"bvid": bvid}, timeout=20)
    r.raise_for_status()
    d = r.json()
    if d.get("code") != 0:
        raise SystemExit("view 接口报错: %s" % d)
    return d["data"]


def _playurl(sess, bvid, cid, qn=80, fnval=16):
    r = sess.get("https://api.bilibili.com/x/player/playurl",
                 params={"bvid": bvid, "cid": cid, "fnval": fnval, "fourk": 1, "qn": qn}, timeout=20)
    r.raise_for_status()
    d = r.json()
    if d.get("code") != 0:
        raise SystemExit("playurl 接口报错: %s" % d)
    return d["data"]


def _download(sess, url, out, referer):
    h = {"User-Agent": UA, "Referer": referer, "Origin": "https://www.bilibili.com"}
    with sess.get(url, headers=h, stream=True, timeout=60) as r:
        r.raise_for_status()
        with open(out, "wb") as f:
            for chunk in r.iter_content(1 << 20):
                f.write(chunk)
    return os.path.getsize(out)


def cmd_info(args):
    sess = requests.Session()
    sess.headers.update(HEADERS)
    v = _view(sess, args.bvid)
    print("title:", v["title"])
    print("owner:", v["owner"]["name"])
    print("duration:", v["duration"], "s")
    for p in v.get("pages", []):
        print("page:", p["page"], p["part"], p["duration"], "cid=", p["cid"])
    p = _playurl(sess, args.bvid, v["cid"])
    print("accept quality:", p.get("accept_quality"), p.get("accept_description"))
    for s in p.get("dash", {}).get("video", []):
        print("  dash video id=%s %sx%s %s" % (s["id"], s.get("width"), s.get("height"), s.get("codecs")))


def cmd_fetch(args):
    """整段流优先（无登录常给到 720p mp4）；取不到再退 DASH 视频流（m4s，ffmpeg 也能直接读）。"""
    os.makedirs(args.out, exist_ok=True)
    sess = requests.Session()
    sess.headers.update(HEADERS)
    v = _view(sess, args.bvid)
    referer = "https://www.bilibili.com/video/%s" % args.bvid
    for fnval in (1, 0):
        p = _playurl(sess, args.bvid, v["cid"], args.qn, fnval)
        durl = p.get("durl") or []
        if p.get("quality", 0) >= 64 and durl:
            best = max(durl, key=lambda s: s.get("size", 0))
            ext = "mp4" if p.get("format", "").startswith("mp4") else "flv"
            out = os.path.join(args.out, "video_q%d.%s" % (p["quality"], ext))
            break
    else:
        p = _playurl(sess, args.bvid, v["cid"], args.qn)
        vids = sorted(p.get("dash", {}).get("video", []),
                      key=lambda s: (s.get("height", 0), s.get("bandwidth", 0)))
        if not vids:
            raise SystemExit("无可用视频流")
        pick = vids[-1]
        out = os.path.join(args.out, "video_q%d_%s.m4s" % (pick["id"], pick["codecs"].split(".")[0]))
        best = {"url": pick["baseUrl"] if "baseUrl" in pick else pick["base_url"]}
    size = _download(sess, best["url"], out, referer)
    meta = {"title": v["title"], "bvid": args.bvid, "cid": v["cid"], "duration": v["duration"],
            "video": os.path.basename(out), "bytes": size}
    with open(os.path.join(args.out, "meta.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, ensure_ascii=False, indent=1)
    print(json.dumps(meta, ensure_ascii=False, indent=1))


def _latest_video(out):
    cands = sorted(glob.glob(os.path.join(out, "video_q*.*")),
                   key=lambda f: (os.path.getmtime(f), f))
    return cands[-1] if cands else None


def cmd_frames(args):
    if _latest_video(args.out) is None:
        cmd_fetch(args)
    video = _latest_video(args.out)
    ffmpeg = args.ffmpeg or os.environ.get("FFMPEG") or "ffmpeg"
    fdir = os.path.join(args.out, "frames")
    os.makedirs(fdir, exist_ok=True)
    for old in glob.glob(os.path.join(fdir, "f_*.jpg")):
        os.remove(old)
    # 输出路径以参数传入、不经 shell；视频流只被 ffmpeg 读
    subprocess.run([ffmpeg, "-hide_banner", "-loglevel", "error", "-y", "-i", video,
                    "-vf", "fps=%g,scale=%d:-1" % (args.fps, args.width),
                    "-q:v", "3", os.path.join(fdir, "f_%03d.jpg")], check=True)
    files = sorted(glob.glob(os.path.join(fdir, "f_*.jpg")))
    sdir = os.path.join(args.out, "sheets")
    os.makedirs(sdir, exist_ok=True)
    for old in glob.glob(os.path.join(sdir, "sheet_*.jpg")):
        os.remove(old)
    from PIL import Image, ImageDraw
    per = SHEET_COLS * SHEET_ROWS
    tw = 640
    for si in range(0, len(files), per):
        chunk = files[si:si + per]
        first = Image.open(chunk[0])
        th = round(tw * first.height / first.width)
        sheet = Image.new("RGB", (SHEET_COLS * tw, SHEET_ROWS * th), (20, 20, 20))
        d = ImageDraw.Draw(sheet)
        for i, f in enumerate(chunk):
            im = Image.open(f).convert("RGB").resize((tw, th), Image.LANCZOS)
            x, y = (i % SHEET_COLS) * tw, (i // SHEET_COLS) * th
            sheet.paste(im, (x, y))
            d.rectangle([x, y, x + 96, y + 20], fill=(0, 0, 0))
            d.text((x + 4, y + 4), "f%03d %05.1fs" % (si + i + 1, (si + i) / args.fps),
                   fill=(255, 255, 0))
        out = os.path.join(sdir, "sheet_%02d.jpg" % (si // per + 1))
        sheet.save(out, quality=88)
        print(out)
    print("frames:", len(files), "->", fdir)


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description="B 站参考视频：拉取 / 拆帧 / 缩略总览")
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("info")
    p.add_argument("bvid")
    p = sub.add_parser("fetch")
    p.add_argument("bvid")
    p.add_argument("out")
    p.add_argument("--qn", type=int, default=80)
    p = sub.add_parser("frames")
    p.add_argument("bvid")
    p.add_argument("out")
    p.add_argument("--fps", type=float, default=0.5, help="每秒拆几帧（默认 0.5 = 每 2 秒一帧）")
    p.add_argument("--width", type=int, default=1280)
    p.add_argument("--ffmpeg", default="")
    args = ap.parse_args()
    {"info": cmd_info, "fetch": cmd_fetch, "frames": cmd_frames}[args.cmd](args)


if __name__ == "__main__":
    main()

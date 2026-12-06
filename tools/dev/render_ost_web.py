#!/usr/bin/env python3
"""把 Stick World 的分层 BGM 混成作品集播放器用的单曲 OGG。

游戏内音乐是按层（piano/strings/...）分开存的，运行时由 MusicDirector 叠加；
作品集只需要「一首一个文件」的懒加载播放器，这里按 manifest 把每首的全层相加：

- 所有层同源同长（48kHz 立体声），直接对齐求和；
- 峰值超过 -0.2dBFS 时整体缩到 -0.2dBFS，避免网页端叠加削波；
- 用 imageio-ffmpeg 自带的 ffmpeg 编码 Vorbis（q=4，约 128kbps）。

用法：
    python tools/dev/render_ost_web.py <bgm 目录> <输出目录>
"""
import json
import os
import subprocess
import sys
import tempfile

import numpy as np
import soundfile as sf


def ffmpeg_exe() -> str:
    try:
        import imageio_ffmpeg
        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        return "ffmpeg"


def fmt_time(seconds: float) -> str:
    s = int(round(seconds))
    return "%d:%02d" % (s // 60, s % 60)


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    bgm = os.path.abspath(sys.argv[1])
    out = os.path.abspath(sys.argv[2])
    os.makedirs(out, exist_ok=True)
    manifest = json.load(open(os.path.join(bgm, "music_manifest.json"), encoding="utf-8"))
    ffmpeg = ffmpeg_exe()
    tracks = []
    for cid, cue in manifest["cues"].items():
        layers = []
        sr = None
        for layer in cue["layers"]:
            path = os.path.join(bgm, layer["file"])
            x, sample_rate = sf.read(path, dtype="float32", always_2d=True)
            if sr is None:
                sr = sample_rate
            if sample_rate != sr or x.shape[1] != 2:
                print("跳过 %s：分轨格式不一致 (%s Hz, %d ch)" % (cid, sample_rate, x.shape[1]),
                      file=sys.stderr)
                layers = []
                break
            if layer.get("db", 0.0):
                x *= 10.0 ** (float(layer["db"]) / 20.0)
            layers.append(x)
        if not layers:
            continue
        n = max(len(x) for x in layers)
        mix = np.zeros((n, 2), dtype=np.float32)
        for x in layers:
            mix[:len(x)] += x
        peak = float(np.max(np.abs(mix))) if n else 0.0
        if peak > 0.98:
            mix *= 0.98 / peak
        name = "sw-music-%s.ogg" % cid
        dst = os.path.join(out, name)
        with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
            tmp_path = tmp.name
        try:
            sf.write(tmp_path, mix, sr, subtype="PCM_16")
            subprocess.check_call([
                ffmpeg, "-y", "-loglevel", "error", "-i", tmp_path,
                "-c:a", "libvorbis", "-q:a", "4", dst,
            ])
        finally:
            os.unlink(tmp_path)
        tracks.append({
            "id": cid, "title": cue["title"], "bpm": cue["bpm"],
            "key": cue["key"], "duration": fmt_time(cue["duration_s"]),
            "file": name, "bytes": os.path.getsize(dst),
        })
        print("%-16s %-10s %s  %d KB" % (cid, cue["title"], tracks[-1]["duration"],
                                        tracks[-1]["bytes"] // 1024))
    with open(os.path.join(out, "tracks.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(tracks, f, ensure_ascii=False, indent=1)
    print("合计 %d 首 / %.1f MB" % (len(tracks), sum(t["bytes"] for t in tracks) / 1048576))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

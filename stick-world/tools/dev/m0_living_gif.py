"""将住宅试走的连续物理帧按实机节奏编码为 GIF，拒收失败或断帧的录制。"""
import argparse
from pathlib import Path
import re

from PIL import Image, ImageSequence


def encode(folder):
    log = (folder / "console.log").read_text(encoding="utf-8", errors="replace")
    result = re.search(r"\[living\] roundtrip ticks=(\d+) ok=true", log)
    if not result or "ERROR:" in log:
        raise ValueError("试走未通过")
    frames = sorted((folder / "take/frames").glob("*.png"))
    if not frames or [int(p.stem) for p in frames] != list(range(3, int(result[1]) + 1, 2)):
        raise ValueError("帧号缺失或混入旧帧，请使用独立输出目录")

    # 跳过开头的 SDF 预热帧，多人场景需多一帧。
    warmup = 3 if "[passage] order=" in log else 2
    frames = frames[warmup:]
    if not frames:
        raise ValueError("预热后没有可用帧")

    def read(path, width):
        with Image.open(path) as image:
            height = round(image.height * width / image.width)
            return image.convert("RGB").resize((width, height), Image.Resampling.LANCZOS)

    # 整段共享调色板，避免剖开屋顶时地面跟着变色。
    sample = read(frames[0], 160)
    sheet = Image.new("RGB", (sample.width * 5, sample.height * 5))
    for i in range(25):
        shot = read(frames[round(i * (len(frames) - 1) / 24)], sample.width)
        sheet.paste(shot, (i % 5 * sample.width, i // 5 * sample.height))
    palette = sheet.quantize(255)
    images = [read(path, 800).quantize(palette=palette, dither=Image.Dither.NONE) for path in frames]
    # 项目每秒 30 个物理步，隔步采样。用累计时间取整抵消 GIF 的百分秒量化误差。
    times = [round(i * 100 / 15) * 10 for i in range(len(images) + 1)]
    path = folder / "living.gif"
    images[0].save(path, save_all=True, append_images=images[1:], optimize=False,
                   duration=[b - a for a, b in zip(times, times[1:])],
                   palette=palette.getpalette(), loop=0)
    with Image.open(path) as gif:
        duration = 0
        for frame in ImageSequence.Iterator(gif):
            frame.load()
            duration += frame.info["duration"]
        if duration != times[-1] or gif.info.get("loop") != 0:
            raise ValueError("GIF 时长或循环设置异常")
        print(path, gif.n_frames, gif.size, duration, "ms")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    encode(parser.parse_args().folder)

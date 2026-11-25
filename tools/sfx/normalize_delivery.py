# -*- coding: utf-8 -*-
"""交付件响度补正 —— 把**不在 sfxlib 配方表里**的音频（战斗补充批、环境音层）
归一到规范档位。

为什么单独一条：`tools/sfx/` 主包（34 件）由 `design.py` 的配方表驱动、母带链
自带归一；而下面两类是**别的管线产出**、只落字节不落响度契约：

  1. 战斗补充批（`tools/ai/gen_sfx.py` 的 gen_battle）：
     `arrow_hit_*` / `weapon_bow_fire_*` / `weapon_pick_hit_*`，单声道（空间化要求），
     实测 L_evt 比 combat_fx 层低 0.3~2.6dB。
     目标：**单声道 L_evt = -21.0**——单声道声部在引擎里居中进左右两声道，
     等效于立体声件的 -18.0（= combat_fx 层目标；BS.1770 的 z 是各声道能量求和）。
  2. 环境音层（`tools/music/ambience.py`）：交付件应落在 -30~-26 LUFS，
     实测旧交付低到 -35（生成器已更新目标但没重跑）。目标逐层取 ambience.LAYERS
     的 `target`；`battle_crowd` 不在该表，按 -28.0。

用法（Windows）：
  <PY> tools/sfx/normalize_delivery.py --check     # 只量测判定（CI 可用）
  <PY> tools/sfx/normalize_delivery.py --apply     # 应用增益并写回 PCM16

纪律：只做**线性增益**（不动时长/采样率/声道/循环相位），因此 WAV 循环接缝
与 MusicDirector 的 loop 数学不受影响。真峰值超过 -1.0 dBFS 时按峰值回退，
并打印"未达目标"的缺口（宁可稍轻，不削波）。
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np
import soundfile as sf

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "music"))

from musiclib import loudness                     # noqa: E402
from sfxlib import post                           # noqa: E402
import ambience as AMB                            # noqa: E402

SFX_DIR = REPO / "stick-world" / "assets" / "audio" / "sfx"
AMB_DIR = REPO / "stick-world" / "assets" / "audio" / "ambience"

## 战斗补充批（单声道空间化件）：L_evt 目标 -21.0 = 立体声 -18.0 的等效声能
BATTLE_PREFIXES = ("arrow_hit_", "weapon_bow_fire_", "weapon_pick_hit_")
MONO_L_EVT_TARGET = -21.0
## battle_crowd 由 tools/ai/gen_sfx.py 产出（单声道，MusicDirector loop 数学要求）：
## -28 LUFS 的**立体声等效**在单声道文件上量出来就是 -31.0（BS.1770 的 z 是
## 各声道能量求和；单声道缺一条声道 → 数值低 3.01dB，播放时居中进左右两声道）。
AMB_EXTRA = {"battle_crowd": -31.0}
## 判定容差（dB）
TOL = 0.5
## 写回时的真峰值上限（给 PCM16 量化与后续叠加留余量）
TP_CEILING = -1.0


def _targets() -> list[tuple[Path, float, str]]:
    """[(路径, 目标值, 口径)]；口径 ∈ {"l_evt", "lufs"}。"""
    out: list[tuple[Path, float, str]] = []
    for p in sorted(SFX_DIR.glob("*.wav")):
        if p.name.startswith(BATTLE_PREFIXES):
            out.append((p, MONO_L_EVT_TARGET, "l_evt"))
    targets = {name: float(spec["target"]) for name, spec in AMB.LAYERS.items()}
    targets.update(AMB_EXTRA)
    for name, target in targets.items():
        p = AMB_DIR / ("%s.wav" % name)
        if p.exists():
            out.append((p, target, "lufs"))
    return out


def _measure(x: np.ndarray, fs: int, mode: str) -> float:
    if mode == "l_evt":
        return post.event_lufs(x, fs)
    return loudness.integrated_lufs(x, fs)


def main() -> int:
    ap = argparse.ArgumentParser(description="交付件响度补正（线性增益）")
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--check", action="store_true", help="只量测并判定")
    g.add_argument("--apply", action="store_true", help="应用增益并写回")
    args = ap.parse_args()

    rows = []
    bad = 0
    for path, target, mode in _targets():
        x, fs = sf.read(str(path), always_2d=True, dtype="float64")
        cur = _measure(x, fs, mode)
        gain_db = target - cur
        peak = loudness.sample_peak_dbfs(x)
        # 峰值守卫：加到目标会越顶则回退，缺口如实打印
        cap_db = TP_CEILING - peak
        applied = min(gain_db, cap_db)
        capped = applied < gain_db - 1e-6
        if abs(cur - target) > TOL:
            bad += 1
        if args.apply and abs(applied) > 0.005:
            y = x * (10.0 ** (applied / 20.0))
            # 写回保持原采样率/声道，PCM_16（与交付格式一致）
            sf.write(str(path), y.astype(np.float32), fs, subtype="PCM_16")
        rows.append((path.name, mode, cur, target, gain_db, applied, capped))

    print(f"{'file':28} {'口径':6} {'实测':>8} {'目标':>7} {'需增益':>7} {'实加':>7}  备注")
    for name, mode, cur, target, gain_db, applied, capped in rows:
        note = "峰值上限回退" if capped else ("OK" if abs(cur - target) <= TOL else "超差")
        print(f"{name:28} {mode:6} {cur:8.2f} {target:7.1f} {gain_db:+7.2f} "
              f"{applied:+7.2f}  {note}")
    print(f"\n{len(rows)} 件；超差 {bad} 件（容差 ±{TOL}dB）")
    if args.apply:
        print("已写回（线性增益，格式/时长/循环相位不变）")
    return 0 if bad == 0 else 1


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    raise SystemExit(main())

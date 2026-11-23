# -*- coding: utf-8 -*-
"""程序化音效合成 —— numpy 直接合成 WAV（零音频资产依赖）。

覆盖 AudioManager.SFX_EVENTS 约定的全部事件 + Demo 新增（采集/获得/目标完成）。
设计原则：短（0.05-0.6s）、软包络（5ms attack + 指数衰减）、轻失谐去"电脑感"。
用法：
  python gen_sfx.py [sfx输出目录 assets/audio/sfx] [环境音输出目录 assets/audio/ambience]
  （gen_all 生成鸟鸣/雨声等自研件；gen_battle 生成战斗批次——放弦/镐击/箭命中
   与战场人群声场 battle_crowd，见各生成函数头注。全部自研合成，零外部素材。）
  注意：本脚本只保证"声音内容"，**不保证交付响度**。战斗批次（单声道空间化件）
  跑完须执行 `python tools/sfx/normalize_delivery.py --apply`，把它们归一到
  单声道 L_evt -21.0（= combat_fx 层立体声 -18.0 的等效声能）；判定用 --check。
"""
import os
import sys
import wave

import numpy as np

SR = 44100
TAU = 2.0 * np.pi


def _env(n, attack=0.005, decay=None):
    """attack 线性 + 指数衰减包络"""
    t = np.arange(n) / SR
    a = np.clip(t / max(attack, 1e-4), 0, 1)
    d = np.exp(-t / (decay if decay else n / SR / 4.0))
    return a * d


def _tone(freq, dur, vol=0.5, detune=0.004, decay=None):
    n = int(SR * dur)
    t = np.arange(n) / SR
    w = (np.sin(2 * np.pi * freq * (1 + detune) * t)
         + 0.35 * np.sin(2 * np.pi * freq * (1 - detune) * t)
         + 0.12 * np.sin(2 * np.pi * freq * 2.01 * t))
    return w * _env(n, decay=decay) * vol


def _noise(dur, vol=0.4, lp=None):
    n = int(SR * dur)
    w = np.random.default_rng(7).normal(0, 1, n)
    if lp:  # 简易低通：滑动平均
        k = max(1, int(SR / lp))
        w = np.convolve(w, np.ones(k) / k, mode="same")
    return w * _env(n, attack=0.001) * vol


def _save(path, data):
    data = np.clip(data, -0.95, 0.95)
    pcm = (data * 32767).astype(np.int16)
    with wave.open(path, "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(SR)
        f.writeframes(pcm.tobytes())
    print("[sfx]", os.path.basename(path), "%.2fs" % (len(data) / SR))


def _chirp(f0, f1, dur, vol, fm_depth=0.05, fm_rate=30.0, bright=0.4, seed=0):
    """单音节鸟啾：指数频率轨迹（真鸟滑音多为指数型）+ 喉部 FM 颤动
    + 一次泛音（鸣管谐波）+ 呼吸气声，钟形音节包络。"""
    n = int(SR * dur)
    t = np.arange(n) / SR
    freq = f0 * (f1 / f0) ** (t / dur)
    vib = 1.0 + fm_depth * np.sin(2 * np.pi * fm_rate * t)
    phase = 2 * np.pi * np.cumsum(freq * vib) / SR
    tone = np.sin(phase) + bright * 0.35 * np.sin(2 * phase)
    rng = np.random.default_rng(seed)
    k = max(1, int(SR / 6000))  # 6kHz 低通气声
    breath = np.convolve(rng.normal(0, 1, n), np.ones(k) / k, mode="same") * 0.22
    env = np.sin(np.pi * t / dur) ** 1.5
    return (tone * 0.8 + breath) * env * vol


def _phrase(syls, gap=0.06):
    """音节序列拼装：[(f0, f1, dur, vol, kwargs...), ...] 交替静默"""
    parts = []
    for s in syls:
        parts.append(_chirp(*s[:4], **(s[4] if len(s) > 4 else {})))
        parts.append(np.zeros(int(SR * gap)))
    return np.concatenate(parts)


def _rain_loop(dur, vol):
    """分层雨声无缝循环（FFT 域滤波天然周期化，重跑零 seam）：
    远雨垫(brown) + 沙沙(pink 带通) + 细雨嘶(高通) + 稀疏大雨滴瞬态
    + 慢强度起伏（周期取循环整数分频保无缝）。"""
    n = int(SR * dur)
    freqs = np.fft.rfftfreq(n, 1 / SR)
    rng = np.random.default_rng(11)

    def _shaped_noise(resp):
        """白噪 → rfft 乘频响 → irfft：循环卷积，结果首尾无缝"""
        white = rng.normal(0, 1, n)
        return np.fft.irfft(np.fft.rfft(white) * resp, n)

    def _band(lo, hi, tilt):
        resp = np.zeros_like(freqs)
        m = (freqs >= lo) & (freqs <= hi)
        resp[m] = (freqs[m] / hi) ** tilt
        return resp

    bed = _shaped_noise(_band(20, 400, -1.5))       # 远雨垫（brown 质感轰鸣）
    hiss = _shaped_noise(_band(200, 2400, -0.6))    # 密雨沙沙（pink 带通）
    fine = _shaped_noise(_band(2500, 9000, 0.3))    # 细雨嘶（轻高频）
    # 稀疏大雨滴："啪嗒"瞬态（2-8ms 噪声脉冲 ×30ms 指数衰减），避开首尾 0.15s
    drops = np.zeros(n)
    for _ in range(int(dur * 7)):
        pos = rng.integers(int(0.15 * SR), n - int(0.15 * SR))
        m = rng.integers(int(0.002 * SR), int(0.008 * SR))
        drop = rng.normal(0, 1, m) * np.exp(-np.arange(m) / (0.03 * SR))
        drops[pos:pos + m] += drop * rng.uniform(0.5, 1.0)
    k = max(1, int(SR / 3000))
    drops = np.convolve(drops, np.ones(k) / k, mode="same")
    # 慢呼吸起伏：每循环 2 个周期（整数分频保无缝）
    lfo = 1.0 + 0.15 * np.sin(2 * np.pi * 2 * np.arange(n) / n)
    out = (0.55 * bed / (np.max(np.abs(bed)) + 1e-6)
           + 1.0 * hiss / (np.max(np.abs(hiss)) + 1e-6)
           + 0.30 * fine / (np.max(np.abs(fine)) + 1e-6)
           + 0.55 * drops / (np.max(np.abs(drops)) + 1e-6)) * lfo
    return out / (np.max(np.abs(out)) + 1e-6) * vol


# ════════════════════════════ 战斗音频批次（自研合成） ════════════════════════════
#
# 本节产出四组战斗音频（docs/技术/音频/音效触发规范.md §12 / 素材替换清单）：
#   weapon_bow_fire_a/b   放弦音（替换借 swoosh 风声）
#   weapon_pick_hit_a/b/c 镐击/挖掘音（替换借 harvest_hit 石击）
#   arrow_hit_a/b/c       箭矢命中/插地（事件键 arrow_hit，调用点待接线）
#   ambience/battle_crowd 战场人群声场无缝 loop（MusicDirector 战斗氛围层）
#
# 共同纪律：
# - 全部 numpy 合成，零外部素材（自研，无许可义务）；固定 seed，重跑同字节。
# - 交付 44.1kHz / 单声道 / PCM16：战斗三键是 spatial 事件（触发规范 §5.2 单声道
#   强制），battle_crowd 须单声道——MusicDirector 的 loop 数学（loop_end=字节数/2）
#   只对单声道恰好等于帧数；立体声件播到数据末尾会整段停住（tests/dev/
#   audio_loop_probe.gd 实测），单声道件循环无缝回绕。
# - 人群声场的无缝循环靠"循环卷积"：垫底噪声在 FFT 域滤波（rfft→乘频响→irfft，
#   天然周期化），离散事件进圆形缓冲（越界回卷），任何成分都不破坏周期性。


def _band_resp(n, lo, hi, tilt=0.0, edge_oct=0.4):
    """循环长度 n 的带通频响（log2 频轴上的 raised-cosine 边缘）。
    tilt>0 高频翘、<0 高频坠（pink/brown 质感）。"""
    freqs = np.fft.rfftfreq(n, 1 / SR)
    lf = np.log2(np.maximum(freqs, 1e-6))
    lo_c, hi_c, w = np.log2(lo), np.log2(hi), edge_oct
    up = np.clip((lf - (lo_c - w)) / w, 0.0, 1.0)
    dn = np.clip(((hi_c + w) - lf) / w, 0.0, 1.0)
    resp = 0.5 - 0.5 * np.cos(np.pi * up)          # 上升沿余弦滚降
    resp = resp * (0.5 - 0.5 * np.cos(np.pi * dn))  # 下降沿
    resp[freqs < 15.0] = 0.0                        # 掐直流与次声
    if tilt != 0.0:
        resp = resp * np.power(np.maximum(freqs, 1.0) / hi, tilt)
    return resp


def _circ_noise(n, resp, rng):
    """白噪 → rfft 乘频响 → irfft：循环卷积，结果首尾天然无缝。归一到峰 1。"""
    x = np.fft.irfft(np.fft.rfft(rng.normal(0, 1, n)) * resp, n)
    return x / (np.max(np.abs(x)) + 1e-12)


def _circ_add(buf, pos, sig):
    """圆形缓冲叠加（事件尾部越过循环末尾时回卷到开头）——保证 loop 无缝。"""
    n = buf.size
    pos = int(pos) % n
    end = pos + sig.size
    if end <= n:
        buf[pos:end] += sig
    else:
        k = n - pos
        buf[pos:] += sig[:k]
        buf[: end - n] += sig[k:]


def _dec(n, tau):
    """指数衰减包络（tau 秒）。"""
    return np.exp(-np.arange(n) / (tau * SR))


def _att(x, a_s):
    """起音整形：前 a_s 秒线性升（去'咔哒'起振感），其余原样。"""
    n = max(1, int(a_s * SR))
    out = x.copy()
    out[:n] = out[:n] * (np.arange(n) / n)
    return out


def _noise_burst(dur, lo, hi, rng, tilt=0.0, tau=0.02, edge_oct=0.4):
    """带通噪声瞬态（短促，指数衰减）。"""
    n = int(SR * dur)
    x = _circ_noise(n, _band_resp(n, lo, hi, tilt, edge_oct), rng)
    return x * _dec(n, tau)


def _ring(partials, dur, rng, glide=0.0):
    """非谐模态环：partials = [(频率, 振幅, tau), ...]。
    glide<0 时频率随时间下滑（张力释放的放弦感），相位用 cumsum 积分。"""
    n = int(SR * dur)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for f, a, tau in partials:
        if abs(glide) > 1e-9:
            fi = f * (1.0 + glide * t / dur)
            ph = TAU * np.cumsum(fi) / SR
        else:
            ph = TAU * f * t
        out += a * np.sin(ph + rng.uniform(0.0, TAU)) * np.exp(-t / (tau * SR))
    return out


def _norm_peak(x, peak):
    return x / (np.max(np.abs(x)) + 1e-12) * peak


def _norm_rms(x, target_rms, peak_cap=0.85):
    """按整段 RMS 归一（响度口径，与在役件家族对齐），峰值超 cap 则回退峰归一。
    本包短瞬态的响度感跟整段均方走（峰值归一会把密集击打件放得比在役件响
    2.5~4 倍——在役基线：swoosh rms≈0.07 / clang≈0.084 / harvest_hit≈0.047）。"""
    scale = target_rms / (np.sqrt(np.mean(x ** 2)) + 1e-12)
    peak = np.max(np.abs(x)) + 1e-12
    if peak * scale > peak_cap:
        scale = peak_cap / peak
    return x * scale


def _mix(buf, sig):
    """把成分 sig 前对齐加进主缓冲 buf（sig 更长则截尾），返回 buf。
    各成分时长不同，直接 += 会广播失败。"""
    m = min(buf.size, sig.size)
    buf[:m] += sig[:m]
    return buf


# ────────────────────────── 战场人群声场 battle_crowd ──────────────────────────

def _battle_crowd(dur, vol):
    """战场人群声场无缝 loop（低响度铺底，随规模档位再由 MusicDirector 缩放）。

    四层成分（全部周期化，首尾零接缝）：
      人群低语垫 —— 多窄带'咕哝'（带内随机慢包络，人声嘈杂的质感而非风声）
      甲片嘈杂   —— 1.6-3.6kHz 噪声 × 尖刺包络（装备摩擦的细碎闪点）
      兵器叮当   —— 稀疏非谐金属模态（近处亮/远处暗两档），圆形缓冲随机散布
      远处闷响   —— 60-110Hz 低频钝击 + 低通推挤（大动作的体感）
    整体再乘"3 个周期/loop"的慢呼吸起伏（整数分频保无缝）。
    """
    n = int(SR * dur)
    rng = np.random.default_rng(20261121)

    # 1) 人群低语垫：三条人声带各配独立的慢随机包络（abs 噪声→FFT 低通平滑，
    #    全程循环卷积不破坏周期性），叠加后是"一片人声嘈杂"而不是风声
    murmur = np.zeros(n)
    for lo, hi, amp, am_cut in [(230.0, 560.0, 1.00, 0.45),
                                (470.0, 950.0, 0.66, 0.60),
                                (820.0, 1500.0, 0.40, 0.80)]:
        band = _circ_noise(n, _band_resp(n, lo, hi, -0.3), rng)
        am = np.abs(rng.normal(0, 1, n))
        spec = np.fft.rfft(am) * np.exp(-0.5 * (np.fft.rfftfreq(n, 1 / SR) / am_cut) ** 2)
        am = np.fft.irfft(spec, n)
        am = am / (np.max(np.abs(am)) + 1e-12)
        murmur += amp * band * (0.35 + 0.65 * am)
    out = 0.85 * murmur

    # 底部体感：人群移动/大地的低频 rumble（brown 质感）
    out += 0.55 * _circ_noise(n, _band_resp(n, 40.0, 190.0, -1.2), rng)

    # 2) 甲片嘈杂：细碎金属闪点（尖刺包络 = |噪声|^3 → 30ms 循环低通平滑）
    clatter = _circ_noise(n, _band_resp(n, 1600.0, 3600.0, 0.2), rng)
    spike = np.abs(rng.normal(0, 1, n)) ** 3.0
    spec = np.fft.rfft(spike) * np.exp(-0.5 * (np.fft.rfftfreq(n, 1 / SR) / 50.0) ** 2)
    spike = np.fft.irfft(spec, n)
    spike = spike / (np.max(np.abs(spike)) + 1e-12)
    out += 0.30 * clatter * spike

    # 3) 兵器叮当：稀疏金属模态（圆缓冲散布；近档亮而清、远档暗而闷）
    for _ in range(int(dur / 1.6)):
        near = bool(rng.random() < 0.45)
        f0 = rng.uniform(1350.0, 2600.0) if near else rng.uniform(700.0, 1200.0)
        ratios = [1.0, 1.73, 2.44, 3.21]
        tau0 = rng.uniform(0.05, 0.11)
        partials = [(f0 * r, a, tau0 / k)
                    for k, (r, a) in enumerate(
                        zip(ratios, [1.0, 0.5, 0.28, 0.15]), start=1)]
        clink = _ring(partials, 0.5, rng)
        if not near:  # 远档：低通到 1.2k 去亮感 + 整体更轻
            spec = np.fft.rfft(clink)
            spec *= 1.0 / (1.0 + (np.fft.rfftfreq(clink.size, 1 / SR) / 1200.0) ** 2)
            clink = np.fft.irfft(spec, clink.size)
        _circ_add(out, rng.integers(0, n), _att(clink, 0.002)
                  * rng.uniform(0.05, 0.13 if near else 0.09))

    # 4) 远处闷响：低频钝击（60-110Hz 模态 + 低通噪声推挤），稀疏、很轻
    for _ in range(max(2, int(dur / 6.0))):
        n_th = int(SR * 0.5)
        thud = _ring([(rng.uniform(60.0, 110.0), 1.0, 0.10)], 0.5, rng, glide=-0.3)
        thud = thud + 0.5 * _circ_noise(n_th, _band_resp(n_th, 60.0, 260.0, -0.8), rng) \
            * _dec(n_th, 0.09)
        _circ_add(out, rng.integers(0, n), _att(thud, 0.004) * rng.uniform(0.08, 0.16))

    # 人群冲涌：偶尔的人声浪（300-900Hz 短涌包络，1.5-3s），战斗节奏的"波"感
    for _ in range(max(2, int(dur / 9.0))):
        n_sw = int(SR * rng.uniform(1.5, 3.0))
        swell = _circ_noise(n_sw, _band_resp(n_sw, 300.0, 900.0, -0.2), rng)
        swell = swell * np.sin(np.pi * np.arange(n_sw) / n_sw) ** 2
        _circ_add(out, rng.integers(0, n), swell * rng.uniform(0.18, 0.30))

    # 慢呼吸起伏：每循环整数 3 个周期（周期化保无缝）
    out *= 1.0 + 0.12 * np.sin(TAU * 3.0 * np.arange(n) / n + 0.7)
    out -= np.mean(out)                     # 去直流
    return _norm_rms(out, vol)


# ────────────────────────── 放弦音 weapon_bow_fire ──────────────────────────

def _bow_twang(f0, bright_lo, bright_hi, vol, seed):
    """弓放弦：张力释放的'绷'——谐波堆随时间下滑（弦回弹）+ 放弦噪声瞬态
    （'呲'）+ 弓臂低频回弹 + 搭弦点的极短接触粒。f0/噪声带分变体：
    a=重弓低弦（215Hz 起，暗），b=轻弓紧弦（300Hz 起，亮）。"""
    rng = np.random.default_rng(seed)
    dur = 0.32
    out = np.zeros(int(SR * dur))
    # 弦谐波堆：k=1..7，幅度 ~1/k^1.3，高次谐波衰减更快；整体频率下滑 5%（松弦）
    partials = []
    for k in range(1, 8):
        partials.append((f0 * k * (1.0 + 0.0006 * k * k),   # 轻微非谐（弦刚度）
                         (1.0 / k ** 1.3) * np.exp(-0.18 * (k - 1)),
                         0.16 / (1.0 + 0.22 * (k - 1))))
    _mix(out, _ring(partials, dur, rng, glide=-0.05))
    # 放弦瞬态：指/撒放器离开弦的'呲'
    _mix(out, 0.55 * _noise_burst(0.055, bright_lo, bright_hi, rng, tau=0.013))
    # 弓臂回弹：低频体（180-420Hz 带通闷推）
    _mix(out, 0.40 * _noise_burst(0.08, 180.0, 420.0, rng, tau=0.03))
    # 搭弦点接触粒：2.5ms 极短高频 click
    _mix(out, 0.30 * _noise_burst(0.004, 2500.0, 6000.0, rng, tau=0.003, edge_oct=0.6))
    return _att(_norm_rms(out, vol), 0.002)


# ────────────────────────── 镐击音 weapon_pick_hit ──────────────────────────

def _pick_hit(flavor, vol, seed):
    """镐击/挖掘：接触 click + 石头模态环 + 碎屑噪声，三变体三材质：
    a=清脆石 ting（亮环 1.5k 起）；b=钝撞（暗环 0.7k 起 + 低频体）；
    c=碎裂（主击 + 两次微瞬态 + 持续碎屑簌簌）。"""
    rng = np.random.default_rng(seed)
    if flavor == "a":      # 清脆：矿脉被敲下一角
        dur = 0.18
        out = np.zeros(int(SR * dur))
        _mix(out, 0.5 * _noise_burst(0.003, 2500.0, 6000.0, rng, tau=0.003, edge_oct=0.6))
        _mix(out, _ring([(1520.0, 1.0, 0.050), (2410.0, 0.5, 0.035), (3320.0, 0.26, 0.022)],
                        dur, rng))
        _mix(out, 0.25 * _noise_burst(0.09, 900.0, 4000.0, rng, tilt=-0.3, tau=0.03))
    elif flavor == "b":    # 钝撞：镐尖砸进岩面
        dur = 0.20
        out = np.zeros(int(SR * dur))
        _mix(out, 0.6 * _noise_burst(0.004, 400.0, 1500.0, rng, tau=0.005))
        _mix(out, _ring([(690.0, 1.0, 0.060), (1080.0, 0.45, 0.040), (1610.0, 0.2, 0.025)],
                        dur, rng))
        _mix(out, 0.7 * _ring([(170.0, 1.0, 0.050)], dur, rng, glide=-0.25))
        _mix(out, 0.30 * _noise_burst(0.08, 500.0, 2500.0, rng, tau=0.028))
    else:                  # c 碎裂：一次动作里岩面崩落
        dur = 0.22
        out = np.zeros(int(SR * dur))
        _mix(out, 0.6 * _noise_burst(0.003, 1800.0, 5000.0, rng, tau=0.004, edge_oct=0.6))
        _mix(out, _ring([(1180.0, 1.0, 0.055), (1890.0, 0.4, 0.032)], dur, rng))
        # 两次微瞬态（16/40ms，递减）
        for dt, amp in [(0.016, 0.45), (0.040, 0.28)]:
            seg = _noise_burst(0.006, 1200.0, 4200.0, rng, tau=0.005)
            pos = int(dt * SR)
            seg = seg[:out.size - pos]
            out[pos:pos + seg.size] += amp * seg
        # 碎屑簌簌：尖刺包络的宽带噪声尾
        crumble = _noise_burst(0.13, 700.0, 3500.0, rng, tau=0.05)
        spike = np.abs(rng.normal(0, 1, crumble.size)) ** 2.0
        seg = crumble * spike / (np.max(spike) + 1e-12)
        pos = int(0.02 * SR)
        seg = seg[:out.size - pos]
        out[pos:pos + seg.size] += 0.35 * seg
    return _att(_norm_rms(out, vol), 0.0015)


# ────────────────────────── 箭矢命中 arrow_hit ──────────────────────────

def _arrow_hit(flavor, vol, seed):
    """箭矢命中/插地三变体（触发点按命中面挑池内变体，池随机先兜底）：
    a=插地 tock（短促'哆' + 一次轻回弹）；b=命中甲/身体的低闷响；
    c=入木 thock（闷而短）。全为无音高瞬态，不受三音禁忌约束。"""
    rng = np.random.default_rng(seed)
    if flavor == "a":      # 插地：硬面 tock + 回弹
        dur = 0.18
        out = np.zeros(int(SR * dur))
        _mix(out, 0.55 * _noise_burst(0.002, 2000.0, 5500.0, rng, tau=0.002, edge_oct=0.6))
        _mix(out, _ring([(880.0, 1.0, 0.050), (1340.0, 0.4, 0.030)], dur, rng))
        _mix(out, 0.5 * _ring([(300.0, 1.0, 0.070)], dur, rng, glide=-0.2))
        # 26ms 后一次更轻的回弹（箭杆余振）
        bounce = 0.35 * (_ring([(880.0, 1.0, 0.04), (1340.0, 0.35, 0.025)], 0.09, rng)
                         + 0.4 * _ring([(300.0, 1.0, 0.05)], 0.09, rng))
        pos = int(0.026 * SR)
        bounce = bounce[:out.size - pos]
        out[pos:pos + bounce.size] += bounce
        _mix(out, 0.2 * _noise_burst(0.05, 600.0, 2500.0, rng, tau=0.02))
    elif flavor == "b":    # 命中甲片/身体：低闷 + 布料摩擦
        dur = 0.20
        out = np.zeros(int(SR * dur))
        _mix(out, 0.6 * _noise_burst(0.008, 800.0, 3000.0, rng, tau=0.006))
        _mix(out, _ring([(210.0, 1.0, 0.080), (340.0, 0.5, 0.050)], dur, rng))
        _mix(out, 0.4 * _noise_burst(0.09, 400.0, 1800.0, rng, tilt=-0.4, tau=0.035))
    else:                  # c 入木：闷 thock，短
        dur = 0.16
        out = np.zeros(int(SR * dur))
        _mix(out, 0.5 * _noise_burst(0.003, 1000.0, 3200.0, rng, tau=0.003))
        _mix(out, _ring([(520.0, 1.0, 0.070), (980.0, 0.35, 0.035)], dur, rng))
        _mix(out, 0.35 * _noise_burst(0.07, 250.0, 1200.0, rng, tau=0.03))
    return _att(_norm_rms(out, vol), 0.001)


def gen_battle(sfx_dir, ambience_dir):
    """战斗音频批次入口：放弦×2 / 镐击×3 / 箭命中×3 → sfx_dir；
    战场人群声场 → ambience_dir（MusicDirector 按名探测 battle_crowd.wav）。"""
    os.makedirs(sfx_dir, exist_ok=True)
    os.makedirs(ambience_dir, exist_ok=True)
    # 放弦：a=重弓低弦（暗）、b=轻弓紧弦（亮）；峰值 0.78（combat_fx 档）
    _save(os.path.join(sfx_dir, "weapon_bow_fire_a.wav"), _bow_twang(215, 1000, 2800, 0.075, 31))
    _save(os.path.join(sfx_dir, "weapon_bow_fire_b.wav"), _bow_twang(300, 1300, 3400, 0.075, 32))
    # 镐击三变体：清脆 / 钝撞 / 碎裂
    _save(os.path.join(sfx_dir, "weapon_pick_hit_a.wav"), _pick_hit("a", 0.070, 41))
    _save(os.path.join(sfx_dir, "weapon_pick_hit_b.wav"), _pick_hit("b", 0.070, 42))
    _save(os.path.join(sfx_dir, "weapon_pick_hit_c.wav"), _pick_hit("c", 0.070, 43))
    # 箭命中三变体：插地 / 命中甲身 / 入木
    _save(os.path.join(sfx_dir, "arrow_hit_a.wav"), _arrow_hit("a", 0.075, 51))
    _save(os.path.join(sfx_dir, "arrow_hit_b.wav"), _arrow_hit("b", 0.075, 52))
    _save(os.path.join(sfx_dir, "arrow_hit_c.wav"), _arrow_hit("c", 0.075, 53))
    # 战场人群声场：48s 无缝 loop，低响度铺底（rms 0.03≈wind_calm 档；规模档由
    # MusicDirector 按 0.15/0.24/0.34 线性缩放，三档都落在环境层家族的响度带内）
    _save(os.path.join(ambience_dir, "battle_crowd.wav"), _battle_crowd(48.0, 0.030))


def gen_all(out_dir):
    """本脚本只合成仍由程序生成的音效；下列事件已换成 Terraria 提取件
    （tools/ai/extract_terraria_sfx.py，见 docs/项目/素材替换清单.md），
    此处不再生成，避免重跑覆盖：
      ui_click / ui_confirm / game_started / build_complete / harvest_hit_{a,b,c}
      / harvest_wood / harvest_gain / quest_done / ui_hover / unit_hurt / game_saved
      / battle_started / battle_ended_win / battle_ended_lose
    """
    os.makedirs(out_dir, exist_ok=True)
    # 天空生命感：远处鸟啁啾三变体（音节拟真：指数滑音+FM 颤音+气声）
    # a=柳莺式上行音节×3；b=雀式单音节快速颤音；c=斑鸠式低频双音"咕-咕"
    _save(os.path.join(out_dir, "bird_chirp_a.wav"),
          _phrase([(2600, 3300, 0.09, 0.15, {"fm_rate": 24.0}),
                   (2700, 3400, 0.09, 0.14, {"fm_rate": 24.0}),
                   (2800, 3500, 0.11, 0.13, {"fm_rate": 24.0})], gap=0.11))
    _save(os.path.join(out_dir, "bird_chirp_b.wav"),
          _phrase([(3400, 2800, 0.28, 0.15, {"fm_depth": 0.10, "fm_rate": 34.0}),
                   (3500, 2900, 0.22, 0.12, {"fm_depth": 0.10, "fm_rate": 34.0})],
                  gap=0.14))
    _save(os.path.join(out_dir, "bird_chirp_c.wav"),
          _phrase([(900, 640, 0.20, 0.16, {"fm_rate": 14.0, "bright": 0.2}),
                   (860, 600, 0.26, 0.13, {"fm_rate": 14.0, "bright": 0.2})],
                  gap=0.16))
    # 天气层：雨声 4s 无缝循环（分层雨声：垫/沙沙/细雨/雨滴瞬态）
    _save(os.path.join(out_dir, "rain_loop.wav"), _rain_loop(4.0, 0.38))


if __name__ == "__main__":
    sfx_out = sys.argv[1] if len(sys.argv) > 1 else "assets/audio/sfx"
    amb_out = sys.argv[2] if len(sys.argv) > 2 else "assets/audio/ambience"
    gen_all(sfx_out)          # 鸟鸣×3 + 雨声（自研件，同 seed 同字节）
    gen_battle(sfx_out, amb_out)   # 战斗批次：放弦/镐击/箭命中 + battle_crowd 声场

/* 图标——三渲二管线的成品（assets/icons/<母题中文名>_64.png）按需加载并缓存；缺图回退矢量占位。

   - 加载器可注入：Web 端注入 new Image()（dom.ts），小游戏端注入 wx.createImage()。
     没有注入器时一律当缺图——框架内核因此不认识 document，Node 里也能跑。
   - 查找顺序：已加载的 PNG → 注册的同名矢量图（演示与临时补位用）→ 通用占位
     （手绘方框里写母题名首字，与正片"缺图自动回退单字占位/色块，不硬凑"同口径）。
   - 加载失败记为 missing，不再重试：404 不会因为多画几帧就变好。
   - 深色底上的浅色边：成品的墨线是为亮底画的，摆到黑玻璃上就没了轮廓，深色图标（炭、暗面）会沉底。
     所以第一次画之前先在离屏画布上给图标垫一圈浅色剪影边，合成一张新图缓存——一枚图标只合成一次，
     画的时候仍是一次 drawImage。离屏画布工厂由平台注入；拿不到就画原图。 */

import { COLOR } from "@/render/tokens";
import { assetUrl } from "@/render/fonts";
import { Rect } from "../core/types";
import { drawGlyph, type GlyphName } from "./glyphs";
import { sketchPath } from "./sketch";
import { drawText } from "./text";

type Ctx = CanvasRenderingContext2D;

/** 平台给的图片对象；只要求能喂给 drawImage */
export type IconImage = CanvasImageSource;
/** 加载器：发起加载，结果通过 done 回告；同步拿不到对象就返回 null */
export type IconLoader = (src: string, done: (ok: boolean) => void) => IconImage | null;
/** 矢量图标：以 (cx, cy) 为中心、r 为外接半径画 */
export type VectorIcon = (ctx: Ctx, cx: number, cy: number, r: number, seed: number) => void;
/** 离屏画布：canvas 拿去 drawImage，ctx 拿去画 */
export interface IconCanvas {
  canvas: IconImage;
  ctx: Ctx;
}
/** 离屏画布工厂（给图标垫边用）：平台拿不到就返回 null */
export type IconCanvasFactory = (w: number, h: number) => IconCanvas | null;

type Status = "loading" | "ok" | "missing";
interface IconEntry {
  status: Status;
  img?: IconImage;
  /** 垫了浅色边的合成图；undefined＝还没合成，null＝合成不了（平台没给离屏画布）——两种都画原图 */
  sprite?: IconImage | null;
  /** 合成图四边比原图多出的比例：画的时候矩形按它外扩，原图才落回原位 */
  pad?: number;
}

/** 浅色边的颜色与粗细。粗细占原图边长的比例，与成品墨线同档；
    比两倍边宽还窄的缝会被边搭上（弓弦与弓臂之间那道细缝），再宽的缝只是多一圈浅色内沿 */
const RIM_COLOR = "rgba(240, 236, 226, 0.6)";
export const RIM_RATIO = 0.03;

const cache = new Map<string, IconEntry>();
const vector = new Map<string, VectorIcon>();
let loader: IconLoader | null = null;
let makeCanvas: IconCanvasFactory | null = null;

/** 注入平台图片加载器（null＝关闭加载，全部走矢量回退） */
export function setIconLoader(l: IconLoader | null): void {
  loader = l;
  cache.clear();
}

/** 注入离屏画布工厂（null＝不垫边，画原图）。换了工厂就清缓存：合成图是照旧工厂造的 */
export function setIconCanvasFactory(f: IconCanvasFactory | null): void {
  makeCanvas = f;
  cache.clear();
}

/** 登记同名矢量图：PNG 缺失时顶上 */
export function registerVectorIcon(name: string, draw: VectorIcon): void {
  vector.set(name, draw);
}

/** 微信包内图标用 ASCII 文件名：中文名做稳定哈希，scripts/build-wx.mjs 用同一算法拷文件。
    wx.createImage 对中文/百分号编码路径的兼容不稳，raw 名在开发者工具里也可能找不到；
    包内全用 ASCII 最稳。哈希走 UTF-16 code unit 的 FNV-1a，Node 与运行时逐位一致。 */
export function iconKey(name: string): string {
  let h = 2166136261 >>> 0;
  for (let i = 0; i < name.length; i++) {
    h ^= name.charCodeAt(i);
    h = Math.imul(h, 16777619) >>> 0;
  }
  return `i${h.toString(36)}`;
}

let asciiNames = false;

/** 微信包内资源用 ASCII 文件名；web 端保持中文名。须在启动装配前调用。 */
export function setAsciiIconNames(on: boolean): void {
  asciiNames = on;
  cache.clear();
}

export const iconUrl = (name: string): string =>
  assetUrl(`assets/icons/${asciiNames ? `${iconKey(name)}.png` : `${name}_64.png`}`);

/** 原图的像素尺寸：网页图片量 naturalWidth，平台给的图片对象量 width */
function sizeOf(img: IconImage): { w: number; h: number } {
  const im = img as { naturalWidth?: number; naturalHeight?: number; width?: number; height?: number };
  return { w: im.naturalWidth || im.width || 0, h: im.naturalHeight || im.height || 0 };
}

/** 给图标垫一圈浅色边，返回合成图与它的外扩比例；没有离屏画布或尺寸不对就返回 null。
    做法三步：剪影沿圆周描一圈（外扩的量＝边的粗细）→ 用 source-in 把画上去的全部染成边色 → 原图盖回正中。
    边的粗细取半像素的整数倍，合成图的边长才是整数，画回屏幕时原图不会被缩走样 */
function rimSprite(img: IconImage): { sprite: IconImage; pad: number } | null {
  const { w, h } = sizeOf(img);
  const make = makeCanvas;
  if (!make || !(w > 0) || !(h > 0)) return null;
  const rim = Math.max(1, Math.round((w * RIM_RATIO * 2)) / 2);
  const W = w + rim * 2;
  const H = h + rim * 2;
  const c = make(W, H);
  if (!c) return null;
  const ctx = c.ctx;
  try {
    // 相邻两份的间隙不到半个像素，并起来就是外扩一圈的轮廓
    const N = 16;
    for (let i = 0; i < N; i++) {
      const a = (i / N) * Math.PI * 2;
      ctx.drawImage(img, rim + Math.cos(a) * rim, rim + Math.sin(a) * rim, w, h);
    }
    ctx.globalCompositeOperation = "source-in";
    ctx.fillStyle = RIM_COLOR;
    ctx.fillRect(0, 0, W, H);
    ctx.globalCompositeOperation = "source-over";
    ctx.drawImage(img, rim, rim, w, h);
  } catch {
    return null;
  }
  return { sprite: c.canvas, pad: rim / w };
}

function load(name: string): IconEntry {
  const hit = cache.get(name);
  if (hit) return hit;
  const e: IconEntry = { status: "missing" };
  cache.set(name, e);
  const l = loader;
  if (l) {
    e.status = "loading";
    try {
      const img = l(iconUrl(name), ok => {
        e.status = ok ? "ok" : "missing";
      });
      if (img) e.img = img;
      else e.status = "missing";
    } catch {
      e.status = "missing";
    }
  }
  return e;
}

/** 还在加载中的图标个数（自检脚本等图标齐了再截图） */
export function pendingIcons(): number {
  let n = 0;
  for (const e of cache.values()) if (e.status === "loading") n++;
  return n;
}

/** 图标当前来源（测试与诊断用） */
export function iconStatus(name: string): Status | "vector" {
  const e = load(name);
  return e.status === "ok" ? "ok" : vector.has(name) ? "vector" : e.status;
}

/** 通用占位：手绘方框 + 母题名首字 */
function placeholder(ctx: Ctx, name: string, r: Rect, seed: number): void {
  sketchPath(ctx, r, seed, 5, 0.8);
  ctx.fillStyle = "rgba(255, 255, 255, 0.08)";
  ctx.fill();
  ctx.strokeStyle = COLOR.border;
  ctx.lineWidth = 1.3;
  ctx.stroke();
  drawText(ctx, Array.from(name)[0] ?? "?", r.x + r.w / 2, r.y + r.h / 2 + 0.5, { size: r.w * 0.52, color: COLOR.textDim, align: "center" });
}

/** 把图标画进矩形 r（等比拉伸填满；图标成品自带留白）。alpha＜1 时整体变淡（禁用态、关闭中的层） */
export function drawIcon(ctx: Ctx, name: string, r: Rect, seed: number, alpha = 1): void {
  const e = load(name);
  const fade = alpha < 1;
  if (fade) {
    ctx.save();
    ctx.globalAlpha *= alpha;
  }
  const cx = r.x + r.w / 2;
  const cy = r.y + r.h / 2;
  if (e.status === "ok" && e.img) {
    // 合成图在第一次画的时候才做：加载器可能同步回图，那时候 img 还没记到条目上
    if (e.sprite === undefined) {
      const s = rimSprite(e.img);
      if (s) {
        e.sprite = s.sprite;
        e.pad = s.pad;
      } else e.sprite = null;
    }
    if (e.sprite && e.pad) {
      // 合成图四边带着浅色边：矩形按比例外扩，原图才落回 r
      const dx = r.w * e.pad;
      const dy = r.h * e.pad;
      ctx.drawImage(e.sprite, r.x - dx, r.y - dy, r.w + dx * 2, r.h + dy * 2);
    } else ctx.drawImage(e.img, r.x, r.y, r.w, r.h);
  } else {
    const v = vector.get(name);
    if (v) v(ctx, cx, cy, r.w * 0.5, seed);
    else placeholder(ctx, name, r, seed);
  }
  if (fade) ctx.restore();
}

/** 矢量字形便捷入口：画在矩形正中，颜色与线宽跟字形库走 */
export function drawGlyphIn(ctx: Ctx, g: GlyphName, r: Rect, color: string, seed: number, fill = 0.5): void {
  drawGlyph(ctx, g, r.x + r.w / 2, r.y + r.h / 2, (Math.min(r.w, r.h) / 2) * fill, color, seed);
}

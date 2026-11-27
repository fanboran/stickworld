/* 图标——三渲二管线的成品（assets/icons/<母题中文名>_64.png）按需加载并缓存；缺图回退矢量占位。

   - 加载器可注入：Web 端注入 new Image()（dom.ts），小游戏端注入 wx.createImage()。
     没有注入器时一律当缺图——框架内核因此不认识 document，Node 里也能跑。
   - 查找顺序：已加载的 PNG → 注册的同名矢量图（演示与临时补位用）→ 通用占位
     （手绘方框里写母题名首字，与正片"缺图自动回退单字占位/色块，不硬凑"同口径）。
   - 加载失败记为 missing，不再重试：404 不会因为多画几帧就变好。 */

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

type Status = "loading" | "ok" | "missing";
interface IconEntry {
  status: Status;
  img?: IconImage;
}

const cache = new Map<string, IconEntry>();
const vector = new Map<string, VectorIcon>();
let loader: IconLoader | null = null;

/** 注入平台图片加载器（null＝关闭加载，全部走矢量回退） */
export function setIconLoader(l: IconLoader | null): void {
  loader = l;
  cache.clear();
}

/** 登记同名矢量图：PNG 缺失时顶上 */
export function registerVectorIcon(name: string, draw: VectorIcon): void {
  vector.set(name, draw);
}

export const iconUrl = (name: string): string => assetUrl(`assets/icons/${encodeURIComponent(name)}_64.png`);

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
    ctx.drawImage(e.img, r.x, r.y, r.w, r.h);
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

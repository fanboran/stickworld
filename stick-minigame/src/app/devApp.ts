/* 开发入口——只服务 Web 端调试：按 ?demo=<名> 挂载对应的演示页，不带参数时列出全部演示。
   演示页 = src 下任意子目录里以 .demo.ts 结尾的文件：默认导出 mount(root, opts)。
   名字 = 相对 src 的路径去掉 .demo（例：src/render/battle.demo.ts → ?demo=render/battle）。
   正式游戏入口（app/main.ts）另立，不走这里。 */

import { loadFonts } from "@/render/fonts";
import { FONT_FAMILY } from "@/render/tokens";

export interface DemoOpts {
  /** 舞台逻辑尺寸 */
  w: number;
  h: number;
  query: URLSearchParams;
  /** rAF 驱动：每帧回调（秒） */
  onFrame(fn: (dt: number, t: number) => void): void;
}

export interface DemoModule {
  mount(root: HTMLElement, opts: DemoOpts): void | Promise<void>;
}

const modules = import.meta.glob("../**/*.demo.ts") as Record<string, () => Promise<{ default: DemoModule }>>;

/** 演示名 = 文件相对 src 的路径去掉 .demo（"../render/battle.demo.ts" → "render/battle"）。
    与本文件同目录的演示，匹配键是 "./x.demo.ts"——同样归到 app/ 下 */
function demoName(file: string): string {
  return file.replace(/^\.\.\//, "").replace(/^\.\//, "app/").replace(/\.demo\.ts$/, "");
}

/** 按名字找演示文件：先按演示名精确匹配，再按末段匹配（?demo=smoke 能找到 app/smoke） */
function findDemo(name: string): string | undefined {
  const keys = Object.keys(modules);
  const exact = keys.find(k => demoName(k) === name);
  if (exact) return exact;
  const hits = keys.filter(k => demoName(k).endsWith(`/${name}`));
  return hits.length === 1 ? hits[0] : undefined;
}

async function main(): Promise<void> {
  const query = new URLSearchParams(location.search);
  const w = Number(query.get("w") ?? 390);
  const h = Number(query.get("h") ?? 844);
  const stage = document.getElementById("stage")!;
  stage.style.width = `${w}px`;
  stage.style.height = `${h}px`;

  await loadFonts();
  const name = query.get("demo");
  const names = Object.keys(modules).map(demoName).sort();
  const key = name ? findDemo(name) : undefined;
  if (key) {
    const mod = (await modules[key]()).default;
    const onFrame = (fn: (dt: number, t: number) => void): void => {
      let last = performance.now();
      const step = (now: number): void => {
        // 长任务阻塞后首帧的 rAF 时间戳可能早于 setup 时的 performance.now：负 dt 夹成 0，
        // 否则镜头与动画的指数趋近会算出 -Infinity，把场景毒成 NaN
        const dt = Math.max(0, Math.min(0.1, (now - last) / 1000));
        last = now;
        fn(dt, now / 1000);
        requestAnimationFrame(step);
      };
      requestAnimationFrame(step);
    };
    await mod.mount(stage, { w, h, query, onFrame });
    return;
  }
  // 目录页
  const box = document.createElement("div");
  box.style.cssText = `position:absolute;inset:0;padding:24px;color:#eef0f5;font:17px ${FONT_FAMILY.hand},sans-serif;box-sizing:border-box;overflow:auto;background:rgba(0,0,0,0.6)`;
  const title = document.createElement("div");
  title.textContent = name ? `没有这个演示：${name}` : "演示目录";
  title.style.cssText = `font-size:24px;margin-bottom:12px;color:#f2ad40`;
  box.appendChild(title);
  for (const n of names) {
    const a = document.createElement("div");
    a.textContent = `• ${n}`;
    a.style.cssText = "padding:6px 0;color:rgba(237,240,245,0.8)";
    a.onclick = () => {
      query.set("demo", n);
      location.search = query.toString();
    };
    box.appendChild(a);
  }
  stage.appendChild(box);
}

void main();

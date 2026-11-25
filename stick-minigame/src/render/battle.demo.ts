/* 战斗渲染演示页——用一份确定性剧本驱动 BattleScene（不依赖核心模拟层）。
   截图: node scripts/shot.mjs --demo render/battle --query "t=12" --size 390x844
   参数: form=field|camp|fortress|town  战形（默认 field）
         t=<秒>                         定格到某一时刻（不给就按真实时间循环播放）
         gate=<秒>                      要塞破门时刻（默认 19）
         zoom=<倍>                     指定缩放（镜头改为手动）
         debug=1                       左上角显示统计与每帧绘制耗时
         stress=1                      压力模式：把两军都挤进镜头里，量 60 人同屏的耗时 */

import type { DemoModule } from "../app/devApp";
import { createBattleScene, type BattleScene } from "./battleScene";
import { COLOR, FONT, FONT_FAMILY } from "./tokens";
import { buildRoster, DEFAULT_BREAK } from "./demos/roster";
import { FakeBattle, type BattleForm } from "./demos/script";

/** 压力模式：每个兵后面再跟 0~2 个影子兵（复用同一份视图对象池，单独造） */
function stressRoster(form: BattleForm, base: ReturnType<typeof buildRoster>): ReturnType<typeof buildRoster> {
  const specs = base.specs.slice();
  let id = 200;
  for (const s of base.specs) {
    if (s.weapon === "bow" || s.role !== "soldier" || s.giant) continue;
    for (let k = 0; k < 2; k++) {
      specs.push({ ...s, id: id++, y: s.y + (k ? 0.22 : -0.22), phase: (s.phase + 0.37 * (k + 1)) % 1, controlled: false, victim: s.victim, dieAt: undefined, routAt: undefined, leaveAt: undefined });
    }
  }
  return { ...base, specs };
}

const mod: DemoModule = {
  mount(root, opts) {
    const { w, h, query } = opts;
    const form = (query.get("form") ?? "field") as BattleForm;
    const brokenAt = Number(query.get("gate")) || DEFAULT_BREAK;
    const battle = new FakeBattle(form, stressQuery(query) ? stressRoster(form, buildRoster(form)) : buildRoster(form), brokenAt);
    const scene: BattleScene = createBattleScene(root, { w, h });
    const zoom = Number(query.get("zoom")) || 0;
    if (zoom > 0) scene.setCamera(NaN, zoom);

    const freeze = query.has("t") ? Number(query.get("t")) : null;
    const debug = query.get("debug") === "1";
    const canvas = root.querySelector("canvas") as HTMLCanvasElement;
    const octx = canvas.getContext("2d")!;
    const dpr = canvas.width / w;
    const times: number[] = [];
    let flushMs = 0;
    let frame = 0;
    let start = -1;

    const panel = (view: ReturnType<typeof battle.sample>, T: number, avg: number): void => {
      octx.setTransform(dpr, 0, 0, dpr, 0, 0);
      const lines = [
        `${{ field: "野战", camp: "营地", fortress: "要塞", town: "城镇" }[form]}  t=${T.toFixed(1)}${freeze !== null ? "（定格）" : ""}`,
        `单位 ${view.units.length}  箭 ${view.arrows.length}  特效 ${view.fx.length}`,
        `draw ${avg.toFixed(2)} ms`,
        `含光栅 ${flushMs.toFixed(2)} ms`,
      ];
      octx.font = `${FONT.hint}px ${FONT_FAMILY.hand}`;
      const bw = Math.max(...lines.map(l => l.length * 9.2)) + 16;
      octx.fillStyle = "rgba(3,4,5,0.72)";
      octx.fillRect(8, 8, bw, 22 + lines.length * 17);
      lines.forEach((l, i) => {
        octx.fillStyle = i === 2 ? COLOR.accent : COLOR.text;
        octx.fillText(l, 16, 27 + i * 17);
      });
    };

    opts.onFrame((dt, t) => {
      if (start < 0) start = t;
      const T = freeze ?? ((t - start) % 44);
      const view = battle.sample(T);
      scene.setView(view);
      const t0 = performance.now();
      scene.render(dt);
      const t1 = performance.now();
      times.push(t1 - t0);
      if (times.length > 90) times.shift();
      if (debug) {
        // 每隔几帧读回一个像素，逼出光栅化：得到"整帧落地"的耗时
        if ((frame++ & 7) === 0) {
          const f0 = performance.now();
          octx.getImageData(0, 0, 1, 1);
          flushMs = flushMs * 0.5 + (performance.now() - f0 + (t1 - t0)) * 0.5;
        }
        panel(view, T, times.reduce((a, b) => a + b, 0) / times.length);
      } else {
        // 非调试：左上角一枚小名牌
        octx.setTransform(dpr, 0, 0, dpr, 0, 0);
        octx.font = `${FONT.hint}px ${FONT_FAMILY.hand}`;
        const label = `${{ field: "野战", camp: "营地", fortress: "要塞", town: "城镇" }[form]}${freeze !== null ? ` · 定格 t=${T}` : ""}`;
        octx.fillStyle = "rgba(3,4,5,0.6)";
        octx.fillRect(8, 8, label.length * 13 + 14, 22);
        octx.fillStyle = COLOR.text;
        octx.fillText(label, 15, 24);
      }
    });
  },
};

function stressQuery(q: URLSearchParams): boolean {
  return q.get("stress") === "1";
}

export default mod;

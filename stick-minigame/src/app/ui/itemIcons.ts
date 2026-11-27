/* 矢量图标——图标库里还没有成品图的那些母题（原木、木材、铁锭这一类中坚料）先用矢量顶上，
   外加界面自用的"人口"（成品图"火柴人"缩到 20 像素糊成一团）。
   画法对齐成品图：四分之三视角的"贴纸"块面——顶面亮、正面中、侧面暗，一圈细墨线。
   成品图到位后自动让位：控件库先找 assets/icons/<母题>_64.png，找不到才用这里的同名矢量。
   坐标：以图标中心为原点、外接半径为 1（y 向下），线宽也按这个单位写，随图标大小等比缩放。 */

import { registerVectorIcon } from "@/ui/draw/icons";

type Ctx = CanvasRenderingContext2D;
type Paint = (ctx: Ctx, lw: number) => void;
type Rgb = { top: string; front: string; side: string };

const INK = "rgba(38, 30, 24, 0.9)";
const WOOD: Rgb = { top: "#d8ab6c", front: "#b9854a", side: "#8d5f33" };
const WOOD_LIGHT: Rgb = { top: "#ecd0a0", front: "#d0aa70", side: "#a37f4c" };
const WOOD_DARK: Rgb = { top: "#b98a52", front: "#946635", side: "#6d4a27" };
const STEEL: Rgb = { top: "#c9d0de", front: "#9aa4ba", side: "#6d778d" };
const STRAW: Rgb = { top: "#f0dd96", front: "#d6ba68", side: "#ab9047" };
const CLOTH: Rgb = { top: "#f4efe2", front: "#ddd6c6", side: "#b9b3a5" };

/** 画手：在单位坐标里画，收尾统一描边并还原上下文 */
function icon(paint: Paint): (ctx: Ctx, cx: number, cy: number, r: number) => void {
  return (ctx, cx, cy, r) => {
    ctx.save();
    ctx.translate(cx, cy);
    ctx.scale(r, r);
    ctx.lineJoin = "round";
    ctx.lineCap = "round";
    paint(ctx, 0.075);
    ctx.restore();
  };
}

/** 封闭多边形：填色＋墨线。pts＝[x0, y0, x1, y1, …] */
function poly(ctx: Ctx, pts: number[], fill: string, lw: number): void {
  ctx.beginPath();
  for (let i = 0; i < pts.length; i += 2) {
    if (i === 0) ctx.moveTo(pts[0], pts[1]);
    else ctx.lineTo(pts[i], pts[i + 1]);
  }
  ctx.closePath();
  ctx.fillStyle = fill;
  ctx.fill();
  ctx.lineWidth = lw;
  ctx.strokeStyle = INK;
  ctx.stroke();
}

/** 椭圆：填色＋墨线 */
function oval(ctx: Ctx, x: number, y: number, rx: number, ry: number, fill: string, lw: number): void {
  ctx.beginPath();
  ctx.ellipse(x, y, rx, ry, 0, 0, Math.PI * 2);
  ctx.fillStyle = fill;
  ctx.fill();
  ctx.lineWidth = lw;
  ctx.strokeStyle = INK;
  ctx.stroke();
}

/** 折线（不闭合、不填色） */
function line(ctx: Ctx, pts: number[], color: string, lw: number): void {
  ctx.beginPath();
  for (let i = 0; i < pts.length; i += 2) {
    if (i === 0) ctx.moveTo(pts[0], pts[1]);
    else ctx.lineTo(pts[i], pts[i + 1]);
  }
  ctx.lineWidth = lw;
  ctx.strokeStyle = color;
  ctx.stroke();
}

/** 等距棱柱：左前下角 (x, y)，长 l、高 h、进深 d。先顶面、再侧面、最后正面，正面压在最前 */
function prism(ctx: Ctx, x: number, y: number, l: number, h: number, d: number, c: Rgb, lw: number): void {
  const dx = d * 0.55;
  const dy = d * 0.45;
  poly(ctx, [x, y - h, x + dx, y - h - dy, x + l + dx, y - h - dy, x + l, y - h], c.top, lw);
  poly(ctx, [x + l, y - h, x + l + dx, y - h - dy, x + l + dx, y - dy, x + l, y], c.side, lw);
  poly(ctx, [x, y - h, x + l, y - h, x + l, y, x, y], c.front, lw);
}

/** 高光：一道短短的浅色笔触，贴在左上 */
function shine(ctx: Ctx, x: number, y: number, len: number): void {
  line(ctx, [x, y, x + len, y], "rgba(255, 252, 240, 0.5)", 0.07);
}

/** 侧面上开一个浅色的端面（年轮口、切口） */
function endGrain(ctx: Ctx, x: number, y: number, w: number, h: number, fill: string, lw: number): void {
  poly(ctx, [x, y, x + w, y - w * 0.8, x + w, y + h - w * 0.8, x, y + h], fill, lw);
}

/** 人口：一个正面的小人剪影——圆头＋溜肩 */
registerVectorIcon(
  "人口",
  icon((ctx, lw) => {
    oval(ctx, 0, -0.4, 0.24, 0.24, "#f4efe6", lw);
    ctx.beginPath();
    ctx.moveTo(-0.56, 0.66);
    ctx.lineTo(-0.56, 0.5);
    ctx.quadraticCurveTo(-0.52, 0.02, -0.16, -0.06);
    ctx.lineTo(0.16, -0.06);
    ctx.quadraticCurveTo(0.52, 0.02, 0.56, 0.5);
    ctx.lineTo(0.56, 0.66);
    ctx.closePath();
    ctx.fillStyle = "#f4efe6";
    ctx.fill();
    ctx.lineWidth = lw;
    ctx.strokeStyle = INK;
    ctx.stroke();
  }),
);

registerVectorIcon(
  "原木",
  icon((ctx, lw) => {
    // 横放的圆木：深褐筒身＋浅色年轮端面
    poly(ctx, [-0.74, -0.4, 0.26, -0.4, 0.26, 0.4, -0.74, 0.4], WOOD.front, lw);
    shine(ctx, -0.6, -0.26, 0.7);
    oval(ctx, 0.26, 0, 0.3, 0.4, "#ecd6a2", lw);
    ctx.beginPath();
    ctx.ellipse(0.26, 0, 0.12, 0.18, 0, 0, Math.PI * 2);
    ctx.lineWidth = lw * 0.8;
    ctx.strokeStyle = "rgba(120, 84, 44, 0.8)";
    ctx.stroke();
  }),
);

registerVectorIcon(
  "木材",
  icon((ctx, lw) => {
    // 方材：锯好的长条，右端露出切口
    prism(ctx, -0.74, 0.34, 1.14, 0.42, 0.38, WOOD, lw);
    endGrain(ctx, 0.4, -0.08, 0.21, 0.42, "#ecd6a2", lw * 0.8);
    shine(ctx, -0.6, -0.5, 0.8);
  }),
);

registerVectorIcon(
  "木板",
  icon((ctx, lw) => {
    // 薄板：又宽又扁，刨光后颜色浅
    prism(ctx, -0.78, 0.3, 1.36, 0.15, 0.5, WOOD_LIGHT, lw);
    line(ctx, [-0.5, -0.05, 0.6, -0.05], "rgba(120, 84, 44, 0.45)", lw * 0.7);
  }),
);

registerVectorIcon(
  "木梁",
  icon((ctx, lw) => {
    // 大料：比方材更粗更深，端面画两圈年轮
    prism(ctx, -0.7, 0.46, 1.1, 0.62, 0.4, WOOD_DARK, lw);
    oval(ctx, 0.87, -0.11, 0.14, 0.24, "#e2c48c", lw * 0.8);
    ctx.beginPath();
    ctx.ellipse(0.87, -0.11, 0.05, 0.1, 0, 0, Math.PI * 2);
    ctx.lineWidth = lw * 0.7;
    ctx.strokeStyle = "rgba(110, 74, 38, 0.85)";
    ctx.stroke();
    shine(ctx, -0.56, -0.4, 0.9);
  }),
);

registerVectorIcon(
  "木瓦",
  icon((ctx, lw) => {
    // 三片木板瓦像鱼鳞一样错开搭着
    prism(ctx, -0.7, -0.1, 0.9, 0.1, 0.3, WOOD_DARK, lw * 0.85);
    prism(ctx, -0.42, 0.22, 0.9, 0.1, 0.3, WOOD, lw * 0.85);
    prism(ctx, -0.14, 0.54, 0.9, 0.1, 0.3, WOOD_DARK, lw * 0.85);
  }),
);

registerVectorIcon(
  "茅草",
  icon((ctx, lw) => {
    // 一捆干草：底下扎一道箍，草梢朝上散开
    poly(ctx, [-0.3, 0.62, 0.3, 0.62, 0.5, -0.5, 0.16, -0.72, -0.2, -0.66, -0.5, -0.42], STRAW.front, lw);
    for (let i = 0; i < 5; i++) {
      const x = -0.3 + i * 0.15;
      line(ctx, [x * 0.5, 0.5, x * 1.35, -0.5 + Math.abs(x) * 0.3], "rgba(140, 110, 50, 0.6)", lw * 0.7);
    }
    poly(ctx, [-0.33, 0.22, 0.33, 0.22, 0.3, 0.42, -0.3, 0.42], "#8d6a3c", lw * 0.85);
  }),
);

registerVectorIcon(
  "木炭",
  icon((ctx, lw) => {
    // 三块乌黑的炭块摞在一起，棱上有一点反光
    poly(ctx, [-0.66, 0.5, -0.6, 0.02, -0.22, -0.24, 0.12, 0.02, 0.08, 0.5], "#3d3a42", lw);
    poly(ctx, [0.02, 0.56, 0.1, 0.14, 0.5, -0.04, 0.72, 0.24, 0.66, 0.56], "#4a4750", lw);
    poly(ctx, [-0.4, -0.14, -0.18, -0.66, 0.26, -0.7, 0.42, -0.3, 0.06, -0.12], "#55525c", lw);
    line(ctx, [-0.3, -0.24, -0.12, -0.56], "rgba(214, 210, 226, 0.55)", lw * 0.8);
    line(ctx, [-0.52, 0.1, -0.34, -0.06], "rgba(214, 210, 226, 0.35)", lw * 0.7);
  }),
);

registerVectorIcon(
  "铁锭",
  icon((ctx, lw) => {
    // 梯形锭：顶面窄、底面宽，亮钢色
    poly(ctx, [-0.5, -0.06, 0.28, -0.06, 0.5, -0.34, -0.2, -0.34], STEEL.top, lw);
    poly(ctx, [0.28, -0.06, 0.5, -0.34, 0.78, 0.0, 0.4, 0.4], STEEL.side, lw);
    poly(ctx, [-0.72, 0.4, -0.5, -0.06, 0.28, -0.06, 0.4, 0.4], STEEL.front, lw);
    shine(ctx, -0.36, -0.22, 0.5);
  }),
);

registerVectorIcon(
  "铁钉",
  icon((ctx, lw) => {
    // 斜着放的大铁钉：上头圆帽、下头尖
    line(ctx, [0.22, -0.18, -0.46, 0.52], INK, 0.22);
    line(ctx, [0.22, -0.18, -0.46, 0.52], STEEL.front, 0.12);
    poly(ctx, [-0.46, 0.52, -0.62, 0.72, -0.36, 0.6], STEEL.front, lw * 0.9);
    // 帽子贴在杆的上端，扁向顺着杆
    ctx.translate(0.22, -0.18);
    ctx.rotate(Math.atan2(0.7, -0.68));
    oval(ctx, 0.03, 0, 0.13, 0.3, STEEL.top, lw);
  }),
);

registerVectorIcon(
  "铁板",
  icon((ctx, lw) => {
    // 轧出来的扁钢坯：又宽又薄
    prism(ctx, -0.76, 0.3, 1.3, 0.14, 0.56, STEEL, lw);
    line(ctx, [-0.5, -0.04, 0.56, -0.04], "rgba(255, 255, 255, 0.4)", lw * 0.8);
  }),
);

registerVectorIcon(
  "绳索",
  icon((ctx, lw) => {
    // 盘成一圈的麻绳：先描墨线再压绳色，中间的孔透出来
    for (const [w, c] of [
      [0.42, INK],
      [0.27, "#c2a063"],
    ] as const) {
      ctx.beginPath();
      ctx.ellipse(0, 0.02, 0.5, 0.34, 0, 0, Math.PI * 2);
      ctx.lineWidth = w;
      ctx.strokeStyle = c;
      ctx.stroke();
    }
    for (let i = 0; i < 6; i++) {
      const a = (i / 6) * Math.PI * 2;
      const x = Math.cos(a) * 0.5;
      const y = Math.sin(a) * 0.34 + 0.02;
      line(ctx, [x - 0.05, y - 0.1, x + 0.05, y + 0.1], "rgba(110, 82, 40, 0.75)", lw * 0.7);
    }
  }),
);

registerVectorIcon(
  "木杆",
  icon((ctx, lw) => {
    // 一根车圆的长杆，斜放着
    line(ctx, [0.5, -0.62, -0.42, 0.66], INK, 0.26);
    line(ctx, [0.5, -0.62, -0.42, 0.66], WOOD.front, 0.16);
    oval(ctx, 0.5, -0.62, 0.12, 0.12, "#ecd6a2", lw * 0.8);
  }),
);

registerVectorIcon(
  "铁矛头",
  icon((ctx, lw) => {
    // 柳叶形的刃＋下面的銎口
    ctx.beginPath();
    ctx.moveTo(0, -0.74);
    ctx.quadraticCurveTo(0.34, -0.3, 0.09, 0.16);
    ctx.lineTo(-0.09, 0.16);
    ctx.quadraticCurveTo(-0.34, -0.3, 0, -0.74);
    ctx.closePath();
    ctx.fillStyle = STEEL.top;
    ctx.fill();
    ctx.lineWidth = lw;
    ctx.strokeStyle = INK;
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(0.09, 0.16);
    ctx.quadraticCurveTo(0.3, -0.28, 0, -0.72);
    ctx.lineTo(0, 0.16);
    ctx.closePath();
    ctx.fillStyle = STEEL.front;
    ctx.fill();
    poly(ctx, [-0.11, 0.14, 0.11, 0.14, 0.09, 0.66, -0.09, 0.66], STEEL.side, lw * 0.9);
  }),
);

registerVectorIcon(
  "铁箭头",
  icon((ctx, lw) => {
    // 带倒刺的宽刃，下面一截装箭杆的铤
    line(ctx, [0, 0.1, 0, 0.68], INK, 0.2);
    line(ctx, [0, 0.1, 0, 0.68], STEEL.side, 0.1);
    poly(ctx, [0, -0.7, 0.4, -0.02, 0.14, 0.06, 0, 0.3, -0.14, 0.06, -0.4, -0.02], STEEL.top, lw);
    poly(ctx, [0, -0.7, 0.4, -0.02, 0.14, 0.06, 0, 0.3, 0, -0.7], STEEL.front, lw * 0.01);
    line(ctx, [0, -0.56, 0, 0.2], INK, lw * 0.8);
  }),
);

registerVectorIcon(
  "线",
  icon((ctx, lw) => {
    // 线轴：上下两片木法兰，中间绕满了线
    poly(ctx, [-0.5, -0.58, 0.5, -0.58, 0.5, -0.42, -0.5, -0.42], WOOD.front, lw * 0.9);
    poly(ctx, [-0.36, -0.42, 0.36, -0.42, 0.36, 0.42, -0.36, 0.42], "#efe6d0", lw * 0.9);
    for (let i = 0; i < 5; i++) line(ctx, [-0.36, -0.3 + i * 0.15, 0.36, -0.34 + i * 0.15], "rgba(150, 128, 92, 0.7)", lw * 0.7);
    poly(ctx, [-0.5, 0.42, 0.5, 0.42, 0.5, 0.58, -0.5, 0.58], WOOD.front, lw * 0.9);
    // 引出来的一段线头
    ctx.beginPath();
    ctx.moveTo(0.36, 0);
    ctx.quadraticCurveTo(0.66, 0.1, 0.6, 0.5);
    ctx.lineWidth = lw * 1.2;
    ctx.strokeStyle = "#efe6d0";
    ctx.stroke();
  }),
);

registerVectorIcon(
  "布",
  icon((ctx, lw) => {
    // 叠成三折的布，一折比一折略错开
    prism(ctx, -0.7, 0.5, 1.3, 0.2, 0.34, CLOTH, lw);
    prism(ctx, -0.62, 0.14, 1.16, 0.2, 0.34, CLOTH, lw);
    prism(ctx, -0.54, -0.22, 1.0, 0.2, 0.34, CLOTH, lw);
    line(ctx, [-0.2, -0.32, 0.2, -0.32], "rgba(120, 116, 104, 0.5)", lw * 0.7);
  }),
);

registerVectorIcon(
  "窗扇",
  icon((ctx, lw) => {
    // 木框窗：田字格棂，格子里是浅色的窗纸。木条都是"先铺一圈宽墨线、再压木色"，两边各露一道边
    const frame = [-0.6, -0.62, 0.6, -0.62, 0.6, 0.62, -0.6, 0.62, -0.6, -0.62];
    poly(ctx, [-0.6, -0.62, 0.6, -0.62, 0.6, 0.62, -0.6, 0.62], "#f1e4bd", lw);
    line(ctx, frame, INK, 0.2 + lw * 2);
    line(ctx, frame, WOOD.front, 0.2);
    line(ctx, [0, -0.62, 0, 0.62], INK, 0.13 + lw * 2);
    line(ctx, [0, -0.62, 0, 0.62], WOOD.front, 0.13);
    line(ctx, [-0.6, 0, 0.6, 0], INK, 0.13 + lw * 2);
    line(ctx, [-0.6, 0, 0.6, 0], WOOD.front, 0.13);
  }),
);

registerVectorIcon(
  "甲片",
  icon((ctx, lw) => {
    // 三片下缘圆角的钢甲片，像鱼鳞一样上一排压下一排
    const one = (x: number, y: number, c: Rgb): void => {
      ctx.beginPath();
      ctx.moveTo(x - 0.26, y - 0.3);
      ctx.lineTo(x + 0.26, y - 0.3);
      ctx.lineTo(x + 0.26, y + 0.06);
      ctx.quadraticCurveTo(x + 0.26, y + 0.3, x, y + 0.3);
      ctx.quadraticCurveTo(x - 0.26, y + 0.3, x - 0.26, y + 0.06);
      ctx.closePath();
      ctx.fillStyle = c.front;
      ctx.fill();
      ctx.lineWidth = lw;
      ctx.strokeStyle = INK;
      ctx.stroke();
      ctx.beginPath();
      ctx.ellipse(x, y - 0.14, 0.05, 0.05, 0, 0, Math.PI * 2);
      ctx.fillStyle = c.side;
      ctx.fill();
    };
    one(-0.36, -0.26, STEEL);
    one(0.36, -0.26, STEEL);
    one(0, 0.36, STEEL);
    line(ctx, [-0.6, -0.02, 0.6, -0.02], "rgba(38, 30, 24, 0.55)", lw * 0.7);
  }),
);

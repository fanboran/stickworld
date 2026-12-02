/* 头顶标记——血条、班旗、传令徽记。由 UnitLayer 每帧收集进来（只存数，不造对象），等单位全部画完再统一画到最上层。
   · 血条只在受过伤之后出现；我方绿、敌方红，墨色底。
   · 班旗：班长头顶一面小旗，指挥官的大一号。旗况跟班的士气——动摇时旗子猛抖并冒一个"！"，溃逃后旗子耷拉。
     号令文字（进攻／坚守／冲锋…）只给我方看，装在小墨牌里。
   · 传令徽记：正在跑腿送令的兵头顶一枚"令"字圆牌，身后带两道速度线。 */

import { COLOR, FONT_FAMILY } from "../tokens";

type Ctx = CanvasRenderingContext2D;

const MAX_BARS = 128;
const MAX_FLAGS = 32;
const MAX_RUNNERS = 16;
const INK = "rgba(20,16,12,0.85)";
const FLAG: string[] = ["#f2ad40", "#a85c4d"];
const HP: string[] = ["#7fd06a", "#e5664e"];
const RALLY: string[] = ["#f2ad40", "#a85c4d"];
/** 字体串预先拼好，主循环里不造字符串 */
const FONT_MARK = `bold 15px ${FONT_FAMILY.hand}`;
const FONT_ORDER = `12px ${FONT_FAMILY.hand}`;
const FONT_RUNNER = `bold 12px ${FONT_FAMILY.round}`;

export class Markers {
  private nb = 0;
  private bx = new Float32Array(MAX_BARS);
  private by = new Float32Array(MAX_BARS);
  private bw = new Float32Array(MAX_BARS);
  private br = new Float32Array(MAX_BARS);
  private bs = new Uint8Array(MAX_BARS);
  private ba = new Float32Array(MAX_BARS);

  private nf = 0;
  private fx = new Float32Array(MAX_FLAGS);
  private fy = new Float32Array(MAX_FLAGS);
  private fseed = new Float32Array(MAX_FLAGS);
  private fstate = new Uint8Array(MAX_FLAGS);
  private fbig = new Uint8Array(MAX_FLAGS);
  private fside = new Uint8Array(MAX_FLAGS);
  private forder: (string | undefined)[] = [];

  private nr = 0;
  private rx = new Float32Array(MAX_RUNNERS);
  private ry = new Float32Array(MAX_RUNNERS);
  private rside = new Uint8Array(MAX_RUNNERS);
  private rfacing = new Int8Array(MAX_RUNNERS);

  reset(): void {
    this.nb = 0;
    this.nf = 0;
    this.nr = 0;
  }

  /** alpha：0~1，受伤后一阵子没再挨打就淡出 */
  addBar(x: number, y: number, w: number, ratio: number, side: number, alpha: number): void {
    if (this.nb >= MAX_BARS || alpha <= 0.02) return;
    const i = this.nb++;
    this.bx[i] = x - w / 2;
    this.by[i] = y;
    this.bw[i] = w;
    this.br[i] = ratio;
    this.bs[i] = side;
    this.ba[i] = alpha;
  }

  /** state：0 正常 1 动摇 2 溃逃 */
  addFlag(x: number, y: number, side: number, state: number, big: boolean, order: string | undefined): void {
    if (this.nf >= MAX_FLAGS) return;
    const i = this.nf++;
    this.fx[i] = x;
    this.fy[i] = y;
    this.fseed[i] = ((x * 7.3) % 6.28) - 3.14;
    this.fstate[i] = state;
    this.fbig[i] = big ? 1 : 0;
    this.fside[i] = side;
    this.forder[i] = order || undefined;
  }

  addRunner(x: number, y: number, side: number, facing: number): void {
    if (this.nr >= MAX_RUNNERS) return;
    const i = this.nr++;
    this.rx[i] = x;
    this.ry[i] = y;
    this.rside[i] = side;
    this.rfacing[i] = facing;
  }

  draw(ctx: Ctx, time: number): void {
    // 血条
    let alpha = -1;
    for (let i = 0; i < this.nb; i++) {
      const w = this.bw[i];
      const h = Math.max(3, w * 0.17);
      if (this.ba[i] !== alpha) ctx.globalAlpha = alpha = this.ba[i];
      ctx.fillStyle = INK;
      ctx.fillRect(this.bx[i] - 0.5, this.by[i] - 0.5, w + 1, h + 1);
      ctx.fillStyle = HP[this.bs[i]];
      ctx.fillRect(this.bx[i], this.by[i], w * this.br[i], h);
    }
    ctx.globalAlpha = 1;
    ctx.lineJoin = "round";
    ctx.textAlign = "center";
    ctx.textBaseline = "middle";
    // 班旗
    for (let i = 0; i < this.nf; i++) {
      const x = this.fx[i];
      const y = this.fy[i];
      const big = this.fbig[i] === 1;
      const state = this.fstate[i];
      const h = big ? 25 : 18;
      const fw = big ? 21 : 15;
      const fh = big ? 13 : 9;
      const wob = state === 1 ? Math.sin(time * 16 + this.fseed[i]) * 3 : Math.sin(time * 2.5 + this.fseed[i]) * 0.8;
      const tx = x + wob * 0.4;
      const ty = y - h;
      ctx.beginPath();
      ctx.moveTo(x, y);
      ctx.lineTo(tx, ty);
      ctx.lineWidth = 1.5;
      ctx.strokeStyle = INK;
      ctx.stroke();
      ctx.beginPath();
      if (state === 2) {
        // 旗子耷拉下来
        ctx.moveTo(tx, ty);
        ctx.lineTo(tx + 1.5, ty + fh);
        ctx.lineTo(tx + fw * 0.78, ty + fh * 0.78);
        ctx.lineTo(tx + fw * 0.7, ty + fh * 0.22);
      } else {
        ctx.moveTo(tx, ty);
        ctx.lineTo(tx + fw + wob, ty + fh * 0.45);
        ctx.lineTo(tx, ty + fh);
      }
      ctx.closePath();
      ctx.fillStyle = state === 2 ? "#8a8a84" : FLAG[this.fside[i]];
      ctx.fill();
      ctx.lineWidth = 1.2;
      ctx.strokeStyle = INK;
      ctx.stroke();
      if (state === 1) {
        ctx.font = FONT_MARK;
        ctx.lineWidth = 3;
        ctx.strokeText("!", tx + fw + 8, ty + 4);
        ctx.fillStyle = "#fad14d";
        ctx.fillText("!", tx + fw + 8, ty + 4);
      }
      const order = this.forder[i];
      if (order && state !== 2) {
        const tw = order.length * 12 + 10;
        const cx = tx + fw / 2;
        const cy = ty - fh * 0.6 - 13;
        ctx.fillStyle = "rgba(3,4,5,0.78)";
        ctx.beginPath();
        ctx.moveTo(cx - tw / 2 + 3, cy - 9);
        ctx.lineTo(cx + tw / 2 - 3, cy - 9);
        ctx.quadraticCurveTo(cx + tw / 2, cy - 9, cx + tw / 2, cy);
        ctx.quadraticCurveTo(cx + tw / 2, cy + 9, cx + tw / 2 - 3, cy + 9);
        ctx.lineTo(cx - tw / 2 + 3, cy + 9);
        ctx.quadraticCurveTo(cx - tw / 2, cy + 9, cx - tw / 2, cy);
        ctx.quadraticCurveTo(cx - tw / 2, cy - 9, cx - tw / 2 + 3, cy - 9);
        ctx.fill();
        ctx.font = FONT_ORDER;
        ctx.fillStyle = COLOR.text;
        ctx.fillText(order, cx, cy + 1);
      }
    }
    // 传令徽记
    ctx.font = FONT_RUNNER;
    for (let i = 0; i < this.nr; i++) {
      const x = this.rx[i];
      const y = this.ry[i];
      const f = this.rfacing[i];
      const bob = Math.sin(time * 9 + i) * 1.5;
      ctx.beginPath();
      for (let k = 0; k < 2; k++) {
        ctx.moveTo(x - f * (13 + k * 5), y - 9 + k * 5 + bob);
        ctx.lineTo(x - f * (25 + k * 7), y - 9 + k * 5 + bob);
      }
      ctx.lineWidth = 1.6;
      ctx.strokeStyle = "rgba(20,16,12,0.5)";
      ctx.stroke();
      ctx.beginPath();
      ctx.arc(x, y - 7 + bob, 8.5, 0, Math.PI * 2);
      ctx.fillStyle = RALLY[this.rside[i]];
      ctx.fill();
      ctx.lineWidth = 1.6;
      ctx.strokeStyle = INK;
      ctx.stroke();
      ctx.fillStyle = this.rside[i] === 0 ? "#1a140a" : "#fbf4e4";
      ctx.fillText("令", x, y - 6 + bob);
    }
    ctx.textAlign = "left";
    ctx.textBaseline = "alphabetic";
  }
}

/* 颜色小工具——设计令牌是字符串（hex 或 rgba()），控件要派生"同色不同透明度""压暗一档"
   这类变体，先解析成数值再拼回去。表现层只从 tokens 取基准色，派生一律走这里，
   不在控件里手写 rgba 字面量。 */

/** 解析 "#rgb" "#rrggbb" "rgb(r,g,b)" "rgba(r,g,b,a)" → [r, g, b, a]；解析不了返回白色 */
export function parseColor(s: string): [number, number, number, number] {
  const h = s.trim();
  if (h[0] === "#") {
    const hex = h.length === 4 ? h[1] + h[1] + h[2] + h[2] + h[3] + h[3] : h.slice(1);
    const n = parseInt(hex, 16);
    return [(n >> 16) & 255, (n >> 8) & 255, n & 255, 1];
  }
  const m = /rgba?\(([^)]+)\)/.exec(h);
  if (m) {
    const p = m[1].split(",").map(v => parseFloat(v));
    return [p[0] | 0, p[1] | 0, p[2] | 0, p.length > 3 ? p[3] : 1];
  }
  return [255, 255, 255, 1];
}

/** 同色换透明度：a 是绝对值（不是相乘） */
export function rgba(color: string, a: number): string {
  const [r, g, b] = parseColor(color);
  return `rgba(${r}, ${g}, ${b}, ${Math.round(clamp01(a) * 1000) / 1000})`;
}

const clamp01 = (v: number): number => (v < 0 ? 0 : v > 1 ? 1 : v);

/** 两色按 t 混合（透明度也跟着混） */
export function mix(a: string, b: string, t: number): string {
  const p = parseColor(a);
  const q = parseColor(b);
  const k = clamp01(t);
  return `rgba(${Math.round(p[0] + (q[0] - p[0]) * k)}, ${Math.round(p[1] + (q[1] - p[1]) * k)}, ${Math.round(
    p[2] + (q[2] - p[2]) * k,
  )}, ${Math.round((p[3] + (q[3] - p[3]) * k) * 1000) / 1000})`;
}

/** 压暗 / 提亮：k＝向黑（或白）混多少 */
export const darken = (c: string, k: number): string => mix(c, "#000000", k);
export const lighten = (c: string, k: number): string => mix(c, "#ffffff", k);

/* 设计令牌——放置小游戏的全局视觉常量。
   口径继承正片设计语言（docs/设计/UI/01-设计语言.md），数值与正片代码真相源
   stick-world/modules/ui_global/scripts/theme/stick_tokens.gd 对齐；小游戏平台上的触屏尺寸
   （触控目标、页签高度）在本文件「触屏」段扩出。表现层只从这里取色取字号，不散落魔法数。 */

export const COLOR = {
  // 基底：黑玻璃
  windowBg: "rgba(3, 4, 5, 0.88)",
  windowBgLight: "rgba(5, 6, 9, 0.72)",
  modalDim: "rgba(0, 0, 0, 0.60)",
  grooveBg: "rgba(0, 0, 0, 0.45)",

  // 描边三级
  border: "rgba(255, 255, 255, 0.16)",
  borderPanel: "rgba(255, 255, 255, 0.30)",
  borderStrong: "rgba(255, 255, 255, 0.38)",

  // 文字
  text: "rgba(237, 240, 245, 1)",
  textDim: "rgba(237, 240, 245, 0.55)",
  textFaint: "rgba(237, 240, 245, 0.32)",
  textDisabled: "rgba(237, 240, 245, 0.25)",

  // 墨：亮背景上的线与字（纸签形态、血条描边）
  ink: "#0d0a08",

  // 唯一强调色：琥珀
  accent: "#f2ad40",
  accentBg: "rgba(242, 173, 64, 0.14)",
  accentHover: "rgba(242, 173, 64, 0.26)",
  accentText: "#1a140a",

  // 语义色（只出现在反馈场景）
  danger: "#e6564d",
  success: "#73cc7a",
  info: "#8cc7ff",
  warn: "#fad14d",

  // 按钮态底：黑玻璃上叠白色薄层
  btnBg: "rgba(255, 255, 255, 0.07)",
  btnHover: "rgba(255, 255, 255, 0.15)",
  btnPressed: "rgba(255, 255, 255, 0.04)",
  btnDisabled: "rgba(255, 255, 255, 0.03)",
} as const;

/** 内容色板：画在画面里的颜色（阵营、地图点缀、图标底色）。操作引导仍然只有琥珀 */
export const PALETTE = {
  grass: ["#c7b87a", "#a8c256", "#7aae52", "#548547"],
  teal: ["#4d9485", "#599ea3", "#336b61"],
  sky: ["#6b9ecc", "#597ba8"],
  amber: ["#f2ad40", "#9e7042", "#734d2e", "#ccae6b"],
  earth: ["#856b4d", "#9e8566", "#9e9e94", "#707378"],
  red: ["#a85c4d", "#854540"],
  purple: ["#7a6185"],
} as const;

/** 字号（逻辑像素） */
export const FONT = {
  display: 36,
  banner: 44,
  title: 24,
  body: 15,
  hud: 17,
  section: 14,
  hint: 12,
  tiny: 11,
} as const;

/** 形状与间距 */
export const SHAPE = {
  radius: 3,
  radiusPanel: 6,
  borderW: 1,
  padX: 12,
  padY: 6,
  screenMargin: 12,
  spacing: [4, 6, 8, 12, 16] as const,
} as const;

/** 动效时长（秒）：只做透明度与位移，例外是按钮按下的微缩放 */
export const MOTION = {
  fade: 0.12,
  panel: 0.18,
  toast: 3.0,
  pressScale: 0.97,
} as const;

/** 触屏：最小触控目标与常驻部件高度（逻辑像素）——拇指可达、不小于 44 */
export const TOUCH = {
  minTarget: 44,
  btn: 44,
  btnSm: 36,
  row: 48,
  tabBar: 56,
  topBar: 48,
  joystick: 120,
} as const;

/** 手绘涂鸦层：扰动幅度（小件 / 面板）与沸腾重掷节拍（秒） */
export const SKETCH = {
  wobble: 1.1,
  wobblePanel: 1.8,
  boil: 0.12,
  lineWidth: 1.6,
  markerWidth: 2.2,
} as const;

export const FONT_FAMILY = {
  hand: "StickHand",
  round: "ZCOOLKuaiLe",
  fallback: "sans-serif",
} as const;

/* 字体加载——表现层唯一的字体入口。
   Web 端用 FontFace；小游戏平台由平台适配层注入加载器（wx.loadFont 等），
   上层只调 loadFonts()，不认识平台差异。加载失败不阻塞：退回系统字体，游戏照跑。 */

import { FONT_FAMILY } from "./tokens";

export type FontLoader = (family: string, url: string) => Promise<boolean>;

let loader: FontLoader | null = null;
let loading: Promise<void> | null = null;

/** 注入平台加载器（须在首次 loadFonts 前调用） */
export function setFontLoader(l: FontLoader | null): void {
  loader = l;
  loading = null;
}

const webLoader: FontLoader = async (family, url) => {
  if (typeof document === "undefined" || typeof FontFace === "undefined") return false;
  const face = new FontFace(family, `url(${url})`);
  await face.load();
  // lib.dom 的 FontFaceSet 类型在各版本间不一致，按运行时真实行为调用
  (document.fonts as unknown as { add(f: FontFace): void }).add(face);
  return true;
};

/** 资源基址：Vite 下是 BASE_URL，小游戏包内由平台层改写 */
export let assetBase = "./";
export function setAssetBase(base: string): void {
  assetBase = base;
}

export const assetUrl = (rel: string): string => `${assetBase}${rel}`;

const FILES: readonly [string, string][] = [
  [FONT_FAMILY.hand, "assets/fonts/StickHand-Regular.ttf"],
  [FONT_FAMILY.round, "assets/fonts/ZCOOLKuaiLe-Regular.ttf"],
];

/** 加载全部字体；每个字体至多等 timeout 毫秒，超时或失败都按"已尽力"处理 */
export function loadFonts(timeoutMs = 4000): Promise<void> {
  if (loading) return loading;
  const one = (family: string, url: string): Promise<void> => {
    const l = loader ?? (typeof document !== "undefined" ? webLoader : null);
    if (!l) return Promise.resolve();
    return new Promise<void>(resolve => {
      let done = false;
      const finish = (): void => {
        if (!done) {
          done = true;
          resolve();
        }
      };
      setTimeout(finish, timeoutMs);
      l(family, assetUrl(url)).then(finish, finish);
    });
  };
  loading = Promise.all(FILES.map(([family, url]) => one(family, url))).then(() => undefined);
  return loading;
}

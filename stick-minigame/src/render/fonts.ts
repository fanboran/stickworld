/* 字体加载——表现层唯一的字体入口。
   Web 端用 FontFace；小游戏平台由平台适配层注入加载器（wx.loadFont 等），
   上层只调 loadFonts()，不认识平台差异。加载失败不阻塞：退回系统字体，游戏照跑。
   小游戏平台常把字体注册成平台自己起的家族名：加载器回来一个名字，就把它填进 FONT_FAMILY，
   全库都是用时读属性，所以这之后再量的字、画的字都走真字体。 */

import { FONT_FAMILY } from "./tokens";

/** 字体的两个角色：手写体与圆体 */
export type FontRole = "hand" | "round";

/** 平台加载器：成功返回实际可用的家族名（浏览器就是原名），失败 null */
export type FontLoader = (role: FontRole, url: string) => Promise<string | null>;

let loader: FontLoader | null = null;
let loading: Promise<void> | null = null;

/** 注入平台加载器（须在首次 loadFonts 前调用） */
export function setFontLoader(l: FontLoader | null): void {
  loader = l;
  loading = null;
}

/** 两个角色的家族名（tokens 里是只读的，这里按角色改） */
const familyOf = (role: FontRole): string => (FONT_FAMILY as unknown as Record<string, string>)[role];
const adopt = (role: FontRole, family: string): void => {
  (FONT_FAMILY as unknown as Record<string, string>)[role] = family;
};

const webLoader: FontLoader = async (role, url) => {
  if (typeof document === "undefined" || typeof FontFace === "undefined") return null;
  const family = familyOf(role);
  const face = new FontFace(family, `url(${url})`);
  await face.load();
  // lib.dom 的 FontFaceSet 类型在各版本间不一致，按运行时真实行为调用
  (document.fonts as unknown as { add(f: FontFace): void }).add(face);
  return family;
};

/** 资源基址：Vite 下是 BASE_URL，小游戏包内由平台层改写 */
export let assetBase = "./";
export function setAssetBase(base: string): void {
  assetBase = base;
}

export const assetUrl = (rel: string): string => `${assetBase}${rel}`;

const FILES: readonly [FontRole, string][] = [
  ["hand", "assets/fonts/StickHand-Regular.ttf"],
  ["round", "assets/fonts/ZCOOLKuaiLe-Regular.ttf"],
];

/** 加载全部字体；每个字体至多等 timeout 毫秒，超时或失败都按"已尽力"处理 */
export function loadFonts(timeoutMs = 4000): Promise<void> {
  if (loading) return loading;
  const one = (role: FontRole, url: string): Promise<void> => {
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
      l(role, assetUrl(url)).then(
        family => {
          if (family) adopt(role, family);
          finish();
        },
        finish,
      );
    });
  };
  loading = Promise.all(FILES.map(([role, url]) => one(role, url))).then(() => undefined);
  return loading;
}

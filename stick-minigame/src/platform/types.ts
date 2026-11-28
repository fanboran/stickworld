/* 平台适配层——游戏外壳只认这张接口：存档、时钟、震动、音效、激励视频、前后台。业务代码里不出现 window / wx。
   Web 开发环境用 web.ts 的浏览器实现；小游戏平台另写一份同接口的实现，打包时替换。 */

export type SfxName = 'knock';

export interface Platform {
  storage: {
    get(key: string): string | null;
    set(key: string, value: string): void;
    remove(key: string): void;
  };
  /** 现在的时刻（毫秒） */
  now(): number;
  vibrate(ms: number): void;
  /** 播一个短音效；平台没有音频能力就别实现这个方法（调用处会跳过） */
  sfx?(name: SfxName): void;
  /** 激励视频：看完 resolve(true)，没看完或拉不到 resolve(false) */
  showAd(): Promise<boolean>;
  /** 切到后台（存档）；返回退订函数 */
  onHide(cb: () => void): () => void;
  /** 回到前台；返回退订函数 */
  onShow(cb: () => void): () => void;
}

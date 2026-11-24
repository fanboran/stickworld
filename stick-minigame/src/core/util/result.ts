/* 指令结果：成功不带信息，失败必带一句玩家读得懂的原因——UI 的置灰提示直接显示 why */
export type Result = { ok: true } | { ok: false; why: string };

export const ok: Result = { ok: true };
export const fail = (why: string): Result => ({ ok: false, why });

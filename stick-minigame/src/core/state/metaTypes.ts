/* 元状态——统计、图章、引导与签到：跨存档保留的玩家侧账本，不参与逐拍模拟。 */

export interface MetaState {
  stats: Record<string, number>;
  stamps: Record<string, number>;
  tutorial: { step: number; done: boolean };
  /** 签到：last＝最后签的真实日期，index＝七天一轮的下一天，total＝累计签到数 */
  checkin?: { last: string; streak: number; index: number; total: number };
}

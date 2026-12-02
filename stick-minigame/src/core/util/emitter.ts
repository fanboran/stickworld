/* 极简类型化事件总线：core 对外只通过它广播"发生了什么"，
   UI/音频/分析各自订阅——core 永远不认识它们。 */

export type Handler<T> = (payload: T) => void;
type AnyHandler = (payload: unknown) => void;

export class Emitter<Events extends Record<string, unknown>> {
  private map = new Map<keyof Events, Set<AnyHandler>>();

  /** 订阅；返回退订函数 */
  on<K extends keyof Events>(key: K, handler: Handler<Events[K]>): () => void {
    let set = this.map.get(key);
    if (!set) {
      set = new Set();
      this.map.set(key, set);
    }
    const h = handler as unknown as AnyHandler;
    set.add(h);
    return () => {
      set!.delete(h);
    };
  }

  /** 广播。监听器抛错不阻断模拟——表现层的 bug 不许把城镇搞停 */
  emit<K extends keyof Events>(key: K, payload: Events[K]): void {
    const set = this.map.get(key);
    if (!set) return;
    for (const h of set) {
      try {
        h(payload);
      } catch (e) {
        console.error(`[event] 监听器异常 ${String(key)}`, e);
      }
    }
  }

  clear(): void {
    this.map.clear();
  }
}

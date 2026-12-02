/* 核心事件表——core 只通过它对外广播"发生了什么"，表现层各自订阅。
   payload 一律是可序列化的值（存档回放/无头跑时订阅方可能不存在）。 */

import type { BuildingId } from '../catalog/buildings';
import { Emitter } from '../util/emitter';
import type { FeedItem } from './types';

export type CoreEvents = {
  feed: { item: FeedItem };
  built: { b: BuildingId; idx: number; kind: 'shell' | 'floor' };
  installed: { b: BuildingId; idx: number; item: string };
  orgCreated: { id: number };
  orgRemoved: { id: number };
  personArrived: { id: number };
  personLeft: { id: number; reason: 'left' | 'died' };
  upgraded: void;
  unlockChanged: void;
  /** 里程碑达成（图章）：表现层庆祝、图鉴入册 */
  milestone: { id: string; title: string; blurb: string };
};

export const bus = new Emitter<CoreEvents>();

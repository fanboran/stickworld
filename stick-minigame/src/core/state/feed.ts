/* 呈报流水——城里发生的事按时间排成一条，主界面飘呈报、时间轴页翻旧账都读这里 */

import type { FeedCls, FeedItem, GameState } from './types';
import { bus } from './events';

export const FEED_MAX = 400;

export function feed(s: GameState, text: string, cls: FeedCls = ''): void {
  const item: FeedItem = { t: s.hours, text, cls };
  s.feed.push(item);
  if (s.feed.length > FEED_MAX) s.feed.splice(0, s.feed.length - FEED_MAX);
  bus.emit('feed', { item });
}

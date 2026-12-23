import { RetryAfterGate } from 'core';
import { AppMe } from '../me/AppMe';

/** 收藏夹和分享选品走同一读取操作，共用 Retry-After。 */
export const favoriteGate: RetryAfterGate = new RetryAfterGate(Date.now, (): string => AppMe.scopeKey());
export const rankGate: RetryAfterGate = new RetryAfterGate(Date.now, (): string => AppMe.scopeKey());

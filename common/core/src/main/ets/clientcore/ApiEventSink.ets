import { ApiClient, ApiRequest, ApiResult } from '../network/ApiClient';
import { ConfigResolver, JsonRecord } from './ConfigResolver';
import { AsyncEventSink, UploadTicket } from './TrackerQueue';
import { ClientEvents } from 'generated';

class EventGroup {
  readonly account: string | null;
  readonly events: JsonRecord[] = [];

  constructor(account: string | null) {
    this.account = account;
  }
}

/** 埋点组包与批次回执。只走统一网络栈。按事件发生时的身份拆批，不改写 event_id、事件时间或原有次序。 */
export class ApiEventSink {
  static create(current: () => ApiClient | null, ready: () => boolean): AsyncEventSink {
    return async (events: string[], ticket: UploadTicket): Promise<boolean> => {
      const api: ApiClient | null = current();
      if (api === null || !ticket.valid || !ready() || events.length === 0 || events.length > 100) {
        return false;
      }
      const owner = (): boolean => ticket.valid && current() === api && ready();
      try {
        const groups = ApiEventSink.group(events);
        for (const group of groups) {
          if (!owner()) {
            return false;
          }
          const request = new ApiRequest('ingestEvents', {}, '', JSON.stringify({ events: group.events }));
          request.owner = owner;
          request.sendAllowed = owner;
          request.sendsWhenIdentityUnknown = true;
          request.eventAccount = group.account;
          // 失败时由持久队列用相同事件编号重投，避免队列和网络层叠加重试。
          request.autoRetry = false;
          const stop = ticket.onEnd((): void => {
            api.cancelOwned(owner);
          });
          try {
            const result: ApiResult = await api.request(request);
            // code=0 即整批受理。单条不合规计入 dropped_count，不能造成全队列反复重发。
            if (!owner() || !result.ok || result.code !== 0) {
              return false;
            }
          } finally {
            stop();
          }
        }
        return owner();
      } catch (error) {
        return false;
      }
    };
  }

  private static group(events: string[]): EventGroup[] {
    const groups: EventGroup[] = [];
    let last: EventGroup | null = null;
    for (const raw of events) {
      // 持久化文件可能损坏。逐条解析，绝不拼接原始字符串。无效项用空对象由服务端按契约计入丢弃数。
      const row: JsonRecord | null = ConfigResolver.parseObject(raw);
      const name = row?.['name'];
      const valid: boolean = typeof name === 'string' && ClientEvents.names.includes(name as string) &&
        typeof row?.['event_id'] === 'string';
      const user = row?.['user_id'];
      const account: string | null = valid && typeof user === 'string' && (user as string).length > 0 ?
        user as string : null;
      if (last === null || last.account !== account) {
        last = new EventGroup(account);
        groups.push(last);
      }
      if (valid && row !== null) {
        last.events.push(row);
      } else {
        const dropped: JsonRecord = {};
        last.events.push(dropped);
      }
    }
    return groups;
  }
}

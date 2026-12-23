import { ClientEvent, ClientEvents, EventAgentStreamLimitKind } from 'generated';
import { EventDiagnostics } from '../clientcore/EventDiagnostics';

const PAGE: string = 'AgentChat';
const NA: string = EventDiagnostics.UNKNOWN;

/** 03 §4.7。调用方只给 meta 中的服务端 ID，接口不接受会话内容、错误正文、输入或整个帧。 */
export class AgentStreamDiagnostics {
  private readonly config: string;
  private readonly run: string | null;
  private readonly message: string | null;

  constructor(config: string, run: string | null, message: string | null) {
    this.config = config.length > 0 ? config : NA;
    this.run = run;
    this.message = message;
  }

  gap(expected: number, received: number): ClientEvent | null {
    if (expected < 1 || received <= expected || !Number.isSafeInteger(expected) || !Number.isSafeInteger(received)) {
      return null;
    }
    return ClientEvents.agentStreamSeqGap(PAGE, NA, NA, this.config, NA, expected, received, this.run, this.message);
  }

  tooLarge(): ClientEvent {
    return ClientEvents.agentStreamFrameTooLarge(PAGE, NA, NA, this.config, NA, this.run, this.message);
  }

  limit(kind: EventAgentStreamLimitKind | null): ClientEvent | null {
    return kind === null ? null : ClientEvents.agentStreamLimit(PAGE, NA, NA, this.config, NA, kind, this.run, this.message);
  }

  unknown(event: string): ClientEvent {
    // SSE 的 event 字段也是外来输入。仅保留协议类型标识符，不接收链接、控制字符、任意正文。
    const name: string = /^[a-zA-Z0-9_.-]+$/.test(event) ? event.substring(0, 64) : NA;
    return ClientEvents.agentStreamUnknownEvent(PAGE, NA, NA, this.config, NA, name, this.run, this.message);
  }
}

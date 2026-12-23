// 输入来自测试人员主动贴入的 staging open 结果。回调与收到的分享不能触发跳转或埋点。
export class ProbeStep {
  readonly kind: string;
  readonly url: string;

  constructor(kind: string, url: string) {
    this.kind = kind;
    this.url = url;
  }
}

export class ProbePlan {
  readonly platform: string;
  readonly attempt: string;
  readonly link: string;
  readonly expires: number;
  readonly steps: ProbeStep[];

  constructor(platform: string, attempt: string, link: string, expires: number, steps: ProbeStep[]) {
    this.platform = platform;
    this.attempt = attempt;
    this.link = link;
    this.expires = expires;
    this.steps = steps;
  }
}

export class ProbeRules {
  static readonly MAX_TEXT: number = 32768;
  static readonly MAX_RECORDS: number = 9;

  static record(input: Object | null | undefined): Record<string, Object> | null {
    return input !== undefined && input !== null && typeof input === 'object' && !Array.isArray(input) ?
      input as Record<string, Object> : null;
  }

  static string(input: Record<string, Object>, name: string): string {
    const value: Object | undefined = input[name];
    return typeof value === 'string' ? value as string : '';
  }

  static callback(uri: string): string {
    if (uri.length > 4096 || /[\u0000-\u0020\\#]/.test(uri)) {
      return '';
    }
    if (/^https:\/\/l-stg\.couliapp\.cn\/r\/LinkLanding\?link_id=[a-zA-Z0-9_-]{1,64}$/.test(uri)) {
      return 'app_link';
    }
    if (/^couli-probe:\/\/callback(?:\/)?(?:\?[^#]*)?$/.test(uri)) {
      return 'callback';
    }
    return '';
  }

  static isId(id: string): boolean {
    return /^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(id) && id.length === 36;
  }

  static accepts(platform: string, step: string, url: string): boolean {
    if (!url || url.length > 4096 || /[\u0000-\u0020\\\u007f]/.test(url)) {
      return false;
    }
    if (step === 'scheme') {
      return platform === 'jd' ? /^openapp\.jdmobile:\/\/[^/]/i.test(url) :
        platform === 'pdd' && /^pinduoduo:\/\/[^/]/i.test(url);
    }
    if (!['sdk', 'universal_link', 'h5'].includes(step) || (step === 'sdk' && platform !== 'taobao')) {
      return false;
    }
    const parts = /^https:\/\/([a-z0-9.-]+)(?::443)?(?:[/?]|$)/i.exec(url);
    if (!parts || parts[1].split('.').some((label: string): boolean => !/^[a-z0-9-]{1,63}$/i.test(label))) {
      return false;
    }
    const host = parts[1].toLowerCase();
    const suffixes = platform === 'jd' ? ['jd.com', '3.cn', 'jd.hk'] :
      platform === 'pdd' ? ['yangkeduo.com', 'pinduoduo.com', 'pdd.cn'] :
      platform === 'taobao' ? ['taobao.com', 'tmall.com', 'tb.cn'] : [];
    return suffixes.some((suffix: string): boolean => host === suffix || host.endsWith('.' + suffix));
  }

  private static step(raw: Object, platform: string): ProbeStep | null {
    const row = ProbeRules.record(raw);
    if (!row) {
      return null;
    }
    const type = ProbeRules.string(row, 'type');
    let url = ProbeRules.string(row, 'value');
    if (type === 'sdk') {
      const sdk = ProbeRules.record(row['sdk']);
      if (!sdk || sdk['open_by'] !== 'url') {
        return null;
      }
      url = ProbeRules.string(sdk, 'url');
    }
    return ProbeRules.accepts(platform, type, url) ? new ProbeStep(type, url) : null;
  }

  static plan(text: string, now: number): ProbePlan | null {
    if (text.length > ProbeRules.MAX_TEXT) {
      return null;
    }
    try {
      const input = ProbeRules.record(JSON.parse(text));
      if (!input) {
        return null;
      }
      const platform = ProbeRules.string(input, 'platform');
      const data = ProbeRules.record(input['data']) ?? input;
      const attempt = ProbeRules.string(data, 'attempt_id');
      const link = ProbeRules.string(data, 'new_link_id') || ProbeRules.string(input, 'link_id');
      const jump = ProbeRules.record(data['jump']);
      if (!['taobao', 'jd', 'pdd'].includes(platform) || !jump || !ProbeRules.isId(attempt) ||
        !ProbeRules.isId(link) || data['availability'] === 'off_shelf' || data['price_changed'] === true) {
        return null;
      }
      const until = Date.parse(ProbeRules.string(jump, 'expire_at'));
      const extras = jump['fallbacks'];
      if (!Number.isFinite(until) || until <= now || !Array.isArray(extras) || extras.length > 10) {
        return null;
      }
      const steps: ProbeStep[] = [];
      const all: Object[] = [jump['primary'], ...(extras as Object[])];
      for (const value of all) {
        const step = ProbeRules.step(value, platform);
        if (step !== null) {
          steps.push(step);
        }
      }
      return steps.length > 0 ? new ProbePlan(platform, attempt, link, until, steps) : null;
    } catch (error) {
      return null;
    }
  }

  /** 输出白名单，不带完整链接、口令、回调参数、原文或设备上的账号资料。 */
  static event(plan: ProbePlan, kind: string, installed: string, result: string, duration: number, at: number,
    event: string, device: string, session: string): Record<string, Object> {
    const row: Record<string, Object> = {};
    row['event_id'] = event;
    row['name'] = 'link_jump';
    row['client_at'] = new Date(at).toISOString();
    row['session_id'] = session;
    row['device_id'] = device;
    row['platform'] = 'harmony';
    row['app_version'] = '1.0.0';
    row['page'] = 'HarmonyProbe';
    row['phase'] = 'purchase';
    row['attempt_id'] = plan.attempt;
    row['link_id'] = plan.link;
    row['union_platform'] = plan.platform;
    row['step'] = kind;
    row['result'] = result;
    if (result === 'failed') {
      row['failure_reason'] = 'step_failed';
    }
    if (kind === 'sdk') {
      row['sdk_open_by'] = 'url';
    }
    row['duration_ms'] = Math.min(Math.max(0, duration), 2147483647);
    row['installed'] = installed;
    return row;
  }
}

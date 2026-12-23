import { bundleManager, common, OpenLinkOptions, Want } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { rcp } from '@kit.RemoteCommunicationKit';
import { PrivacyGate } from './PrivacyGate';
import { ProbePlan, ProbeRules, ProbeStep } from './ProbeRules';
import { ProbeText } from './ProbeText';

const STAGING_EVENTS = 'https://api-stg.couliapp.cn/v1/events';

@ObservedV2
export class ProbeJump {
  @Trace input: string = '';
  @Trace summary: string = '';
  @Trace message: string = '';
  @Trace preview: string = '';
  @Trace allowed: boolean = false;
  @Trace busy: boolean = false;
  @Trace ready: boolean = false;
  @Trace pending: boolean = false;
  private plan: ProbePlan | null = null;
  private rows: Record<string, Object>[] = [];
  private readonly device: string = util.generateRandomUUID(false);
  private readonly session: string = util.generateRandomUUID(false);
  private active: number = 0;
  private upload: rcp.Session | null = null;

  edit(input: string): void {
    if (this.busy || this.pending) {
      return;
    }
    this.allowed = false;
    this.plan = null;
    this.ready = false;
    this.summary = '';
    this.message = '';
    this.preview = '';
    this.input = input;
  }

  review(): void {
    if (this.busy || this.pending) {
      return;
    }
    this.allowed = false;
    const plan = ProbeRules.plan(this.input, Date.now());
    this.plan = plan;
    this.ready = plan !== null;
    this.message = plan === null ? ProbeText.invalid : '';
    this.summary = plan === null ? '' : plan.platform + ' • ' +
      plan.steps.map((step: ProbeStep): string => step.kind).join(' → ') + '\n' + new Date(plan.expires).toISOString();
  }

  private static installed(plan: ProbePlan): string {
    for (const step of plan.steps) {
      if (step.kind === 'scheme') {
        try {
          return bundleManager.canOpenLink(step.url) ? 'true' : 'false';
        } catch (error) {
          return 'unknown';
        }
      }
    }
    return 'unknown';
  }

  private static async launch(context: common.UIAbilityContext, step: ProbeStep,
    current: () => boolean): Promise<string> {
    try {
      if (step.kind === 'sdk') {
        return await PrivacyGate.onConsented(context, step.url, current);
      }
      if (step.kind === 'h5') {
        const want: Want = {
          action: 'ohos.want.action.viewData', entities: ['entity.system.browsable'], uri: step.url
        };
        await context.startAbility(want);
      } else {
        const options: OpenLinkOptions = { appLinkingOnly: step.kind === 'universal_link' };
        await context.openLink(step.url, options);
      }
      return 'requested';
    } catch (error) {
      return 'failed';
    }
  }

  async start(context: common.UIAbilityContext, visible: () => boolean): Promise<void> {
    const plan = this.plan;
    if (!plan || !this.ready || !this.allowed || this.pending || this.busy || !visible()) {
      return;
    }
    const seq = ++this.active;
    this.busy = true;
    this.ready = false;
    this.input = '';
    this.plan = null;
    this.message = '';
    this.rows = [];
    const current = (): boolean => this.active === seq && this.allowed && visible() && Date.now() < plan.expires;
    try {
      if (!current()) {
        this.message = ProbeText.invalid;
        return;
      }
      const installed = ProbeJump.installed(plan);
      for (const step of plan.steps) {
        if (!current()) {
          break;
        }
        const at = Date.now();
        const result = await ProbeJump.launch(context, step, current);
        if (seq !== this.active) {
          return;
        }
        if (result === 'unavailable') {
          this.message = ProbeText.inactive;
          continue;
        }
        this.rows.push(ProbeRules.event(plan, step.kind, installed, result, Date.now() - at, at,
          util.generateRandomUUID(false), this.device, this.session));
        this.preview = JSON.stringify(this.rows, null, 2);
        // 系统已受理或结果未知时不能再走下一步。一次测试绝不连续拉起多个购物 App。
        if (result !== 'failed') {
          break;
        }
      }
      if (this.rows.length === 0 && this.message === '') {
        this.message = ProbeText.noJump;
      }
    } finally {
      if (seq === this.active) {
        this.busy = false;
        this.pending = this.rows.length > 0;
        this.allowed = false;
      }
    }
  }

  /** 测试者看过本次将上报的白名单字段后再点按钮。没有自动重发，不接收自定义服务器或凭据。 */
  async send(): Promise<void> {
    if (this.busy || !this.pending || this.rows.length === 0) {
      return;
    }
    this.busy = true;
    const seq = ++this.active;
    this.message = ProbeText.sending;
    try {
      const headers: Record<string, string> = {};
      headers['Content-Type'] = 'application/json';
      headers['X-App-Id'] = 'couli';
      headers['X-Platform'] = 'harmony';
      headers['X-App-Version'] = '1.0.0';
      headers['X-Build'] = '1000000';
      headers['X-Channel'] = 'agc';
      headers['X-Device-Id'] = this.device;
      headers['X-Trace-Id'] = util.generateRandomUUID(false);
      const body: Record<string, Object> = {};
      body['events'] = this.rows;
      const request = new rcp.Request(STAGING_EVENTS, 'POST', headers, JSON.stringify(body));
      const config: rcp.SessionConfiguration = {
        requestConfiguration: { transfer: { autoRedirect: false, timeout: { connectMs: 5000, transferMs: 10000 } } }
      };
      const upload = rcp.createSession(config);
      this.upload = upload;
      const response = await upload.fetch(request);
      if (this.active !== seq) {
        return;
      }
      const result = ProbeRules.record(response.toJSON());
      const data = result ? ProbeRules.record(result['data']) : null;
      if (response.statusCode === 200 && result?.['code'] === 0 && data?.['dropped_count'] === 0) {
        this.pending = false;
        this.message = ProbeText.uploaded;
        this.rows = [];
      } else {
        this.message = ProbeText.pending;
      }
    } catch (error) {
      if (seq === this.active) {
        this.message = ProbeText.pending;
      }
    } finally {
      if (seq === this.active) {
        this.busy = false;
        this.end();
      }
    }
  }

  private end(): void {
    try {
      this.upload?.close();
    } catch (error) {
    }
    this.upload = null;
  }

  clear(): void {
    this.active++;
    this.end();
    this.rows = [];
    this.pending = false;
    this.busy = false;
    this.edit('');
  }
}

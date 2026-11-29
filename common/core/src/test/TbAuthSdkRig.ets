// HM-17（TB-APP-AUTH-HM）本机单测的共用替身：能执行 sdk_token 的假百川适配层、计数的假 web_code、带自选适配层的购买与授权管理夹具。
// 只在测试里；令牌、appKey 都是写明 fixture 的假值，不是真实凭证。沿用 OpenPurchaseIntegration 的假端口（按请求挂起）与手动计时器。
import {
  ApiRequest, AuthManageController, AuthManagePhase, AuthSheetCounter, AuthStepResult, BaichuanAdapter, BaichuanAuthResult,
  BaichuanOpenResult, JumpTipService, MemoryPurchasePending, OpenPurchaseController, PurchaseDeps, TradeJumpExecutor,
  UnavailableBaichuan, WebCodeAuthorizer
} from '../../Index';
import { flush } from './NetworkTestRig';
import { FakeEnv, FakePorts, HeldCall, HeldPort, ManualTimers, Sink, card } from './OpenPurchaseIntegration.test';

export const SDK_APP_KEY: string = 'fixture-sdk-app-key';
export const AUTH_URL: string = 'https://oauth.example.test/a';
export const LATE_TOKEN: string = 'fixture-late-sdk-token';
export const NEW_TOKEN: string = 'fixture-new-sdk-token';
/** D10-3745 ①：晚到令牌绑定成功后的提示键（couli#41 / BR-TEXT-14 登记；鸿蒙契约快照与 TradeDraftTexts 都还没有这个键，见交回）。 */
export const COMPLETED_TAP_AGAIN_KEY: string = 'auth.taobao.completed_tap_again';
export const ACTIVE_TAOBAO: string = '{"platform":"taobao","status":"active"}';

/** 淘宝授权上下文（30101 data / auth-url 结果）：先 sdk_token 后 web_code，带下发的联盟 appkey。 */
export function sdkAuthContext(state: string, appKey: string = SDK_APP_KEY): string {
  return '{"auth_url":"' + AUTH_URL + '","state":"' + state + '","auth_methods":["sdk_token","web_code"],"sdk_app_key":"'
    + appKey + '"}';
}

/** 假百川适配层：能执行 sdk_token，记下每次 authorize 收到的 appKey，按 next 回答（只在测试里）。 */
export class FakeSdkBaichuan implements BaichuanAdapter {
  readonly appKeys: string[] = [];
  next: BaichuanAuthResult = new BaichuanAuthResult(BaichuanAuthResult.CANCELLED);
  supports: boolean = true;
  sessionResets: number = 0;

  get calls(): number {
    return this.appKeys.length;
  }

  isReady(): boolean {
    return true;
  }

  initialize(): boolean {
    return true;
  }

  retryInitIfFailed(): boolean {
    return true;
  }

  open(_value: string): Promise<string> {
    return Promise.resolve(BaichuanOpenResult.FAILED);
  }

  supportsSdkToken(): boolean {
    return this.supports;
  }

  authorize(appKey: string, _alive: () => boolean, _permitted: () => boolean): Promise<BaichuanAuthResult> {
    this.appKeys.push(appKey);
    return Promise.resolve(this.next);
  }

  onSessionReset(): void {
    this.sessionResets++;
  }

  onConsentWithdrawn(): void {
  }
}

/** 计数的假 web_code 授权：每次拉起授权页记一次，总是拿到授权码。 */
export class CountingWebCode implements WebCodeAuthorizer {
  calls: number = 0;

  available(): boolean {
    return true;
  }

  authorize(_authUrl: string, _state: string): Promise<AuthStepResult> {
    this.calls++;
    return Promise.resolve(AuthStepResult.webCode('fake-code'));
  }
}

/** 购买夹具（同 OpenPurchaseIntegration 的 Fixture，只是百川适配层与 web_code 由测试给）。 */
export class SdkPurchaseFixture {
  readonly port: HeldPort = new HeldPort();
  readonly ports: FakePorts = new FakePorts();
  readonly sink: Sink = new Sink();
  readonly env: FakeEnv = new FakeEnv();
  readonly timers: ManualTimers = new ManualTimers();
  readonly pending: MemoryPurchasePending;
  readonly baichuan: FakeSdkBaichuan;
  readonly webCode: WebCodeAuthorizer;
  readonly controller: OpenPurchaseController;
  private keySeq: number = 0;

  constructor(baichuan: FakeSdkBaichuan, webCode: WebCodeAuthorizer) {
    this.baichuan = baichuan;
    this.webCode = webCode;
    this.pending = new MemoryPurchasePending((): number => this.timers.now);
    const counter: AuthSheetCounter = new AuthSheetCounter((): number => this.timers.now);
    this.port.auto = (r: ApiRequest): string | null => r.operationId === 'getTips'
      ? '{"jump_tip":{"taobao":"2026-10-01T00:00:00+08:00","jd":"2026-10-01T00:00:00+08:00","pdd":"2026-10-01T00:00:00+08:00"}}'
      : null;
    // 外跳执行器不走百川（sdk 步骤不在本单范围）：沿用不可用实现
    const executor: TradeJumpExecutor = new TradeJumpExecutor(this.ports, new UnavailableBaichuan(), this.sink,
      (): number => this.timers.now, (): number => this.timers.now);
    const deps: PurchaseDeps = new PurchaseDeps(this.port, executor, this.ports, this.env, this.pending, counter,
      new JumpTipService(this.port, (): string => 'session-1'), webCode, baichuan);
    deps.timers = this.timers;
    deps.clock = (): number => this.timers.now;
    deps.keyGenerator = (): string => {
      this.keySeq++;
      return 'key-' + this.keySeq;
    };
    this.controller = new OpenPurchaseController(deps);
    this.env.card = card();
  }

  opens(): HeldCall[] {
    return this.port.ofOp('openLink');
  }

  binds(): HeldCall[] {
    return this.port.ofOp('bindUnion');
  }

  /** 点购买 → 30101（带 sdk_app_key 的授权上下文）→ AuthSheet →【去授权】，等授权结局落地。 */
  async buyAndAuthorize(state: string): Promise<void> {
    this.controller.buy(card(), null);
    this.opens()[this.opens().length - 1].fail(30101, sdkAuthContext(state));
    await flush();
    this.controller.authorize();
    await flush();
  }
}

/** 授权管理夹具：百川适配层与 web_code 由测试给。 */
export class SdkManageFixture {
  readonly port: HeldPort = new HeldPort();
  readonly ports: FakePorts = new FakePorts();
  readonly timers: ManualTimers = new ManualTimers();
  readonly baichuan: FakeSdkBaichuan;
  readonly controller: AuthManageController;

  constructor(baichuan: FakeSdkBaichuan, webCode: WebCodeAuthorizer) {
    this.baichuan = baichuan;
    this.controller = new AuthManageController(this.port, new TradeJumpExecutor(this.ports, new UnavailableBaichuan(),
      new Sink()), this.ports, webCode, baichuan, (): string => 'k', this.timers, (): number => this.timers.now);
  }

  /** 进入页面：列表里淘宝、拼多多都未授权。 */
  async load(): Promise<boolean> {
    this.controller.load();
    const lists: HeldCall[] = this.port.ofOp('listUnionBindings');
    lists[lists.length - 1].ok('{"items":[{"platform":"pdd","status":"unbound"},{"platform":"taobao","status":"unbound"}]}');
    await flush();
    return this.controller.state.phase === AuthManagePhase.CONTENT;
  }

  /** 点淘宝【去授权】→ auth-url 回带 sdk_app_key 的授权上下文，等授权结局落地。 */
  async authorizeTaobao(state: string): Promise<void> {
    this.controller.authorize('taobao');
    const urls: HeldCall[] = this.port.ofOp('getUnionAuthUrl');
    if (urls.length > 0) {
      urls[urls.length - 1].ok(sdkAuthContext(state));
    }
    await flush();
  }
}

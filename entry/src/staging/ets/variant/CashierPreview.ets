// HM-11 本机演示。没有 AppNetwork、支付 SDK、业务账号、真实授权数据或外部跳转。
import {
  ApiOutcome, ApiRequest, ApiResult, CashierDeps, DebugMockGate, NativeCashier, PayChannel, PayLaunch, PayProvider,
  PaySubject, SearchApiPort, TransportFailure
} from 'core';
import { CouliColors, CouliSpacing, CouliTextModifier, CouliTypography } from 'designsystem';
import { NativeCashierView } from 'wallet';

const TEST_SUBJECT: string = 'cashier_preview';
const MARK: string = 'COULI_HM11_LOCAL_CASHIER';
export const CASHIER_PREVIEW_LABEL: string = '收银台演示（仅本机）';

class SampleChannel implements PayProvider {
  readonly channel: string;

  constructor(channel: string) {
    this.channel = channel;
  }

  available(): boolean {
    return DebugMockGate.allowedNow(true);
  }

  launch(_params: PayLaunch): Promise<void> {
    return Promise.resolve();
  }
}

class SampleOrders implements SearchApiPort {
  private channel: string = '';
  private status: string = 'PENDING';
  private checks: number = 0;
  private serial: number = 0;

  cancelOwned(_owner: () => boolean): number {
    return 0;
  }

  request(call: ApiRequest): Promise<ApiResult> {
    if (!DebugMockGate.allowedNow(true) || (call.sendAllowed !== null && !call.sendAllowed())) {
      return Promise.resolve(ApiResult.rejected('preview_unavailable'));
    }
    if (call.operationId === 'createPayOrder') {
      const body = JSON.parse(call.body ?? '{}') as Record<string, string>;
      this.channel = body['pay_channel'];
      this.status = 'PENDING';
      this.serial++;
      this.checks = 0;
    } else if (call.operationId === 'cancelPayOrder') {
      this.status = 'CLOSED';
    } else if (call.operationId === 'getPayOrder' && this.status === 'PENDING' && ++this.checks >= 2) {
      this.status = 'PAID';
    }
    const fields: Record<string, Object | null> = {};
    if (call.operationId !== 'payOrderReturned') {
      fields['pay_order_id'] = 'sample-' + this.serial;
      fields['biz_ref'] = MARK;
      fields['biz_type'] = TEST_SUBJECT;
      fields['pay_channel'] = this.channel;
      fields['amount_fen'] = 100;
      fields['refunded_fen'] = 0;
      fields['status'] = this.status;
      fields['created_at'] = new Date(Date.now() - 3000).toISOString();
      fields['expire_at'] = new Date(Date.now() + 600000).toISOString();
      fields['paid_at'] = this.status === 'PAID' ? new Date().toISOString() : null;
      fields['closed_at'] = this.status === 'CLOSED' ? new Date().toISOString() : null;
    }
    if (call.operationId === 'createPayOrder') {
      const data: Record<string, string> = {};
      const keys = this.channel === PayChannel.WECHAT ?
        ['appid', 'partnerid', 'prepayid', 'package', 'noncestr', 'timestamp', 'sign'] : ['order_str'];
      for (const key of keys) {
        data[key] = MARK;
      }
      fields['launch'] = data;
    }
    return Promise.resolve(new ApiResult(ApiOutcome.SUCCESS, 0, '', fields as Record<string, Object>, '', 200,
      TransportFailure.NONE, null, null, null));
  }
}

function sampleCashier(): NativeCashier {
  const deps = new CashierDeps(new SampleOrders(), [new SampleChannel(PayChannel.WECHAT), new SampleChannel(PayChannel.ALIPAY)],
    (): string => DebugMockGate.allowedNow(true) ? MARK : '');
  deps.allowed = (type: string, _channel: string): boolean => type === TEST_SUBJECT && DebugMockGate.allowedNow(true);
  return new NativeCashier(new PaySubject(TEST_SUBJECT, MARK), deps);
}

@ComponentV2
export struct CashierPreview {
  @Param @Require onExit: () => void;
  private controller: NativeCashier = sampleCashier();

  build() {
    Column() {
      Text('本机演示，不会扣款。订单和结果均为模拟数据。')
        .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textPrimary))
        .padding(CouliSpacing.space3)
        .id('cashier_local_only')
      Column() {
        NativeCashierView({ controller: this.controller, onExit: this.onExit })
      }
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(CouliColors.backgroundCanvas)
  }
}

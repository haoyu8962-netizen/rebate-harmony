import { DefaultTexts } from 'generated';

/** 业务未开放前的收银台文案，契约有同名键后自动接替。 */
export class CashierTexts {
  private static readonly labels: Map<string, string> = CashierTexts.build();

  private static build(): Map<string, string> {
    const m = new Map<string, string>();
    m.set('cashier.choose', '选择支付方式');
    m.set('cashier.wechat_pay', '微信支付');
    m.set('cashier.alipay', '支付宝');
    m.set('cashier.creating', '正在获取订单');
    m.set('cashier.review', '请核对支付金额');
    m.set('cashier.launched', '请在支付应用中完成操作');
    m.set('cashier.confirming', '正在确认支付结果');
    m.set('cashier.pending', '支付结果待确认');
    m.set('cashier.paid', '支付成功');
    m.set('cashier.closed', '订单已关闭');
    m.set('cashier.refunded', '已退款');
    m.set('cashier.partial', '已部分退款');
    m.set('cashier.unavailable', '当前暂不可支付');
    m.set('cashier.reissue', '支付信息已失效，请重新获取');
    m.set('cashier.refresh', '查询支付结果');
    m.set('cashier.prepare', '重新获取支付信息');
    m.set('cashier.launch', '确认支付');
    m.set('cashier.cancel', '取消此订单');
    m.set('cashier.returned', '我已返回，查询结果');
    m.set('cashier.done', '完成');
    m.set('cashier.back', '返回');
    return m;
  }

  static text(key: string): string {
    return DefaultTexts.text(key) ?? CashierTexts.labels.get(key) ?? DefaultTexts.fallback(key) ?? '';
  }
}

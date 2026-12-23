import { DefaultTexts } from 'generated';
import { WalletDraftTexts } from '../wallet/WalletDraftTexts';

/**
 * 仅保留字典未登记的本地草稿，如无障碍提示、钱包标签和 Q-F3 待法务确认的单独同意与撤回。
 * 2026-11-12 第八批裁定中已发布的文案均走 DefaultTexts（配置、远程字典、包内字典）。
 */
export class AgentDraftTexts {
  static readonly MASK: string = WalletDraftTexts.MASK;

  static readonly DRAFTS: Map<string, string> = AgentDraftTexts.build();

  private static build(): Map<string, string> {
    const m: Map<string, string> = new Map<string, string>();
    // 收益卡字段标签复用钱包的同义词。
    m.set('agent.draft.earnings.title', '我的收益');
    m.set('agent.draft.earnings.withdrawable', WalletDraftTexts.text('wallet.withdrawable'));
    m.set('agent.draft.earnings.estimated', WalletDraftTexts.text('wallet.estimated'));
    // 收益汇总的 next_credit_period 是「最早预计」结算月份（BR-TEXT-04，R1-15）：复用钱包「最早预计」+「{month}结算」，不与订单卡共用键。
    m.set('agent.draft.earnings.earliest', WalletDraftTexts.text('wallet.earliest_label') + ' '
      + WalletDraftTexts.text('wallet.earliest_month'));
    m.set('agent.draft.earnings.credit_overdue', WalletDraftTexts.text('wallet.credit_overdue'));
    m.set('agent.draft.amount_hidden', '金额已隐藏');
    // ---- 页面骨架（设计稿 Agent / AgentStreaming / AgentDisconnected）
    m.set('agent.draft.input_label', '给 AI 助手发消息');
    m.set('agent.draft.ask_ai', '问问 AI');
    // 素材报价（BR-PRICE-10）。
    m.set('agent.draft.material.conditional', '素材参考价 {amount}（需 {conditions}，仅供参考，以下单页为准）');
    m.set('agent.draft.material.plain', '素材参考价 {amount}（仅供参考，以下单页为准）');
    m.set('agent.draft.material.88vip', '88VIP');
    m.set('agent.draft.material.taojinbi', '淘金币');
    m.set('agent.draft.material.taolijin', '淘礼金');
    m.set('agent.draft.material.plus', '京东 PLUS');
    m.set('agent.draft.material.cross_store', '跨店满减');
    // ---- AgentConsent（G16：照稿；待法务定稿，不得提审）
    m.set('agent.draft.consent.title', '使用 AI 助手前，请先确认');
    m.set('agent.draft.consent.line1', '对话内容和搜索词将发送给阿里云通义千问');
    m.set('agent.draft.consent.line2', '对话日志保存期限：190 天');
    m.set('agent.draft.consent.line3', '请勿输入他人姓名、地址等个人信息');
    m.set('agent.draft.consent.config_missing', 'AI 服务配置加载失败，请稍后重试。');
    m.set('agent.draft.consent.config_changed', 'AI 服务说明已更新，请重新阅读后选择。');
    m.set('agent.draft.consent.check', '我已阅读并同意以上说明');
    m.set('agent.draft.consent.agree', '同意并使用');
    m.set('agent.draft.consent.decline', '暂不使用');
    m.set('agent.draft.consent.declined', '你已选择暂不使用 AI 助手，App 其他功能不受影响。');
    m.set('agent.draft.consent.reagree', '重新同意');
    // 同意没有记录成功（R1-01；代拟）：仍不能使用，给【重新同意】。
    m.set('agent.draft.consent.failed', '同意没有保存成功，暂时不能使用 AI 助手，请重新同意。');
    // ---- 设置页撤回（G18；代拟）
    m.set('agent.draft.withdraw.row', '撤回 AI 服务同意');
    m.set('agent.draft.withdraw.confirm_title', '撤回 AI 服务同意？');
    m.set('agent.draft.withdraw.confirm_body', '撤回后当前对话会清空，下次使用 AI 助手需要重新同意。');
    m.set('agent.draft.withdraw.confirm', '撤回');
    m.set('agent.draft.withdraw.cancel', '取消');
    m.set('agent.draft.withdraw.done', '已撤回 AI 服务同意');
    // ---- 读屏：页面引导卡按钮的完整名称里的页面名（代拟，与页面标题一致）
    m.set('agent.draft.route.Wallet', '钱包');
    m.set('agent.draft.route.WithdrawRecords', '提现记录');
    m.set('agent.draft.route.AuthManage', '授权管理');
    m.set('agent.draft.route.OrderList', '订单');
    m.set('agent.draft.route.InviteShare', '邀请好友');
    m.set('agent.draft.route.Messages', '消息中心');
    // ---- 读屏（代拟）
    m.set('agent.draft.a11y.user_said', '我说：{text}');
    m.set('agent.draft.a11y.button', '{action}，{target}');
    // 逐字；标「代拟」的规划与设计稿都没有原文。error.30505 不显示（G25 静默），不进本表。
    m.set('agent.draft.feedback.up', '赞');
    m.set('agent.draft.feedback.down', '踩');
    m.set('agent.draft.feedback.up_selected', '已赞');
    m.set('agent.draft.feedback.down_selected', '已踩');
    m.set('agent.draft.report.supplement_label', '举报补充说明，选填');
    m.set('agent.draft.report.more', '更多操作');
    m.set('agent.draft.report.more_entry', '更多操作，举报');
    m.set('agent.draft.consent.not_saved', '同意没有保存成功');
    return m;
  }

  /** 旧快照与无障碍定位使用稳定标识。这四个标识只读已发布字典，不保留第二套草稿正文。 */
  private static published(key: string): string {
    switch (key) {
      case 'agent.draft.context.order':
      case 'agent.draft.context.product':
      case 'agent.draft.report.title':
      case 'agent.draft.report.reported':
        return key.replace('.draft.', '.');
      default:
        return key;
    }
  }

  static text(key: string): string {
    return DefaultTexts.text(AgentDraftTexts.published(key)) ?? AgentDraftTexts.DRAFTS.get(key) ?? '';
  }

  static has(key: string): boolean {
    return DefaultTexts.text(AgentDraftTexts.published(key)) !== undefined || AgentDraftTexts.DRAFTS.has(key);
  }

  /** 收益卡预估收益下的说明行（R1-15）：「最早预计 11 月结算」+ 逾期时「入账核对中」，用 · 连接；都没有为空串。 */
  static earningsCredit(month: string | null, overdue: boolean): string {
    const parts: string[] = [];
    if (month !== null) {
      parts.push(AgentDraftTexts.text('agent.draft.earnings.earliest').split('{month}').join(month));
    }
    if (overdue) {
      parts.push(AgentDraftTexts.text('agent.draft.earnings.credit_overdue'));
    }
    return parts.join(' · ');
  }

  static format(key: string, vars: Map<string, string>): string {
    let text: string = AgentDraftTexts.text(key);
    vars.forEach((value: string, name: string) => {
      text = text.split('{' + name + '}').join(value);
    });
    return text;
  }
}

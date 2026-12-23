import { DefaultTexts } from 'generated';

/**
 * 剪贴板识别（APP-07）里契约 texts.default.json 还没有的文案键（规则空白 G11，needs.md N-30）：照规划原文（BR-TEXT-14、BR-INV-04）或设计稿
 * HomeClipboard、HomeClipboardInvite、SearchTyping、LoginCodeInvite、ShareHubInvalid 逐字集中放在这一处。三端同名（iOS / Android / 鸿蒙
 * ClipboardDraftTexts）。有键的（clipboard.prompt、clipboard.invite_prompt、error.*）一律读 DefaultTexts，不放这里。
 * 鸿蒙的读取按钮是系统 PasteButton（文字「粘贴」与读屏名由系统提供），所以 clipboard.prompt.action 等只用于普通按钮（邀请确认）。
 * HM-05r 起鸿蒙也有设置页「打开 App 自动识别剪贴板」开关（BR-ID-16 2026-10-30 版：默认开启、无用途说明弹层），草稿键见下方 HM-05r 段。
 *
 * TODO(N-34) FU-CLIP 新增的 clipboard.share_prompt*、clipboard.prompt.detail* 同样是草稿（K28）。
 * TODO(N-30) 整张表都是「待定稿，不得提审」：契约补键后删除本文件、改读 DefaultTexts；提审前（QA-07）必须替换。
 */
export class ClipboardDraftTexts {
  /** TODO(N-30) 待定稿，不得提审。键 → 草稿文字。 */
  static readonly DRAFTS: Map<string, string> = ClipboardDraftTexts.build();

  private static build(): Map<string, string> {
    const m: Map<string, string> = new Map<string, string>();
    // ---- HomeClipboardInvite-v3：邀请确认条的按钮【绑定】与读屏名「绑定邀请人」（画板与 BR-INV-04；三端口径 2026-10-24 18:39）与关闭。
    //      鸿蒙的邀请条出现时剪贴板已读完，按钮只是记待绑定码（去向逻辑不变），不再写「粘贴」。
    m.set('clipboard.invite_prompt.action', '绑定');
    m.set('clipboard.invite_prompt.action_label', '绑定邀请人');
    m.set('clipboard.prompt.close', '关闭');
    // ---- 首页常驻粘贴卡标题（Main-v3 / HomeGuest-v3「粘贴查返利」；BR-ID-16：卡标题即系统粘贴按钮的说明；三端同键）。
    //      副标题「支持淘宝、京东、拼多多」已由负责人 10-21 删除（HM-07v H5）。
    m.set('clipboard.paste_hint', '粘贴查返利');
    m.set('clipboard.orders.title', '返利到哪了？');
    m.set('clipboard.orders.caption', '查看已同步订单的返利进度');
    m.set('clipboard.orders.source', '我的返利');
    m.set('clipboard.orders.action', '看订单');
    m.set('clipboard.guide.title', '第一单怎么省？');
    m.set('clipboard.guide.caption', '从找优惠到核对返利');
    m.set('clipboard.guide.source', '新手指南');
    m.set('clipboard.guide.action', '看教程');
    m.set('clipboard.lookup.title', '这件能返多少？');
    m.set('clipboard.lookup.manual', '手动查返利');
    m.set('clipboard.lookup.caption', '复制商品链接或口令来查');
    m.set('clipboard.lookup.batch', '识别到 {count} 条，点击查返利');
    m.set('clipboard.lookup.duplicate', '已合并 {repeat} 条重复内容');
    m.set('clipboard.lookup.skipped', '{skipped} 条链接无法识别');
    m.set('clipboard.lookup.unrecognized', '未识别到商品链接或口令，可修改后重试');
    m.set('clipboard.lookup.limit', '一次最多查 3 条，请分次查询');
    m.set('clipboard.lookup.too_long', '内容超过 500 字，请缩短后再查');
    m.set('clipboard.lookup.busy', '正在查返利…');
    m.set('clipboard.lookup.none', '这件商品暂无返利');
    m.set('clipboard.lookup.review', '核对商品与返利');
    m.set('clipboard.lookup.mixed', '识别到 {count} 件商品，另有 {failed} 条未成功');
    // ---- SearchTyping 粘贴入口旁的说明文字（系统按钮旁边的说明，BR-ID-16「粘贴查返利」）
    m.set('clipboard.paste_entry.hint', '复制了商品链接？点下方按钮识别并查返利');
    // ---- 30132 的【用商品名搜索】（BR-TEXT-14 表 A；ShareHubInvalid 的提示样式）
    m.set('clipboard.search_by_name', '用商品名搜索');
    m.set('clipboard.notice.close', '关闭');
    // ---- 多卡弹层（没有专稿，按搜索卡样式列出，标题措辞待定稿）
    m.set('clipboard.card_list.title', '识别到的商品');
    m.set('clipboard.card_list.close', '关闭');
    // ---- 登录验证码页邀请码行【粘贴】（LoginCodeInvite）抽不到时的轻提示（BR-INV-04「未识别到邀请码」）
    m.set('clipboard.login_invite.not_found', '未识别到邀请码');
    // ---- FU-CLIP C6 / C7：系统分享提示条与「上传前可见平台」（K26、K28；TODO(N-34) 待契约补键，提审前替换）
    m.set('clipboard.share_prompt', '收到分享的{platform_name}商品，查返利？');
    m.set('clipboard.share_prompt.action', '查返利');
    m.set('clipboard.share_prompt.label', '检测到{platform_name}商品链接，查返利');
    m.set('clipboard.share_prompt.label_tpwd', '检测到{platform_name}口令，查返利');
    m.set('clipboard.prompt.detail', '{platform_name}商品链接 {display}');
    m.set('clipboard.prompt.detail.tpwd', '{platform_name}口令');
    m.set('clipboard.prompt.detail.more', '等 {count} 个');
    // ---- HM-05r：设置页开关行（BR-TEXT-14 表 C settings.clipboard_auto / .desc；与 Android ClipboardDraftTexts 逐字相同；契约 texts 未收录，C2）
    m.set('settings.clipboard_auto', '打开 App 自动识别剪贴板');
    m.set('settings.clipboard_auto.desc', '开启后，在系统支持并允许时回到 App 会自动识别复制的商品链接或口令，否则可以用粘贴入口；可以随时关闭');
    return m;
  }

  static text(key: string): string {
    const raw: string = DefaultTexts.text(key) ?? ClipboardDraftTexts.DRAFTS.get(key) ?? DefaultTexts.fallback(key) ?? '';
    if (/\{[a-z0-9_]+\}/.test(raw)) {
      return DefaultTexts.fallback(key) ?? raw.replace(/\{[a-z0-9_]+\}/g, '');
    }
    return raw;
  }

  /** 带 {变量}：值为空或仍有没填上的变量时用 fallback（BR-TEXT-14：缺变量回退）。 */
  static format(key: string, vars: Map<string, string>): string {
    let text: string = DefaultTexts.text(key) ?? ClipboardDraftTexts.DRAFTS.get(key) ?? '';
    vars.forEach((value: string, name: string) => {
      if (value.length > 0) {
        text = text.split('{' + name + '}').join(value);
      }
    });
    if (/\{[a-z0-9_]+\}/.test(text)) {
      return DefaultTexts.fallback(key) ?? text.replace(/\{[a-z0-9_]+\}/g, '');
    }
    return text;
  }
}

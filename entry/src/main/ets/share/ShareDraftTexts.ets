import { DefaultTexts } from 'generated';
import { ProductTexts } from 'product';
import { SearchDraftTexts } from '../search/SearchDraftTexts';

/**
 * 分享商品页（ProductShare，APP-13s / HM-10s）里契约 texts.default.json 还没有的文案键：照画板 ProductShare-v2、ProductShareConverting-v2、
 * ProductShareUnavailable-v2、ProductShareEdit-v2、ProductShareEdited-v2、ProductShareEditOverwriteConfirm-v2 逐字集中放在这一处。
 * 有键的（share.*、price_basis*、product.gallery.position*、share_hub.rule_note、error.*）一律读 DefaultTexts。
 *
 * 整张表都是「待定稿，不得提审」：TODO(N-27) 契约补键后删除本文件、改读 DefaultTexts；提审前（QA-07）必须替换。
 */
export class ShareDraftTexts {
  /** TODO(N-27) 待定稿，不得提审。键 → 草稿文字。 */
  static readonly DRAFTS: Map<string, string> = ShareDraftTexts.build();

  private static build(): Map<string, string> {
    const m: Map<string, string> = new Map<string, string>();
    m.set('share.review.title', '好友看到的内容');
    m.set('share.review.close', '收起预览');
    m.set('share.review.previous', '前移');
    m.set('share.review.next', '后移');
    m.set('share.review.wait', '图片就绪后可分享，也可以收起预览取消勾选');
    m.set('share.review.confirm', '确认分享');
    m.set('share.review.text', '确认分享文案');
    m.set('share.hub.filter', '搜索已加载的收藏');
    m.set('share.hub.no_match', '已加载的收藏中没有匹配商品');
    m.set('share.hub.choose', '选择');
    m.set('share.hub.chosen', '已选');
    m.set('share.hub.generate', '生成分享素材');
    m.set('share.page_title', '分享商品');
    m.set('home.rebate.title', '我的返利');
    m.set('home.rebate.orders', '查看返利订单');
    m.set('home.rebate.share', '生成推广链接');
    m.set('home.rebate.invite', '分享邀请码');
    m.set('share.hub.heading', '分享好物，赚推广收益');
    m.set('share.hub.orders', '分享订单');
    m.set('share.hub.rules', '分享规则');
    m.set('share.hub.collapse', '收起规则');
    m.set('share.hub.steps', '先选择商品，再点「生成分享素材」获取专属口令或链接。只分享新生成的内容。文案不含预估收益。');
    m.set('share.hub.progress', '好友下单后，在分享订单里查看进度。退款或订单失效可能影响收益。');
    m.set('share.hub.input', '粘贴链接或口令');
    m.set('share.hub.clear', '清空');
    m.set('share.hub.submit', '识别商品');
    m.set('share.hub.pick', '选择要分享的商品');
    m.set('share.hub.disabled', '这件商品暂不可分享');
    m.set('share.hub.failed', '收藏暂时加载失败');
    m.set('share.hub.none', '收藏中暂无可分享商品');
    m.set('share.hub.invalid', '已跳过失效或暂不可分享的收藏');
    m.set('share.hub.all', '全部');
    m.set('share.hub.find', '用商品名搜索');
    m.set('share.hub.unavailable', '暂时无法使用分享赚，请返回后重试');
    m.set('share.hub.long', '内容过长，请分次粘贴');
    m.set('share.hub.reload', '重新加载');
    // ProductShareConverting-v2 / ProductShareUnavailable-v2
    m.set('share.generating', '正在生成你的分享链接');
    m.set('share.cancel', '取消');
    m.set('share.got_it', '知道了');
    m.set('share.authorize', '去授权');
    // 预估推广收益提示（只在本页）
    m.set('share.est_note', '以平台结算为准');
    // 商品图
    m.set('share.images.title', '商品图');
    m.set('share.images.count', '已选 {n} / {total}');
    m.set('share.images.select_all', '全选');
    m.set('share.images.deselect_all', '取消全选');
    m.set('share.images.hint', '图片来自平台商品信息；点图片看大图。圈里的数字是发出去的顺序');
    m.set('share.images.hint_not_ready', '图片来自平台商品信息；点图片看大图。圈里的数字是发出去的顺序。还没加载好的图片暂时不能选');
    m.set('share.saving', '保存中');
    m.set('share.save_images.dedup_all', '所选图片已保存到相册，没有重复保存');
    m.set('share.save_images.dedup_one', '这张图片已保存到相册，没有重复保存');
    m.set('image_viewer.save_one', '保存这张');
    m.set('share.images.label', '商品图 {index}');
    m.set('share.images.poster', '含二维码');
    m.set('share.images.failed', '图片加载失败');
    m.set('share.images.open_hint', '点按查看大图');
    m.set('share.images.order', '第 {n} 张分享');
    m.set('share.images.not_ready', '图片还没加载好，请稍后再分享');
    // 分享文案（ProductShareEdit-v2 / Edited-v2）
    m.set('share.copy.title', '分享文案');
    m.set('share.copy.edit', '编辑');
    m.set('share.copy.editing', '编辑中');
    m.set('share.copy.edited', '已编辑');
    m.set('share.copy.done', '完成');
    m.set('share.copy.include', '文案包含');
    m.set('share.copy.required', '（必选）');
    m.set('share.copy.tail_note', '口令或链接与价格说明固定接在文案末尾，不能修改或删除');
    m.set('share.copy.locked_note', '编辑时不能改勾选项，点「完成」或「取消」后再改');
    m.set('share.copy.note', '可选内容随商品信息变化；文案不含收益金额，好友看到的价格以下单页为准');
    m.set('share.copy.input', '分享文案');
    m.set('share.copy_failed', '复制失败，请重试');
    m.set('share.confirm', '确定');
    // 口令 / 链接卡
    m.set('share.token.tpwd', '淘口令 · 好友复制后打开淘宝下单');
    m.set('share.token.link', '下单链接 · 好友打开链接下单');
    m.set('share.token.copy', '复制');
    // 底栏
    m.set('share.editing_bar', '正在编辑文案，点「完成」或「取消」后才能复制和分享');
    m.set('share.share_failed', '没能打开系统分享，请稍后再试');
    m.set('share.text_not_attached', '文案没能和图片一起分享，可点「复制文案」后粘贴');
    // 大图预览
    m.set('share.viewer.close', '关闭');
    return m;
  }

  /** 先取契约字典，再取本表，再取搜索 / 详情的草稿表（平台名、卡片用词）；缺键返回空串。 */
  static text(key: string): string {
    return DefaultTexts.text(key) ?? ShareDraftTexts.DRAFTS.get(key) ?? SearchDraftTexts.DRAFTS.get(key)
      ?? DefaultTexts.fallback(key) ?? '';
  }

  /** 带 {变量}：替换后仍有未给值的占位时，用契约 fallback（没有则去掉占位）。 */
  static format(key: string, vars: Map<string, string>): string {
    let text: string = DefaultTexts.text(key) ?? ShareDraftTexts.DRAFTS.get(key) ?? SearchDraftTexts.DRAFTS.get(key) ?? '';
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

/** 分享页的文案来源（ProductTexts：契约字典 → 分享草稿 → 搜索 / 详情草稿）。 */
export class ShareTexts implements ProductTexts {
  text(key: string): string {
    return ShareDraftTexts.text(key);
  }

  format(key: string, vars: Map<string, string>): string {
    return ShareDraftTexts.format(key, vars);
  }
}

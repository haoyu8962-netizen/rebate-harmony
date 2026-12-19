import { DefaultTexts } from 'generated';

/**
 * 搜索页与商品详情页里契约 texts.default.json 还没有的文案键（APP-06a rule-gaps：普通搜索空态键、平台名、排序名等未入契约，
 * 对应 N-27）。照设计稿 Search、SearchTyping、SearchEmpty、SearchFilterPrice、SearchDisclaimerNote、Product、
 * A11yHitSearch、A11yFocusProduct 逐字集中放在这一处；排序名照 BR-PRICE-18（「返利从高到低」「券后价从低到高」）。
 * 三端同名文件（iOS / Android / 鸿蒙 SearchDraftTexts）。有键的（error.*、external_page.retry）一律读 DefaultTexts。
 * 价格、返利、购买按钮动词与口径说明的词在 DesignSystem PriceTerms（N-11），不放这里。
 *
 * 整张表都是「待定稿，不得提审」：TODO(N-27) 契约补键后删除本文件、改读 DefaultTexts；提审前（QA-07）必须替换。
 */
export class SearchDraftTexts {
  /** TODO(N-27) 待定稿，不得提审。键 → 草稿文字。 */
  static readonly DRAFTS: Map<string, string> = SearchDraftTexts.build();

  private static build(): Map<string, string> {
    const m: Map<string, string> = new Map<string, string>();
    // ---- 平台名（contracts/enums/platform.yaml 的显示名未入契约字典）
    m.set('trend.summary', '自 {start_date} 以来我们记录到的价格：当前 {current}，曾为 {low}');
    m.set('trend.expand', '展开');
    m.set('trend.collapse', '收起');
    m.set('trend.failed', '暂时无法读取价格记录，收起后可重试');
    m.set('favorite.failed', '未能更新收藏，请稍后重试');
    m.set('favorite.login_failed', '暂时无法继续收藏，请登录后再试');
    m.set('platform.taobao', '淘宝');
    m.set('platform.jd', '京东');
    m.set('platform.pdd', '拼多多');
    m.set('platform.meituan', '美团');
    m.set('platform.vip', '唯品会');
    m.set('platform.douyin', '抖音');
    m.set('platform.eleme', '饿了么');
    m.set('platform.kuaishou', '快手');
    m.set('platform.suning', '苏宁');
    // ---- 卡片（DesignSystem ProductCardMapper）
    m.set('card.disclaimer_button', '价格与返利说明');
    m.set('card.image_placeholder', '商品图');
    // 口径说明弹层（SearchDisclaimerNote）
    m.set('card.disclaimer_title', '价格与返利说明');
    m.set('card.disclaimer_close', '知道了');
    // 价格不可用（BR-PRICE-01、AC-S1-09「暂时查不到该商品价格」）、取价处的降级提示（BR-PRICE-11）
    m.set('card.price_unavailable', '暂时查不到该商品价格');
    m.set('card.price_stale', '价格可能已变化，以下单页为准');
    // ---- 首页购物教程。仅展示实际可用步骤，不在端内填写返利比例。
    m.set('search.guide.shopping', '购物，');
    m.set('search.guide.first', '先查返利');
    m.set('search.guide.help', '新手指南');
    m.set('search.guide.lookup', '查商品返利');
    m.set('search.guide.paste', '粘贴查返利');
    m.set('search.guide.close', '关闭教程');
    m.set('search.guide.link', '在平台的商品详情页点分享，复制商品链接，回到凑狸粘贴查询。');
    m.set('search.guide.token', '在淘宝复制商品口令，回到凑狸粘贴查询。');
    m.set('search.guide.link_token', '在淘宝复制商品链接或淘口令，回到凑狸粘贴查询。');
    m.set('search.guide.taobao.title', '淘宝优惠券怎么用？');
    m.set('search.guide.taobao.search', '在凑狸选淘宝，搜索商品名，打开「只看有券」，选一件淘宝或天猫商品。');
    m.set('search.guide.taobao.check', '点进详情，核对商品规格、优惠券金额和券后价。');
    m.set('search.guide.taobao.buy', '从详情页继续购买，在淘宝结算页确认优惠已生效，再付款。');
    m.set('search.guide.taobao.question', '预估返利能抵扣本次付款吗？');
    m.set('search.guide.taobao.answer', '不能。结账时只扣除生效的优惠，返利要等订单结算后才能确认。');
    m.set('search.guide.jd.title', '京东同款怎么比？');
    m.set('search.guide.jd.search', '选京东，搜索商品名和型号，找到同一款商品。');
    m.set('search.guide.jd.check', '在商品详情核对型号、版本、配件和数量，留意标准版与套装的区别。');
    m.set('search.guide.jd.buy', '从详情页前往京东，确认收货地址、配送费和实付金额。');
    m.set('search.guide.jd.question', '结账时价格变了怎么办？');
    m.set('search.guide.jd.answer', '先核对型号和数量，再看运费、优惠券和会员优惠是否变化。');
    m.set('search.guide.pdd.title', '拼单价怎么看？');
    m.set('search.guide.pdd.search', '选拼多多，搜索商品名。比如购买抽纸时，先对照每包抽数和整箱包数。');
    m.set('search.guide.pdd.check', '在商品详情查看拼单价，有券时核对拼单券后价。');
    m.set('search.guide.pdd.buy', '从详情页继续购买，到拼多多确认拼单条件、规格和实付金额。');
    m.set('search.guide.pdd.question', '单独购买也能用拼单价吗？');
    m.set('search.guide.pdd.answer', '单独购买和拼单的价格可能不同。切换购买方式后，请重新核对价格。');
    // ---- Search / SearchTyping
    m.set('search.back', '返回');
    m.set('search.placeholder', '搜商品名或粘贴链接');
    // FU-HM-A11Y-13：搜索框读屏标签（代拟，待定稿）。
    m.set('search.input_label', '搜商品名、链接或口令');
    m.set('search.lookup', '查返利');
    m.set('search.clear', '清除');
    m.set('search.submit', '搜索');
    m.set('search.hot_words.title', '热门搜索');
    m.set('search.history.title', '搜索历史');
    m.set('search.history.clear', '清空');
    m.set('search.sort.relevance', '综合');
    m.set('search.sort.sales_desc', '销量');
    m.set('search.sort.final_price_asc', '券后价从低到高');
    m.set('search.sort.rebate_desc', '返利从高到低');
    // ---- SearchFilterPrice
    m.set('search.layout.grid', '切换到双列');
    m.set('search.layout.list', '切换到单列');
    m.set('search.filter.coupon', '只看有券');
    m.set('search.filter.price', '价格区间');
    m.set('search.filter.price_range', '券后 {min}–{max}');
    m.set('search.filter.price_min_only', '券后 {min} 以上');
    m.set('search.filter.price_max_only', '券后 {max} 以内');
    m.set('search.filter.sheet.min', '最低价');
    m.set('search.filter.sheet.max', '最高价');
    m.set('search.filter.sheet.note', '按券后价筛选，单位元');
    m.set('search.filter.sheet.reset', '重置');
    m.set('search.filter.sheet.confirm', '确定');
    m.set('search.filter.sheet.invalid', '请输入 0.01–100000 元，最低价不能高于最高价');
    // ---- SearchEmpty
    m.set('search.empty.title', '没有找到符合条件的商品');
    m.set('search.empty.message', '换个关键词，或放宽价格区间再试试');
    m.set('search.fallback.title', '看看{platform_name}的其他商品');
    m.set('search.fallback.note', '{platform_name}推荐商品，不受当前关键词和价格区间限制');
    // ---- 分页（设计稿无文字，按 GUIDE §3 列表底部写法）
    m.set('search.load_more', '加载更多');
    m.set('search.placement_more', '更多');
    m.set('search.placement_ad', '推荐活动');
    m.set('search.placement_products', '推荐商品');
    m.set('search.loading', '加载中');
    m.set('search.end', '没有更多了');
    // ---- 缓存降级（BR-PROD-07 降级表「结果顶部显示」）
    m.set('search.stale_notice', '价格可能已变化，下单前以平台为准');
    // ---- Product / A11yFocusProduct
    // LinkLanding 的占位文案，契约字典优先。
    m.set('link_landing.failed', '没有加载出商品，请稍后重试');
    m.set('link_landing.unavailable', '该平台暂不可购买');
    m.set('link_landing.install', '请安装{platform_name}后再试');
    m.set('link_landing.copied', '口令已复制，请打开{platform_name}查看');
    m.set('product.title', '商品详情');
    m.set('product.back', '返回');
    m.set('product.ask_ai', '问问 AI');
    // APP-13s：底栏组合胶囊左段（Product-v3「左段只写『分享赚』」）。
    m.set('product.share', '分享赚');
    m.set('product.image', '商品图片，{title}');
    m.set('product.research', '重新搜索');
    // 入账说明（BR-TEXT-04、F-PROD-05 原文；APP-06a 共性第 15 条，契约无键）
    m.set('product.credit_note', '确认收货后随联盟月度结算入账');
    return m;
  }

  /** 先取契约字典，再取草稿；缺键返回空串。 */
  static text(key: string): string {
    return DefaultTexts.text(key) ?? SearchDraftTexts.DRAFTS.get(key) ?? DefaultTexts.fallback(key) ?? '';
  }

  /** 带 {变量}：替换后仍有未给值的占位时，用契约 fallback（没有则去掉占位）。 */
  static format(key: string, vars: Map<string, string>): string {
    let text: string = DefaultTexts.text(key) ?? SearchDraftTexts.DRAFTS.get(key) ?? '';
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

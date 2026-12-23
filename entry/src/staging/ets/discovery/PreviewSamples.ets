import { DirectoryGroup, DiscoveryTheme, PreviewCatalog, PreviewQuote } from './PreviewCatalog';

/** 设计稿 B4-20261213-01-UI-r3 的本机演示目录，图片编号与原图集一一对应。禁止作生产兜底。 */
export class PreviewSamples {
  static readonly marker: string = 'COULI_B4_09B_PREVIEW_ONLY';
  static readonly groups: DirectoryGroup[] = [
    new DirectoryGroup('超市百货', 'category.supermarket', ['抽纸', '大米', '牛奶', '燕麦']),
    new DirectoryGroup('食品生鲜', 'category.fresh', ['牛奶', '大米', '燕麦', '砂糖橘', '坚果']),
    new DirectoryGroup('家居日用', 'category.household', ['抽纸', '马克杯', '浴巾', '保温杯', '收纳篮']),
    new DirectoryGroup('美妆个护', 'category.beauty', ['精华', '洁面', '护手霜']),
    new DirectoryGroup('数码家电', 'category.electronics', ['耳机', '音箱', '台灯']),
    new DirectoryGroup('母婴用品', 'category.baby', ['玩偶', '儿童牛奶', '积木'])
  ];
  static readonly themes: DiscoveryTheme[] = [
    new DiscoveryTheme('20 元以内', '每件展示价不超过 20 元。预估返利不抵扣付款。',
      ['cream', 'nuts', 'oats', 'flask', 'orange', 'paper', 'cream'], 2000),
    new DiscoveryTheme('通勤随身', '装进通勤包的保温杯、耳机和护手霜。', ['flask', 'earbuds', 'cream']),
    new DiscoveryTheme('居家焕新', '从一条新浴巾到床头暖灯，给家换个心情。', ['lamp', 'towel', 'basket', 'mug']),
    new DiscoveryTheme('亲子时光', '一起搭积木，给睡前故事选一只小熊。', ['blocks', 'bear', 'kids']),
    new DiscoveryTheme('早餐补给', '用牛奶泡燕麦，加一把坚果和一份鲜果。', ['milk', 'nuts', 'orange', 'oats'])
  ];
  static readonly goods: string[] = ['towel', 'orange', 'speaker', 'cream', 'flask', 'nuts', 'basket', 'blocks', 'lamp'];
  static readonly catalog: string[] = ['milk', 'kids', 'paper', 'rice', 'serum', 'earbuds', 'oats', 'bear', 'mug'];

  static refs(): string[] {
    return PreviewSamples.catalog.concat(PreviewSamples.goods).concat(['wash', 'retired']);
  }

  static imageIndex(ref: string): number {
    if (ref === 'retired') {
      return 7;
    }
    if (ref === 'wash') {
      return 4;
    }
    return Math.max(0, PreviewSamples.goods.includes(ref)
      ? PreviewSamples.goods.indexOf(ref) : PreviewSamples.catalog.indexOf(ref));
  }

  static make(changed: boolean): PreviewCatalog {
    // 时钟只用于重放两套快照。第二组包含上涨、失效券、刚调低到预算内的报价与一件下架商品。
    const now: number = changed ? 1000100 : 1000000;
    const until: number = now + 360000;
    const items: PreviewQuote[] = [
      new PreviewQuote('milk', 'taobao', '全脂纯牛奶 250 ml × 24 盒', 4690, 500, 234, ['牛奶'], now, until),
      new PreviewQuote('kids', 'jd', '儿童牛奶 190 ml × 12 盒', 3690, 0, 105, ['儿童牛奶'], now, until),
      new PreviewQuote('paper', 'jd', '抽纸 3 层 × 24 包', 1890, 0, 50, ['抽纸'], now, until, 'from'),
      new PreviewQuote('rice', 'taobao', '东北大米 5 kg', 3590, 0, 105, ['大米'], now, until),
      new PreviewQuote('serum', 'taobao', '山茶保湿精华 30 ml × 3 支', 8900, 1000, 450, ['精华'], now, until),
      new PreviewQuote('wash', 'taobao', '山茶保湿洁面乳 120 ml', 3600, 0, 180, ['洁面'], now, until),
      new PreviewQuote('earbuds', 'jd', '蓝牙耳机 标准版 奶白色', 8900, 1000, 270, ['耳机'], now, until),
      new PreviewQuote('oats', 'taobao', '原味即食燕麦片 800 g', 1990, 0, 110, ['燕麦'], now, until),
      new PreviewQuote('retired', 'taobao', '小熊玩偶 轻柔安抚款', 0, 0, 0, [], now, now, 'off_shelf'),
      new PreviewQuote('bear', 'pdd', '小熊安抚玩偶与婴儿盖毯套装', 5990, 0, 120, ['玩偶'], now, until, 'group'),
      new PreviewQuote('mug', 'taobao', '青瓷手绘花朵马克杯 350 ml', 2690, 0, 160, ['马克杯'], now, until),
      new PreviewQuote('towel', 'taobao', '纯棉浴巾 两条装', 3990, 1000, 165, ['浴巾'], now, until),
      new PreviewQuote('orange', 'pdd', '新鲜砂糖橘 2.5 kg', 1690, 500, 68, ['砂糖橘'], now, until, 'group'),
      new PreviewQuote('speaker', 'jd', '复古蓝牙音箱 海盐绿', 8900, 2000, 356, ['音箱'], now, until),
      new PreviewQuote('cream', 'taobao', '花香护手霜 3 支装', changed ? 2090 : 1990, 500, 120, ['护手霜'], now, until),
      new PreviewQuote('flask', 'taobao', '随行保温杯 480 ml', changed ? 2000 : 4500, 0, 98, ['保温杯'], now, until),
      new PreviewQuote('nuts', 'jd', '混合坚果 罐装 200 g', 1890, 300, 65, ['坚果'], now, changed ? now : until),
      new PreviewQuote('basket', 'taobao', '手编收纳篮 一对装', 3200, 0, 112, ['收纳篮'], now, until),
      new PreviewQuote('blocks', 'pdd', '彩色木质积木 40 粒', 3990, 0, 123, ['积木'], now, until, 'group'),
      new PreviewQuote('lamp', 'jd', '蘑菇台灯 暖光 · 蜜橙色', 5800, 1000, 210, ['台灯'], now, until,
        changed ? 'off_shelf' : 'single')
    ];
    return new PreviewCatalog(PreviewSamples.groups, PreviewSamples.themes, items, ['taobao', 'jd', 'pdd'], (): number => now);
  }
}

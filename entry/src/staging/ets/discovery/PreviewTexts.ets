import { DefaultTexts } from 'generated';

/** 只供非生产预览，正式接入前按需登记键。 */
export class PreviewTexts {
  private static readonly draft: Map<string, string> = new Map<string, string>([
    ['open', '分类、清单与足迹预览'], ['close', '退出演示'], ['sample', '本机演示'], ['member', '样例账号 '],
    ['categories', '全部分类'], ['themes', '主题清单'], ['history', '浏览足迹'], ['favorites', '我的收藏'],
    ['tabBack', '返回分类'], ['all', '查看全部'], ['show', '查看'], ['filter', '按分类查找商品'],
    ['newPrices', '模拟报价更新'], ['oldPrices', '恢复初始报价'], ['priceChanged', '已更新报价，清单已重新筛选'],
    ['emptyCategory', '当前没有可查看的分类'], ['emptyList', '这份清单暂时没有商品'],
    ['emptyCoupon', '这份清单暂时没有券'], ['moreThemes', '逛其他清单'], ['pieces', ' 件商品'],
    ['default', '清单顺序'], ['asc', '价格升序'], ['coupon', '只看有券'], ['count', '共 '],
    ['from', '起售价'], ['openItem', '查看样例商品'], ['itemBack', '返回列表'],
    ['historyTitle', '本次浏览'], ['clear', '清除'], ['emptyHistory', '还没有浏览记录'],
    ['emptyHint', '只记录本次演示中查看的样例商品。'], ['clearPrompt', '清除本次浏览记录？'],
    ['clearNote', '已收藏的商品仍在收藏夹里。'], ['erase', '确认清除'], ['cancel', '取消'],
    ['clearInvalid', '清理失效'], ['removeInvalid', '移除失效商品'], ['unsel', '取消全选'],
    ['removeSelected', '移除所选'], ['removePrompt', '确认移除'], ['removeNote', '不会清除浏览足迹。移除后可以重新收藏有效商品。'],
    ['unavailable', '商品已失效'], ['expired', '报价已过期'], ['choose', '选择'], ['saved', '已收藏商品'],
    ['management', '收藏管理'], ['currency', '元'], ['go', '去逛分类'], ['selected', '已选'],
    ['detailNote', '这里只展示样例商品，不会跳转购买。'], ['save', '收藏到样例账号'], ['done', '已收藏'],
    ['rule', '清单、浏览与收藏仅在演示内生效，退出后清空。']
  ]);

  static get(key: string): string {
    return DefaultTexts.text(key) ?? PreviewTexts.draft.get(key) ?? '';
  }
}
